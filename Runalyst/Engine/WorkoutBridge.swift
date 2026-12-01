import Foundation
#if canImport(WorkoutKit)
@preconcurrency import WorkoutKit
#endif
import HealthKit
import RunalystCore

/// Bridges Runalyst's drill intents, HealthKit drill metadata matching, and manual drill linking.
@available(iOS 17.0, *)
@MainActor
final class WorkoutBridge {

    nonisolated private static let drillIntentsKey = "recentDrillIntents"

    nonisolated public static func clearIntents() {
        UserDefaults.standard.removeObject(forKey: drillIntentsKey)
    }

    nonisolated public static func persistIntents(_ intents: [ScheduledDrillIntent]) {
        let cutoff = Date().addingTimeInterval(-30 * 24 * 3600) // Retain 30 days of intents
        let filtered = intents.filter { $0.scheduledDate >= cutoff }
        if let data = try? JSONEncoder().encode(filtered) {
            UserDefaults.standard.set(data, forKey: drillIntentsKey)
        }
    }

    nonisolated public static func markIntentMatched(workoutID: UUID, drillTitle: String, workoutDate: Date) {
        var intents = recentIntents()
        if let index = intents.firstIndex(where: {
            $0.drillTitle == drillTitle &&
            ($0.matchedWorkoutID == nil || $0.matchedWorkoutID == workoutID) &&
            abs(workoutDate.timeIntervalSince($0.scheduledDate)) <= 48 * 3600
        }) {
            intents[index].matchedWorkoutID = workoutID
            persistIntents(intents)
        }
    }

    nonisolated public static func saveDrillIntent(_ intent: ScheduledDrillIntent) {
        var intents = recentIntents()
        // If updating an intent (like marking as matched), replace the old one
        if let index = intents.firstIndex(where: { $0.scheduledDate == intent.scheduledDate && $0.drillTitle == intent.drillTitle }) {
            intents[index] = intent
        } else {
            // Supersede any pending (unmatched) intents scheduled within the last 30 minutes.
            // A newly scheduled drill overrides any accidental previous drill taps.
            intents.removeAll { $0.matchedWorkoutID == nil && abs($0.scheduledDate.timeIntervalSince(intent.scheduledDate)) < 1800 }
            intents.append(intent)
        }
        persistIntents(intents)
    }

    nonisolated public static func recentIntents() -> [ScheduledDrillIntent] {
        guard let data = UserDefaults.standard.data(forKey: drillIntentsKey),
              let intents = try? JSONDecoder().decode([ScheduledDrillIntent].self, from: data) else {
            return []
        }
        let cutoff = Date().addingTimeInterval(-30 * 24 * 3600) // Retain 30 days of intents
        return intents.filter { $0.scheduledDate >= cutoff }
    }

    nonisolated public static func isGuidedOrThirdPartySession(workout: HKWorkout? = nil, metadata: [String: Any]? = nil) -> Bool {
        let meta = metadata ?? workout?.metadata
        if let meta = meta {
            if let isFitnessPlus = meta[HKMetadataKeyAppleFitnessPlusSession] as? Bool, isFitnessPlus {
                return true
            }
            if let isFitnessPlus = meta["HKAppleFitnessPlusSession"] as? Bool, isFitnessPlus {
                return true
            }
            if let brand = (meta[HKMetadataKeyWorkoutBrandName] as? String) ?? (meta["HKWorkoutBrandName"] as? String) {
                let lower = brand.lowercased()
                if lower.contains("fitness+") || lower.contains("apple fitness") || lower.contains("peloton") || lower.contains("nike") {
                    return true
                }
            }
            let thirdPartyKeywords = ["strava", "nike", "peloton", "garmin", "runkeeper", "zwift", "coros", "trainingpeaks", "fitness+"]
            for (key, val) in meta {
                let keyLower = key.lowercased()
                for kw in thirdPartyKeywords where keyLower.contains(kw) {
                    return true
                }
                if let strVal = val as? String {
                    let strLower = strVal.lowercased()
                    for kw in thirdPartyKeywords where strLower.contains(kw) {
                        return true
                    }
                }
            }
        }
        if let workout = workout {
            let sourceName = workout.sourceRevision.source.name.lowercased()
            let bundleId = workout.sourceRevision.source.bundleIdentifier.lowercased()
            let thirdPartyKeywords = ["strava", "nike", "peloton", "garmin", "runkeeper", "zwift", "coros", "trainingpeaks"]
            for kw in thirdPartyKeywords where sourceName.contains(kw) || bundleId.contains(kw) {
                return true
            }
        }
        return false
    }

