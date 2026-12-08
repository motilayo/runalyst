import Foundation
import SwiftData
import RunalystCore

/// Thread-safe snapshot container holding the immutable `DailyTrainingState` for the active day.
/// Prevents cross-surface calculation drift between `DashboardView` and `WorkoutsView`.
@MainActor
final class DailyTrainingStateStore {
    static let shared = DailyTrainingStateStore()

    private struct CacheKey: Equatable {
        let dayStart: Date
        let runsFingerprint: String
        let activeGoal: String
        let experienceLevel: String
        let useMetric: Bool
        let userHeightCm: Double
        let targetRaceDateTimestamp: Double
        let targetFinishTimeSeconds: Double
        let targetDaysPerWeek: Int
        let preferredLongRunWeekday: Int
        let isIndoorPreferred: Bool
        let subjectiveDistress: Bool
    }

    private var cachedKey: CacheKey?
    private var cachedState: DailyTrainingState?

    private init() {}

    /// Resolves the current daily training state, reusing the locked snapshot when valid.
    func resolveState(
        runRecords: [RunRecord],
        activeGoal: String = "Base Building",
        experienceLevel: String = "Intermediate",
        useMetric: Bool = true,
        userHeightCm: Double = 175.0,
        isIndoorPreferred: Bool? = nil,
        subjectiveDistress: Bool = false,
        forceWatchPublish: Bool = false,
        now: Date = Date()
    ) -> DailyTrainingState {
        let calendar = Calendar.current
        let dayStart = calendar.startOfDay(for: now)
        let fingerprint = Self.computeFingerprint(runs: runRecords)
        let defaults = UserDefaults.standard
        let targetRaceDateTimestamp = defaults.double(forKey: "targetRaceDateTimestamp")
        let targetFinishTimeSeconds = defaults.double(forKey: "targetFinishTimeSeconds")
        let targetDaysPerWeek = defaults.integer(forKey: "targetDaysPerWeek")
        let preferredLongRunWeekday = defaults.integer(forKey: "preferredLongRunWeekday")
        let resolvedIsIndoor = isIndoorPreferred ?? defaults.bool(forKey: "preferredWorkoutIsIndoor")

        let key = CacheKey(
            dayStart: dayStart,
            runsFingerprint: fingerprint,
            activeGoal: activeGoal,
            experienceLevel: experienceLevel,
            useMetric: useMetric,
            userHeightCm: userHeightCm,
            targetRaceDateTimestamp: targetRaceDateTimestamp,
            targetFinishTimeSeconds: targetFinishTimeSeconds,
            targetDaysPerWeek: targetDaysPerWeek,
            preferredLongRunWeekday: preferredLongRunWeekday,
            isIndoorPreferred: resolvedIsIndoor,
            subjectiveDistress: subjectiveDistress
        )

        if !forceWatchPublish, let cachedKey, cachedKey == key, let cachedState {
            return cachedState
        }

        let freshState = SessionSynthesisEngine.evaluateDailyState(
            runRecords: runRecords,
            activeGoal: activeGoal,
            experienceLevel: experienceLevel,
            useMetric: useMetric,
            userHeightCm: userHeightCm,
            subjectiveDistress: subjectiveDistress,
            isIndoorPreferred: resolvedIsIndoor,
            forceWatchTransfer: forceWatchPublish,
            now: now
        )

        self.cachedKey = key
        self.cachedState = freshState
        Self.persistShortcutPrescription(state: freshState, now: now)
        return freshState
    }

    /// Snapshot of today's prescribed session persisted for Spotlight/AppIntents without SwiftData access.
    struct CachedPrescribedShortcut: Codable, Sendable, Equatable {
        let validForDay: String
        let title: String
        let duration: String
        let cadenceBand: String
        let structureSummary: String
        let isCompletedToday: Bool
    }

    static let prescribedShortcutDefaultsKey = "runalyst_cached_prescribed_shortcut"

    private static func persistShortcutPrescription(state: DailyTrainingState, now: Date) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX")
        let dayString = AthleteCalibrationCore.formatDayString(date: now, calendar: calendar)

