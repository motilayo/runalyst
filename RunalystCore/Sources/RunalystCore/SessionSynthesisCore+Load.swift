import Foundation

// MARK: - Cumulative Daily Load

public struct CumulativeDailyLoad: Sendable, Equatable, Codable {
    public let totalDurationSeconds: Double
    public let maxPercentZone4: Double
    public let hasHighIntensityOrLongDuration: Bool
    public let runCount: Int

    public init(
        totalDurationSeconds: Double,
        maxPercentZone4: Double,
        hasHighIntensityOrLongDuration: Bool,
        runCount: Int
    ) {
        self.totalDurationSeconds = totalDurationSeconds
        self.maxPercentZone4 = maxPercentZone4
        self.hasHighIntensityOrLongDuration = hasHighIntensityOrLongDuration
        self.runCount = runCount
    }
}

// MARK: - Load & Volume Helpers

extension SessionSynthesisCore {

    public typealias CumulativeDailyLoad = RunalystCore.CumulativeDailyLoad

    public static func hasRecentQualityStimulus(
        runs: [SynthesisRunSample],
        withinHours: Double = 48.0,
        of now: Date
    ) -> Bool {
        let cutoff = now.addingTimeInterval(-withinHours * 3600.0)
        return runs.contains { run in
            guard run.date >= cutoff && run.date <= now else { return false }
            guard run.durationSeconds >= 900.0 else { return false }
            if run.percentZone4 >= 0.25 {
                return true
            }
            let type = run.detectedType.lowercased()
            return type == "intervals"
                || type == "pyramids"
                || type == "tempo run"
                || type == "tempo"
                || type == "fartlek"
                || type.contains("interval")
                || type.contains("pyramid")
                || type.contains("tempo")
                || type.contains("fartlek")
                || type.contains("surge")
                || type.contains("threshold")
                || type.contains("progression")
        }
    }

    public static func weeklyRunCountAndMinutes(
        runs: [SynthesisRunSample],
        priorTo now: Date,
        calendar: Calendar
    ) -> (count: Int, minutes: Double) {
        let sevenDaysAgo = calendar.date(byAdding: .day, value: -7, to: now) ?? now.addingTimeInterval(-7 * 86400.0)
        let weeklyRuns = runs.filter { $0.date >= sevenDaysAgo && $0.date <= now && $0.durationSeconds > 0 }
        let totalSeconds = weeklyRuns.reduce(0.0) { $0 + $1.durationSeconds }
        return (count: weeklyRuns.count, minutes: totalSeconds / 60.0)
    }

    public static func cumulativeDailyLoad(runsOnDay: [SynthesisRunSample]) -> CumulativeDailyLoad {
        guard !runsOnDay.isEmpty else {
            return CumulativeDailyLoad(
                totalDurationSeconds: 0.0,
                maxPercentZone4: 0.0,
                hasHighIntensityOrLongDuration: false,
                runCount: 0
            )
        }
        let totalDuration = runsOnDay.reduce(0.0) { $0 + $1.durationSeconds }
        let maxZ4 = runsOnDay.map(\.percentZone4).max() ?? 0.0
        let hasQuality = runsOnDay.contains { run in
            if run.isPrimer && run.percentZone4 < 0.25 { return false }
            let dt = run.detectedType.lowercased()
            let isQualityType = dt.contains("interval")
                || dt.contains("pyramid")
                || dt.contains("tempo")
                || dt.contains("fartlek")
                || dt.contains("long")
            return isQualityType || run.percentZone4 >= 0.35
        }
        let hasLongDuration = totalDuration >= 4500.0
        let hasHighIntensityOrLongDuration = hasQuality || hasLongDuration
        return CumulativeDailyLoad(
            totalDurationSeconds: totalDuration,
            maxPercentZone4: maxZ4,
            hasHighIntensityOrLongDuration: hasHighIntensityOrLongDuration,
            runCount: runsOnDay.count
        )
    }

    public static func recentBoundedDriftRun(
        runs: [SynthesisRunSample],
        withinHours: Double = 48.0,
        of now: Date
    ) -> SynthesisRunSample? {
        let cutoff = now.addingTimeInterval(-withinHours * 3600.0)
        return runs
            .filter { $0.date >= cutoff && $0.date <= now }
            .max(by: { $0.date < $1.date })
    }
}