    struct PrimerSegmentMetadata: Sendable, Equatable {
        let endOffsetSeconds: Double
        let drillId: PreRunDrillId?
        let rawDrillId: String?
        let drillTitle: String?
        let targetCadence: String?
    }

    struct MainRunSegmentMetadata: Sendable, Equatable {
        let drillId: PreRunDrillId?
        let segmentTitle: String?
    }

    nonisolated static func extractPrimerSegmentMetadata(from workout: HKWorkout) -> PrimerSegmentMetadata? {
        guard let events = workout.workoutEvents else { return nil }
        let primerEvents = events.filter { event in
            guard event.type == .segment,
                  let role = event.metadata?["RunalystSegmentRole"] as? String else {
                return false
            }
            return role.trimmingCharacters(in: .whitespacesAndNewlines)
                .localizedCaseInsensitiveCompare(SegmentRole.primer.rawValue) == .orderedSame
        }
        guard let primerEvent = primerEvents.max(by: { $0.dateInterval.end < $1.dateInterval.end }) else {
            return nil
        }
        let endOffset = primerEvent.dateInterval.end.timeIntervalSince(workout.startDate)
        guard endOffset > 0 else { return nil }

        let rawDrillId = (primerEvent.metadata?["RunalystDrillId"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let rawTitle = ((primerEvent.metadata?["RunalystDrillTitle"] as? String)
            ?? (primerEvent.metadata?["RunalystSegmentTitle"] as? String))?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let resolvedDrillId: PreRunDrillId? = {
            if let rawDrillId, !rawDrillId.isEmpty {
                if let direct = PreRunDrillId(rawValue: rawDrillId) ?? PreRunDrillId.resolve(from: rawDrillId) {
                    return direct
                }
            }
            if let rawTitle, !rawTitle.isEmpty {
                return PreRunDrillId.resolve(from: rawTitle)
            }
            return nil
        }()

        let targetCadence: String? = {
            if let rawStr = primerEvent.metadata?["RunalystTargetCadence"] as? String {
                let clean = PreRunDrill.normalizeCadenceTargetString(rawStr)
                return clean.isEmpty ? nil : clean
            }
            if let num = primerEvent.metadata?["RunalystTargetCadence"] as? NSNumber {
                return "\(num.intValue)"
            }
            return nil
        }()

        return PrimerSegmentMetadata(
            endOffsetSeconds: endOffset,
            drillId: resolvedDrillId,
            rawDrillId: rawDrillId?.isEmpty == false ? rawDrillId : nil,
            drillTitle: rawTitle?.isEmpty == false ? rawTitle : resolvedDrillId?.title,
            targetCadence: targetCadence
        )
    }

    nonisolated static func extractMainRunSegmentMetadata(from workout: HKWorkout) -> MainRunSegmentMetadata? {
        guard let events = workout.workoutEvents else { return nil }
        let mainEvents = events.filter { event in
            guard event.type == .segment,
                  let role = event.metadata?["RunalystSegmentRole"] as? String else {
                return false
            }
            return role.trimmingCharacters(in: .whitespacesAndNewlines)
                .localizedCaseInsensitiveCompare(SegmentRole.mainRun.rawValue) == .orderedSame
        }
        guard let mainEvent = mainEvents.max(by: { $0.dateInterval.end < $1.dateInterval.end }) else {
            return nil
        }
        let rawDrillId = (mainEvent.metadata?["RunalystDrillId"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let rawTitle = ((mainEvent.metadata?["RunalystSegmentTitle"] as? String)
            ?? (mainEvent.metadata?["RunalystDrillTitle"] as? String))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedDrillId = rawDrillId.flatMap { PreRunDrillId(rawValue: $0) ?? PreRunDrillId.resolve(from: $0) }
            ?? rawTitle.flatMap { PreRunDrillId.resolve(from: $0) }
        return MainRunSegmentMetadata(
            drillId: resolvedDrillId,
            segmentTitle: rawTitle?.isEmpty == false ? rawTitle : nil
        )
    }

    nonisolated static func extractAllStrings(from dict: [String: Any]?) -> [String] {
        guard let dict = dict else { return [] }
        var result: [String] = []
        for (key, val) in dict {
            // Do not let Runalyst segment role markers ("primer" / "mainRun") masquerade as "Form Primer"
            if key == "RunalystSegmentRole" { continue }
            if let s = val as? String {
                result.append(s)
            } else if let arr = val as? [String] {
                result.append(contentsOf: arr)
            } else if let arrOfDict = val as? [[String: Any]] {
                for d in arrOfDict {
                    result.append(contentsOf: extractAllStrings(from: d))
                }
            } else if let subDict = val as? [String: Any] {
                result.append(contentsOf: extractAllStrings(from: subDict))
            }
        }
        return result
    }

    nonisolated private static func resolveTargetCadence(
        for drillId: PreRunDrillId?,
        text: String? = nil,
        workoutDate: Date
    ) -> String? {
        if let text = text {
            if let openP = text.range(of: "("), let closeP = text.range(of: ")", range: openP.upperBound..<text.endIndex) {
                let inside = String(text[openP.upperBound..<closeP.lowerBound])
                if inside.localizedCaseInsensitiveContains("spm") {
                    return inside
                }
            }
        }
        if let drillId = drillId {
            return recentIntents().first(where: {
                $0.preRunDrillId == drillId.rawValue &&
                abs(workoutDate.timeIntervalSince($0.scheduledDate)) <= 48 * 3600 &&
                $0.targetCadence != nil
            })?.targetCadence
        }
        return nil
    }

    nonisolated public static func matchDrill(
        workout: HKWorkout,
        durationSeconds: Double
    ) -> ScheduledDrillIntent? {
        return matchDrill(
            workout: workout,
            durationSeconds: durationSeconds,
            buckets: [],
            baselineCadence: nil
        )
    }

    nonisolated public static func matchDrill(
        workout: HKWorkout,
        durationSeconds: Double,
        buckets: [BucketData] = [],
        baselineCadence: Int? = nil,
        zone4Threshold: Double = 161.5,
        zone2Threshold: Double = 142.0,
        zone1Threshold: Double = 125.0,
        customWorkout: CustomWorkout? = nil,
        zoneConfig: Any? = nil
    ) -> ScheduledDrillIntent? {
        guard !isGuidedOrThirdPartySession(workout: workout, metadata: workout.metadata) else {
            return nil
        }

        let workoutDate = workout.startDate
        let primerSegment = extractPrimerSegmentMetadata(from: workout)
        let effectiveDuration = primerSegment?.endOffsetSeconds ?? durationSeconds
        let effectiveBuckets: [BucketData] = {
            guard let primerOffset = primerSegment?.endOffsetSeconds, !buckets.isEmpty else {
                return buckets
            }
            let slicedCore = TelemetrySliceCore.sliceBuckets(
                buckets.map { $0.toTelemetryBucket() },
                startSeconds: 0.0,
                endSeconds: primerOffset,
                workoutStart: workoutDate
            )
            return slicedCore.map(BucketData.init(from:))
        }()

        // 0. Runalyst Unified Session Primer Segment Metadata (highest priority when RunalystDrillId is present)
        if let primerSegment,
           let drillId = primerSegment.drillId,
           !drillId.isAerobicContinuous {
            return ScheduledDrillIntent(
                drillTitle: drillId.title,
                preRunDrillId: drillId.rawValue,
                scheduledDate: workoutDate,
                durationMinutes: max(1, Int(round(primerSegment.endOffsetSeconds / 60.0))),
                targetCadence: primerSegment.targetCadence
                    ?? resolveTargetCadence(for: drillId, text: primerSegment.drillTitle, workoutDate: workoutDate)
            )
        }

        var allMetadataStrings: [String] = []

        // Extract metadata strings recursively from workout
        allMetadataStrings.append(contentsOf: extractAllStrings(from: workout.metadata))

        // Extract metadata strings from workout activities
        for activity in workout.workoutActivities {
            allMetadataStrings.append(contentsOf: extractAllStrings(from: activity.metadata))
        }

        // Extract metadata strings from workout events (skip mainRun segment metadata when primer boundary is present)
        if let events = workout.workoutEvents {
            for event in events {
                if let role = event.metadata?["RunalystSegmentRole"] as? String,
                   role.trimmingCharacters(in: .whitespacesAndNewlines)
                       .localizedCaseInsensitiveCompare(SegmentRole.mainRun.rawValue) == .orderedSame {
                    continue
                }
                allMetadataStrings.append(contentsOf: extractAllStrings(from: event.metadata))
            }
        }

        // 1. Direct Metadata Check (highest priority: authentic HealthKit/WorkoutKit workout title)
        for text in allMetadataStrings {
            if let resolved = PreRunDrillId.resolve(from: text), !resolved.isAerobicContinuous {
                return ScheduledDrillIntent(
                    drillTitle: resolved.title,
                    preRunDrillId: resolved.rawValue,
                    scheduledDate: workoutDate,
                    durationMinutes: max(1, Int(round(effectiveDuration / 60.0))),
                    targetCadence: resolveTargetCadence(for: resolved, text: text, workoutDate: workoutDate)
                )
            }
            for candidate in PreRunDrillId.techniqueDrills {
                let singularTitle = candidate.title.hasSuffix("s") ? String(candidate.title.dropLast()) : candidate.title
                if text.localizedCaseInsensitiveContains(candidate.title) ||
                   text.localizedCaseInsensitiveContains(singularTitle) ||
                   (!candidate.rawValue.isEmpty && text.localizedCaseInsensitiveContains(candidate.rawValue)) {
                    return ScheduledDrillIntent(
                        drillTitle: candidate.title,
                        preRunDrillId: candidate.rawValue,
                        scheduledDate: workoutDate,
                        durationMinutes: max(1, Int(round(effectiveDuration / 60.0))),
                        targetCadence: resolveTargetCadence(for: candidate, text: text, workoutDate: workoutDate)
                    )
                }
            }
        }

        // 2. WorkoutKit CustomWorkout Check (iOS 17+)
        if let custom = customWorkout, let name = custom.displayName {
            if let resolved = PreRunDrillId.resolve(from: name), !resolved.isAerobicContinuous {
                return ScheduledDrillIntent(
                    drillTitle: resolved.title,
                    preRunDrillId: resolved.rawValue,
                    scheduledDate: workoutDate,
                    durationMinutes: max(1, Int(round(effectiveDuration / 60.0))),
                    targetCadence: resolveTargetCadence(for: resolved, text: name, workoutDate: workoutDate)
                )
            }
            for candidate in PreRunDrillId.techniqueDrills {
                let singularTitle = candidate.title.hasSuffix("s") ? String(candidate.title.dropLast()) : candidate.title
                if name.localizedCaseInsensitiveContains(candidate.title) ||
                   name.localizedCaseInsensitiveContains(singularTitle) ||
                   (!candidate.rawValue.isEmpty && name.localizedCaseInsensitiveContains(candidate.rawValue)) {
                    return ScheduledDrillIntent(
                        drillTitle: candidate.title,
                        preRunDrillId: candidate.rawValue,
                        scheduledDate: workoutDate,
                        durationMinutes: max(1, Int(round(effectiveDuration / 60.0))),
                        targetCadence: resolveTargetCadence(for: candidate, text: name, workoutDate: workoutDate)
                    )
                }
            }
        }

        // 3. Structural Entities: HKWorkoutActivity & HKWorkoutEvent (Apple Watch intervals / laps)
        // Only classify via structural/autonomous pattern recognition if the run (or primer segment) is within pre-run drill duration bounds (<= 22 min)
        let thirtyDayCadence = baselineCadence ?? 155
        let scopedActivities: [HKWorkoutActivity] = {
            guard let primerOffset = primerSegment?.endOffsetSeconds else {
                return workout.workoutActivities
            }
            return TelemetrySliceCore.slice(
                workout.workoutActivities,
                workoutStart: workoutDate,
                startSeconds: 0.0,
                endSeconds: primerOffset,
                timestamp: \.startDate,
                durationSeconds: \.duration
            )
        }()
        if effectiveDuration <= 1320, scopedActivities.count >= 4 {
            if let activityMatch = DrillPatternRecognizer.recognizeFromActivities(
                activities: scopedActivities,
                buckets: effectiveBuckets,
                baselineCadence: thirtyDayCadence
            ) {
                return ScheduledDrillIntent(
                    drillTitle: activityMatch.drillId.title,
                    preRunDrillId: activityMatch.drillId.rawValue,
                    scheduledDate: workoutDate,
                    durationMinutes: max(1, Int(round(effectiveDuration / 60.0))),
                    targetCadence: primerSegment?.targetCadence
                        ?? resolveTargetCadence(for: activityMatch.drillId, workoutDate: workoutDate)
                )
            }
        }

        let scopedEvents: [HKWorkoutEvent] = {
            let rawEvents = (workout.workoutEvents ?? []).filter { $0.metadata?["RunalystSegmentRole"] == nil }
            guard let primerOffset = primerSegment?.endOffsetSeconds else {
                return rawEvents
            }
            return TelemetrySliceCore.slice(
                rawEvents,
                workoutStart: workoutDate,
                startSeconds: 0.0,
                endSeconds: primerOffset,
                timestamp: { $0.dateInterval.start },
                durationSeconds: { $0.dateInterval.duration }
            )
        }()
        if effectiveDuration <= 1320, scopedEvents.filter({ $0.type == .lap || $0.type == .segment }).count >= 4 {
            if let eventMatch = DrillPatternRecognizer.recognizeFromEvents(
                events: scopedEvents,
                buckets: effectiveBuckets,
                baselineCadence: thirtyDayCadence
            ) {
                return ScheduledDrillIntent(
                    drillTitle: eventMatch.drillId.title,
                    preRunDrillId: eventMatch.drillId.rawValue,
                    scheduledDate: workoutDate,
                    durationMinutes: max(1, Int(round(effectiveDuration / 60.0))),
                    targetCadence: primerSegment?.targetCadence
                        ?? resolveTargetCadence(for: eventMatch.drillId, workoutDate: workoutDate)
                )
            }
        }

        // 4. Intent Heuristic Fallback (scheduled drill within 48h of workout)
        let matchingIntents = recentIntents().filter { intent in
            if let matchedID = intent.matchedWorkoutID, matchedID != workout.uuid { return false }
            let timeDiff = workoutDate.timeIntervalSince(intent.scheduledDate)
            guard timeDiff >= -3600 && timeDiff <= 48 * 3600 else { return false }

            let expectedDuration = Double(intent.durationMinutes * 60)
            if effectiveDuration > 0 {
                let minAllowed = max(180.0, expectedDuration * 0.40)
                let maxAllowed = max(expectedDuration * 2.5, expectedDuration + 1200.0)
                guard effectiveDuration >= minAllowed && effectiveDuration <= maxAllowed else { return false }
            }
            return true
        }

        // Prefer the most recently scheduled matching intent (user's latest intended drill)
        if let bestIntent = matchingIntents.max(by: { $0.scheduledDate < $1.scheduledDate }) {
            return bestIntent
        }

        // 5. Autonomous Biomechanical Pattern Recognition (from 15s BucketData)
        if !effectiveBuckets.isEmpty {
            if let patternMatch = DrillPatternRecognizer.recognizeDrill(
                buckets: effectiveBuckets,
                baselineCadence: thirtyDayCadence,
                workoutDuration: effectiveDuration,
                zone4Threshold: zone4Threshold,
                zone2Threshold: zone2Threshold,
                zone1Threshold: zone1Threshold
            ), effectiveDuration <= 1320 && !patternMatch.drillId.isAerobicContinuous {
                return ScheduledDrillIntent(
                    drillTitle: patternMatch.drillId.title,
                    preRunDrillId: patternMatch.drillId.rawValue,
                    scheduledDate: workoutDate,
                    durationMinutes: max(1, Int(round(effectiveDuration / 60.0))),
                    targetCadence: primerSegment?.targetCadence
                        ?? resolveTargetCadence(for: patternMatch.drillId, workoutDate: workoutDate)
                )
            }
        }

        return nil
    }

    nonisolated public static func matchDrill(
        workoutDate: Date,
        durationSeconds: Double,
        metadata: [String: Any]? = nil,
        buckets: [BucketData] = [],
        baselineCadence: Int? = nil,
        zone4Threshold: Double = 161.5,
        zone2Threshold: Double = 142.0,
        zone1Threshold: Double = 125.0
    ) -> ScheduledDrillIntent? {
        guard !isGuidedOrThirdPartySession(metadata: metadata) else {
            return nil
        }

        let allMetadataStrings: [String] = extractAllStrings(from: metadata)

        // 1. Direct Metadata Check
        for text in allMetadataStrings {
            if let resolved = PreRunDrillId.resolve(from: text), !resolved.isAerobicContinuous {
                return ScheduledDrillIntent(
                    drillTitle: resolved.title,
                    preRunDrillId: resolved.rawValue,
                    scheduledDate: workoutDate,
                    durationMinutes: max(1, Int(round(durationSeconds / 60.0))),
                    targetCadence: resolveTargetCadence(for: resolved, text: text, workoutDate: workoutDate)
                )
            }
            for candidate in PreRunDrillId.techniqueDrills {
                let singularTitle = candidate.title.hasSuffix("s") ? String(candidate.title.dropLast()) : candidate.title
                if text.localizedCaseInsensitiveContains(candidate.title) ||
                   text.localizedCaseInsensitiveContains(singularTitle) ||
                   (!candidate.rawValue.isEmpty && text.localizedCaseInsensitiveContains(candidate.rawValue)) {
                    return ScheduledDrillIntent(
                        drillTitle: candidate.title,
                        preRunDrillId: candidate.rawValue,
                        scheduledDate: workoutDate,
                        durationMinutes: max(1, Int(round(durationSeconds / 60.0))),
                        targetCadence: resolveTargetCadence(for: candidate, text: text, workoutDate: workoutDate)
                    )
                }
            }
        }

        // 2. Intent Heuristic Fallback
        let intents = recentIntents()
        let matchingIntents = intents.filter { intent in
            if intent.matchedWorkoutID != nil { return false }
            let timeDiff = workoutDate.timeIntervalSince(intent.scheduledDate)
            guard timeDiff >= -3600 && timeDiff <= 48 * 3600 else { return false }

            let expectedDuration = Double(intent.durationMinutes * 60)
            if durationSeconds > 0 {
                let minAllowed = max(180.0, expectedDuration * 0.40)
                let maxAllowed = max(expectedDuration * 2.5, expectedDuration + 1200.0)
                guard durationSeconds >= minAllowed && durationSeconds <= maxAllowed else { return false }
            }
            return true
        }

        if let best = matchingIntents.min(by: {
            abs(workoutDate.timeIntervalSince($0.scheduledDate)) < abs(workoutDate.timeIntervalSince($1.scheduledDate))
        }) {
            return best
        }

        // 3. Autonomous Biomechanical Pattern Recognition
        if !buckets.isEmpty {
            let thirtyDayCadence = baselineCadence ?? 155
            if let patternMatch = DrillPatternRecognizer.recognizeDrill(
                buckets: buckets,
                baselineCadence: thirtyDayCadence,
                workoutDuration: durationSeconds,
                zone4Threshold: zone4Threshold,
                zone2Threshold: zone2Threshold,
                zone1Threshold: zone1Threshold
            ), durationSeconds <= 1320 && !patternMatch.drillId.isAerobicContinuous {
                return ScheduledDrillIntent(
                    drillTitle: patternMatch.drillId.title,
                    preRunDrillId: patternMatch.drillId.rawValue,
                    scheduledDate: workoutDate,
                    durationMinutes: max(1, Int(round(durationSeconds / 60.0))),
                    targetCadence: resolveTargetCadence(for: patternMatch.drillId, workoutDate: workoutDate)
                )
            }
        }

        return nil
    }

    /// Records a drill launch intent locally for 48-hour post-workout recognition.
    nonisolated static func recordDrillIntent(for dto: DrillPrescriptionDTO, scheduledDate: Date = Date()) {
        let preRunId = PreRunDrillId(rawValue: dto.preRunDrillId ?? "") ?? .strides
        let duration: DrillDuration = {
            if let raw = dto.durationMinutes {
                return DrillDuration.nearest(toMinutes: raw)
            }
            return preRunId.defaultDuration
        }()
        let haptic = HapticFeedbackMode(rawValue: dto.hapticMode ?? "") ?? .on
        let readiness = ReadinessState(rawValue: dto.readinessState ?? "") ?? .productive
        let isIndoor = dto.isIndoor ?? UserDefaults.standard.bool(forKey: "preferredWorkoutIsIndoor")
        let customTitle = dto.title.isEmpty ? nil : dto.title
        let drill = PreRunDrill(
            id: preRunId,
            previousCadence: dto.previousCadence,
            targetCadence: dto.targetCadence,
            duration: duration,
            hapticMode: haptic,
            readinessState: readiness,
            isIndoor: isIndoor,
            customDisplayName: customTitle
        )
        let effectiveMinutes = max(1, Int(round(Double(drill.totalPhasesDurationSeconds) / 60.0)))
        let intent = ScheduledDrillIntent(
            drillTitle: drill.id.title,
            preRunDrillId: drill.id.rawValue,
            scheduledDate: scheduledDate,
            durationMinutes: effectiveMinutes,
            targetCadence: drill.computedCadence ?? dto.targetCadence,
            matchedWorkoutID: nil,
            isIndoor: isIndoor
        )
        saveDrillIntent(intent)
    }

    /// Links a drill to a run record without overriding its native classification
    @MainActor public static func linkDrill(
        to runRecord: RunRecord,
        drillId: PreRunDrillId,
        baselineCadence: Double? = nil
    ) {
        let allIds = PreRunDrillId.allCases.map(\.rawValue)
        let allTitles = PreRunDrillId.allCases.map(\.title)
        runRecord.framboiseTags.removeAll {
            $0.hasPrefix("drill:") ||
            $0.hasPrefix("drillIntervals:") ||
            $0.hasPrefix("drillWorkCadence:") ||
            $0.hasPrefix("drillRecCadence:") ||
            $0.hasPrefix("drillReps:") ||
            $0.hasPrefix("drillRepDetails:") ||
            $0 == "prescribedDrill" ||
            $0 == "userLinkedDrill" ||
            $0 == "userUnlinkedDrill" ||
            allIds.contains($0) ||
            allTitles.contains($0) ||
            $0.isEmpty
        }
        runRecord.framboiseTags.append("prescribedDrill")
        runRecord.framboiseTags.append("userLinkedDrill")
        runRecord.framboiseTags.append(drillId.rawValue)
        runRecord.framboiseTags.append("drill:\(drillId.title)")

        // Resolve authentic 30-day baseline strictly prior to this workout
        let effectiveBaseline: Int = {
            if let b = baselineCadence, b > 0 {
                return Int(round(b))
            }
            if let historical = runRecord.computeHistoricalBaselineCadence(), historical > 0 {
                return Int(round(historical))
            }
            return 155
        }()

        // Purge any stale intent matching this workout and bind the new drill intent
        var intents = recentIntents()
        intents.removeAll { $0.matchedWorkoutID == runRecord.hkWorkoutID }
        let effectiveDuration: TimeInterval = {
            if let primerOffset = runRecord.primerSegmentEndOffsetSeconds, primerOffset > 0 {
                return min(runRecord.duration, primerOffset)
            }
            return runRecord.duration
        }()
        let newIntent = ScheduledDrillIntent(
            drillTitle: drillId.title,
            preRunDrillId: drillId.rawValue,
            scheduledDate: runRecord.date,
            durationMinutes: max(1, Int(round(effectiveDuration / 60.0))),
            matchedWorkoutID: runRecord.hkWorkoutID
        )
        intents.append(newIntent)
        persistIntents(intents)

        // Update insight drill recommendations
        let template = DrillTemplate.template(for: drillId)
        let targetCadenceInt = template.calculateTargetCadence(effectiveBaseline)
        if let recs = runRecord.insight?.drillRecommendations, !recs.isEmpty {
            var found = false
            for rec in recs {
                if rec.drillTitle == drillId.title || rec.preRunDrillId == drillId.rawValue {
                    rec.isCompleted = true
                    found = true
                } else {
                    rec.isCompleted = false
                }
            }
            if !found {
                let newRec = DrillRecommendation(
                    drillTitle: template.title,
                    preRunDrillId: template.id.rawValue,
                    drillPurpose: template.defaultPurpose,
                    drillWork: template.defaultWork,
                    drillCues: template.generateInstructionalCue(targetCadenceInt),
                    drillEffort: template.defaultEffort,
                    drillRecovery: template.defaultRecovery,
                    targetCadence: "\(targetCadenceInt) SPM",
                    previousCadence: effectiveBaseline,
                    isCompleted: true
                )
                runRecord.insight?.drillRecommendations?.insert(newRec, at: 0)
            }
        }
        if let rec = runRecord.insight?.drillRecommendation {
            if rec.drillTitle == drillId.title || rec.preRunDrillId == drillId.rawValue {
                rec.isCompleted = true
            } else {
                rec.isCompleted = false
            }
        }

        let isCombinedMainWorkout = (runRecord.primerSegmentEndOffsetSeconds ?? 0) > 0 && !runRecord.isPrimerWorkout
        if !isCombinedMainWorkout,
           let parentClass = PreRunDrillId.correspondingClassification(for: drillId.title),
           runRecord.detectedTypeRaw != parentClass {
            runRecord.detectedTypeRaw = parentClass
        }

        // Recalculate interval scorecard for the newly linked drill using authentic baseline
        Task {
            if let workout = try? await HealthKitManager.shared.fetchWorkout(with: runRecord.hkWorkoutID),
               let buckets = try? await HealthKitManager.shared.fetchBucketedSamples(for: workout),
               !buckets.isEmpty {
                let oscDelta = (runRecord.workingAvgVerticalOscillation ?? 9.5) - 9.5
                let summary = DrillIntervalEvaluator.evaluate(
                    workout: workout,
                    buckets: buckets,
                    drillId: drillId,
                    baselineCadence: effectiveBaseline,
                    workoutDuration: runRecord.duration,
                    oscDelta: oscDelta,
                    primerSegmentEndOffsetSeconds: runRecord.primerSegmentEndOffsetSeconds,
                    workoutStartDate: workout.startDate,
                    isIndoor: runRecord.isIndoor ?? runRecord.signature?.isIndoor ?? false
                )
                runRecord.framboiseTags.removeAll {
                    $0.hasPrefix("drillIntervals:") ||
                    $0.hasPrefix("drillWorkCadence:") ||
                    $0.hasPrefix("drillRecCadence:") ||
                    $0.hasPrefix("drillReps:") ||
                    $0.hasPrefix("drillRepDetails:")
                }
                for tag in summary.framboiseTags where !runRecord.framboiseTags.contains(tag) {
                    runRecord.framboiseTags.append(tag)
                }
                try? runRecord.modelContext?.save()
            }
        }

        try? runRecord.modelContext?.save()
    }

    /// Unlinks a drill from a run record, restoring standard classification properties
    @MainActor public static func unlinkDrill(from runRecord: RunRecord) {
        let allIds = PreRunDrillId.allCases.map(\.rawValue)
        let allTitles = PreRunDrillId.allCases.map(\.title)
        runRecord.framboiseTags.removeAll {
            $0.hasPrefix("drill:") ||
            $0.hasPrefix("drillIntervals:") ||
            $0.hasPrefix("drillWorkCadence:") ||
            $0.hasPrefix("drillRecCadence:") ||
            $0.hasPrefix("drillReps:") ||
            $0.hasPrefix("drillRepDetails:") ||
            $0 == "prescribedDrill" ||
            $0 == "userLinkedDrill" ||
            $0 == "userUnlinkedDrill" ||
            allIds.contains($0) ||
            allTitles.contains($0) ||
            $0.isEmpty
        }
        runRecord.framboiseTags.append("userUnlinkedDrill")

        var intents = recentIntents()
        intents.removeAll { $0.matchedWorkoutID == runRecord.hkWorkoutID }
        persistIntents(intents)

        if let recs = runRecord.insight?.drillRecommendations {
            for rec in recs {
                rec.isCompleted = false
            }
        }
        if let rec = runRecord.insight?.drillRecommendation {
            rec.isCompleted = false
        }
        try? runRecord.modelContext?.save()
    }
}