        let payload: CachedPrescribedShortcut
        switch state {
        case .preRun(let session):
            if session.isRestDay {
                payload = CachedPrescribedShortcut(
                    validForDay: dayString,
                    title: session.sessionTitle,
                    duration: "Rest Day",
                    cadenceBand: "Recovery",
                    structureSummary: session.groundedRationale,
                    isCompletedToday: false
                )
            } else {
                let rawCadence = session.primerTargetCadence.trimmingCharacters(in: .whitespacesAndNewlines)
                let cadenceLabel: String
                if rawCadence.isEmpty {
                    cadenceLabel = session.hrCap
                } else if rawCadence.localizedCaseInsensitiveContains("SPM") || rawCadence.localizedCaseInsensitiveContains("HR") {
                    cadenceLabel = rawCadence
                } else {
                    cadenceLabel = "\(rawCadence) SPM"
                }
                let summary: String
                if session.completedPrimerRun != nil {
                    summary = "Primer done • Next: \(session.sessionTitle) (\(session.mainRunDurationMinutes) min)"
                } else {
                    summary = "\(session.primerDrillTitle) (\(session.primerWorkDescription)) → \(session.sessionTitle)"
                }
                payload = CachedPrescribedShortcut(
                    validForDay: dayString,
                    title: session.sessionTitle,
                    duration: "\(session.remainingDurationMinutes) min",
                    cadenceBand: cadenceLabel,
                    structureSummary: summary,
                    isCompletedToday: false
                )
            }
        case .completedToday(let completedRun, let tomorrowSession):
            payload = CachedPrescribedShortcut(
                validForDay: dayString,
                title: "Session Complete",
                duration: completedRun.durationFormatted,
                cadenceBand: "\(completedRun.distanceFormatted) • \(completedRun.workoutType)",
                structureSummary: "Tomorrow: \(tomorrowSession.sessionTitle) (\(tomorrowSession.durationBand))",
                isCompletedToday: true
            )
        }

        guard let data = try? JSONEncoder().encode(payload) else { return }
        UserDefaults.standard.set(data, forKey: prescribedShortcutDefaultsKey)
        RunalystAppGroup.userDefaults.set(data, forKey: prescribedShortcutDefaultsKey)
    }

    /// Explicitly invalidates the cached snapshot when a workout is ingested, deleted, or settings change.
    func invalidate() {
        cachedKey = nil
        cachedState = nil
        UserDefaults.standard.removeObject(forKey: Self.prescribedShortcutDefaultsKey)
        RunalystAppGroup.userDefaults.removeObject(forKey: Self.prescribedShortcutDefaultsKey)
    }

    /// Returns cached completion metadata for `dayString` (`"yyyy-MM-dd"`, `en_US_POSIX`) if already resolved today.
    func cachedTodayCompletion(for dayString: String) -> (isCompleted: Bool, summary: String?)? {
        guard let key = cachedKey, let state = cachedState else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX")
        let cachedDay = AthleteCalibrationCore.formatDayString(date: key.dayStart, calendar: calendar)
        guard cachedDay == dayString else { return nil }
        switch state {
        case .preRun:
            return (false, nil)
        case .completedToday(let completedRun, _):
            let dist = completedRun.distanceFormatted.trimmingCharacters(in: .whitespacesAndNewlines)
            let type = completedRun.workoutType.trimmingCharacters(in: .whitespacesAndNewlines)
            let summary: String?
            if !dist.isEmpty && !type.isEmpty {
                summary = "\(dist) • \(type)"
            } else if !dist.isEmpty {
                summary = dist
            } else {
                summary = type.isEmpty ? nil : type
            }
            return (true, summary)
        }
    }

    static func computeFingerprint(runs: [RunRecord]) -> String {
        let active = runs.filter { !$0.isDeleted }
        guard let first = active.first else { return "empty" }
        var hasher = Hasher()
        hasher.combine(active.count)
        let cal = Calendar.current
        let thirtyDaysAgo = cal.date(byAdding: .day, value: -30, to: Date()) ?? Date().addingTimeInterval(-30 * 86400)
        for r in active where r.date >= thirtyDaysAgo {
            hasher.combine(r.id)
            hasher.combine(r.date.timeIntervalSince1970)
            hasher.combine(Int(r.duration))
            hasher.combine(r.isIndoor ?? false)
            hasher.combine(r.detectedTypeRaw)
            hasher.combine(r.classificationProvenanceRaw ?? "")
            hasher.combine(r.prescribedDrillName ?? "")
            hasher.combine(r.primerSegmentEndOffsetSeconds ?? -1)
            hasher.combine(r.framboiseTags.joined(separator: ","))
        }
        return "\(active.count)-\(first.id.uuidString)-\(hasher.finalize())"
    }
}
