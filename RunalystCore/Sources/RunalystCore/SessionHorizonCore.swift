import Foundation

/// Pure deterministic weekday templates and continuous horizon synthesis.
public enum SessionHorizonCore {

    // MARK: - Progressive Long Runs & Frequency Adaptation

    /// Calculates deterministic progressive long-run distance in kilometers, scaled by phase and clamped per goal.
    public static func progressiveLongRunKm(
        activeGoal: String,
        phase: TrainingPhase,
        runs: [SynthesisRunSample],
        now: Date,
        calendar: Calendar
    ) -> Double {
        let (minKm, maxKm, defaultKm): (Double, Double, Double) = {
            if activeGoal.localizedCaseInsensitiveContains("5K") {
                return (6.0, 10.0, 7.0)
            } else if activeGoal.localizedCaseInsensitiveContains("10K") {
                return (8.0, 15.0, 10.0)
            } else if activeGoal.localizedCaseInsensitiveContains("Half") {
                return (12.0, 21.0, 12.0)
            } else if activeGoal.localizedCaseInsensitiveContains("Marathon") {
                return (14.0, 32.0, 14.0)
            } else {
                return (6.0, 12.0, 8.0)
            }
        }()

        let thirtyDaysAgo = calendar.date(byAdding: .day, value: -30, to: now) ?? now.addingTimeInterval(-30 * 86400)
        let recentRuns = runs.filter { $0.date >= thirtyDaysAgo && $0.date <= now }

        guard !recentRuns.isEmpty else {
            return defaultKm
        }

        if let latest = recentRuns.sorted(by: { $0.date > $1.date }).first {
            let startOfNow = calendar.startOfDay(for: now)
            let startOfLatest = calendar.startOfDay(for: latest.date)
            let daysSinceLatest = calendar.dateComponents([.day], from: startOfLatest, to: startOfNow).day
                ?? Int(now.timeIntervalSince(latest.date) / 86400)
            if daysSinceLatest > 14 {
                return defaultKm
            }
        }

        let recentMaxKm = (recentRuns.map(\.distanceMeters).max() ?? 0.0) / 1000.0
        guard recentMaxKm > 0.0 else {
            return defaultKm
        }

        let scale = (phase == .taper) ? 0.65 : 1.10
        let scaledKm = recentMaxKm * scale
        let roundedKm = (scaledKm * 10.0).rounded() / 10.0

        return min(maxKm, max(minKm, roundedKm))
    }

    /// Resolves target active run days per week clamped to [3, 6], defaulting to 6 when both are unset.
    public static func effectiveWeeklyRunDays(
        targetDaysPerWeek: Int?,
        trailingActiveDays: Int?
    ) -> Int {
        if let target = targetDaysPerWeek {
            return min(6, max(3, target))
        }
        if let trailing = trailingActiveDays, trailing > 0 {
            return min(6, max(3, trailing))
        }
        return 6
    }

    // MARK: - Steady-State Drift & Dynamic Heart Rate Math

    /// Evaluates whether a continuous steady-state run exhibits true cardiovascular decoupling (cardiac drift).
    ///
    /// Structured interval, tempo surge, or hill repeat workouts naturally produce large HR surges across work bouts
    /// and are strictly excluded. Drops any trailing partial split (< 500 m), skips cold-start split 0,
    /// requires >= 3 full splits post-trim, compares equal-length halves when >= 4 working splits remain
    /// (or first vs. last when 2–3 working splits remain), and requires HR rise >= 12 BPM outdoors (>= 15 BPM indoors)
    /// at a steady or decelerating pace (excluding severe walking deceleration > 25 s/km).
    public static func evaluateSteadyStateSplitDrift(
        splits: [(pace: Double, hr: Int)],
        isIntervalOrTempo: Bool,
        isIndoor: Bool = false,
        splitDistancesMeters: [Double]? = nil
    ) -> Int? {
        guard !isIntervalOrTempo else { return nil }

        var validSplits = splits
        if let distances = splitDistancesMeters,
           distances.count == splits.count,
           let lastDistance = distances.last,
           lastDistance < 500.0 {
            validSplits.removeLast()
        }

        guard validSplits.count >= 3 else { return nil }

        let workingSplits = Array(validSplits.dropFirst())
        let threshold = isIndoor ? 15 : 12

        if workingSplits.count >= 4 {
            let halfCount = workingSplits.count / 2
            let firstHalf = workingSplits.prefix(halfCount)
            let secondHalf = workingSplits.suffix(halfCount)

            let firstHalfMeanPace = firstHalf.map(\.pace).reduce(0.0, +) / Double(halfCount)
            let secondHalfMeanPace = secondHalf.map(\.pace).reduce(0.0, +) / Double(halfCount)
            let paceDelta = secondHalfMeanPace - firstHalfMeanPace
            guard paceDelta >= -5.0 && paceDelta <= 25.0 else { return nil }

            let firstHalfMeanHR = Double(firstHalf.map(\.hr).reduce(0, +)) / Double(halfCount)
            let secondHalfMeanHR = Double(secondHalf.map(\.hr).reduce(0, +)) / Double(halfCount)
            guard firstHalfMeanHR > 0 && secondHalfMeanHR > 0 else { return nil }

            let hrRise = Int((secondHalfMeanHR - firstHalfMeanHR).rounded())
            return hrRise >= threshold ? hrRise : nil
        }

        guard let baselineSplit = workingSplits.first,
              let finalSplit = workingSplits.last,
              baselineSplit.hr > 0 && finalSplit.hr > 0 else {
            return nil
        }

        let paceDelta = finalSplit.pace - baselineSplit.pace
        guard paceDelta >= -5.0 && paceDelta <= 25.0 else { return nil }

        let hrRise = finalSplit.hr - baselineSplit.hr
        return hrRise >= threshold ? hrRise : nil
    }

    /// Resolves dynamic heart rate ceiling display string from athlete-specific zone ceilings.
    public static func resolveDynamicMaxHeartRate(
        zone: SessionIntensityZone,
        zone1Ceiling: Int = 135,
        zone2Ceiling: Int = 148,
        zone4TempoCeiling: Int = 158,
        zone5IntervalCeiling: Int = 168
    ) -> String {
        switch zone {
        case .rest:
            return "Rest"
        case .zone1Flush:
            return "< \(zone1Ceiling) BPM"
        case .zone2Base, .zone3Steady:
            return "< \(zone2Ceiling) BPM"
        case .zone4Tempo:
            return "< \(zone4TempoCeiling) BPM"
        case .zone5Interval:
            return "< \(zone5IntervalCeiling) BPM"
        }
    }

    // MARK: - Horizon Synthesis

    public static func synthesizeHorizon(
        startDate: Date,
        daysCount: Int = 5,
        runs: [SynthesisRunSample],
        context: AthleteSynthesisContext,
        isTomorrowRecovery: Bool = false,
        isTomorrowRest: Bool = false,
        hasRecentLongRun: Bool = false,
        recoveryHoursRemaining: Double = 0.0,
        isDeloadActive: Bool = false,
        trailingActiveDays: Int? = nil,
        zone1Ceiling: Int = 135,
        zone2Ceiling: Int = 148,
        zone4TempoCeiling: Int = 158,
        zone5IntervalCeiling: Int = 168
    ) -> [SynthesizedHorizonDay] {
        var days: [SynthesizedHorizonDay] = []
        let cal = context.calendar
        let dayNames = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

        let weightedBase = SessionSynthesisCore.computeWeightedBaseline(from: runs, priorTo: startDate, calendar: cal)
        let thirtyDaysAgoHorizon = cal.date(byAdding: .day, value: -30, to: startDate)
            ?? startDate.addingTimeInterval(-30 * 86400)
        let anchorSamples = runs
            .filter { $0.date >= thirtyDaysAgoHorizon && $0.date <= startDate }
            .map { run in
                TrainingZoneAnchorSample(
                    workingAvgPaceSecPerKm: run.workingAvgPaceSecPerKm,
                    workingAvgHeartRateBPM: run.workingAvgHeartRateBPM,
                    percentZone4: run.percentZone4,
                    detectedType: run.detectedType,
                    durationSeconds: run.durationSeconds,
                    isPrimer: run.isPrimer
                )
            }
        let anchorPace = TrainingZoneCore.resolveFitnessAnchorPace(
            samples: anchorSamples,
            fallbackBaselinePaceSecPerKm: weightedBase.pace
        )
        let matrix = TrainingZoneCore.calculateZones(
            anchorPaceSecPerKm: anchorPace,
            activeGoal: context.activeGoal,
            targetPaceSecPerKm: context.targetPaceSecPerKm
        )
        let floorSPM = SessionSynthesisCore.heightAdjustedCadenceFloor(heightCm: context.userHeightCm)

        let phase = SessionSynthesisCore.resolveTrainingPhase(
            activeGoal: context.activeGoal,
            targetDate: context.targetDate,
            now: context.now,
            runs: runs,
            calendar: cal
        )

        let longRunKm = progressiveLongRunKm(
            activeGoal: context.activeGoal,
            phase: phase,
            runs: runs,
            now: context.now,
            calendar: cal
        )

        let effectiveDays = effectiveWeeklyRunDays(
            targetDaysPerWeek: context.targetDaysPerWeek,
            trailingActiveDays: trailingActiveDays
        )

        let trajectory = SessionSynthesisCore.evaluate30DayTrajectory(
            from: runs,
            now: startDate,
            calendar: cal
        )

        let latestRun = runs.sorted { $0.date > $1.date }.first
        let limiters: SessionSynthesisCore.RecentLimiterAssessment? = {
            guard let latest = latestRun else { return nil }
            return SessionSynthesisCore.detectRecentLimiters(
                verticalRatio: latest.verticalRatio,
                verticalOscillationCm: latest.verticalOscillationCm,
                cadenceSPM: latest.workingAvgCadenceSPM,
                cadenceFloor: floorSPM,
                hasCadenceFadeTag: latest.hadCadenceFade,
                cadenceSlope: nil,
                splitCadences: []
            )
        }()

        let needsDowngrade = (trajectory.verdict == .easeUp) || isDeloadActive

        let sevenDaysAgo = cal.date(byAdding: .day, value: -7, to: context.now) ?? context.now.addingTimeInterval(-7 * 86400)
        let twentyEightDaysAgo = cal.date(byAdding: .day, value: -28, to: context.now) ?? context.now.addingTimeInterval(-28 * 86400)
        let thirtyDaysAgoBench = cal.date(byAdding: .day, value: -30, to: context.now) ?? context.now.addingTimeInterval(-30 * 86400)
        let currentWeeklyKm = runs
            .filter { !$0.isPrimer && $0.date >= sevenDaysAgo && $0.date <= context.now }
            .reduce(0.0) { $0 + ($1.distanceMeters / 1000.0) }
        let longestBenchKm = (runs
            .filter { !$0.isPrimer && $0.date >= thirtyDaysAgoBench && $0.date <= context.now }
            .map(\.distanceMeters)
            .max() ?? 0.0) / 1000.0
        let trailing28DayRuns = runs.filter { !$0.isPrimer && $0.date >= twentyEightDaysAgo && $0.date <= context.now }.count
        let benchmark = GoalBenchmarkCore.evaluate(
            goal: context.activeGoal,
            currentWeeklyKm: currentWeeklyKm,
            longestRunKm: longestBenchKm,
            userHeightCm: context.userHeightCm,
            experienceLevel: context.experienceLevel
        )
        let shouldExtendEasyForVolumeGap = !isDeloadActive
            && (trajectory.verdict == .stepItUp || trajectory.verdict == .onTrack)
            && benchmark.volumeGapKm >= 3.0

        var limiterPrimerToAttach: String? = {
            guard let lim = limiters else { return nil }
            if lim.hadExcessiveBounce {
                return "Cadence Pyramids"
            } else if lim.hadCadenceFade {
                return "Rhythm Intervals"
            }
            return nil
        }()

        let longRunWeekday = context.preferredLongRunWeekday ?? 7
        let restDaysSet = restWeekdays(effectiveDays: effectiveDays, longRunWeekday: longRunWeekday)
        let isRecoveryGoal = context.activeGoal.localizedCaseInsensitiveContains("Recovery")
            || context.activeGoal.localizedCaseInsensitiveContains("Injury")

        for offset in 0..<daysCount {
            guard let targetDate = cal.date(byAdding: .day, value: offset, to: startDate) else { continue }
            let canonicalDate = cal.startOfDay(for: targetDate)
            let weekday = cal.component(.weekday, from: canonicalDate)
            let dayName = dayNames[max(0, min(6, weekday - 1))]

            let isFirstDay = (offset == 0)
            let isTomorrow = cal.isDate(canonicalDate, inSameDayAs: cal.date(byAdding: .day, value: 1, to: context.now) ?? context.now)
            let label = isTomorrow ? "Tomorrow" : dayName

            let daysFromToday = cal.dateComponents([.day], from: cal.startOfDay(for: context.now), to: canonicalDate).day ?? (offset + 1)
            let isDayUnderMultiDayRecovery = recoveryHoursRemaining > Double(max(0, daysFromToday - 1)) * 24.0
            let isoWeek = cal.component(.weekOfYear, from: canonicalDate)
            let isMesocycleConsolidationWeek = (phase == .build && !isDeloadActive && trailing28DayRuns >= 12 && isoWeek % 4 == 0)

            var template = templateSpecForWeekday(
                weekday: weekday,
                activeGoal: context.activeGoal,
                experienceLevel: context.experienceLevel,
                useMetric: context.useMetric,
                phase: phase,
                weekOfYear: isoWeek
            )

            // Progressive long-run placement on designated weekday
            if !isRecoveryGoal && (weekday == longRunWeekday || (context.preferredLongRunWeekday == nil && weekday == 7)) {
                template = makeLongRunTemplate(
                    km: longRunKm,
                    activeGoal: context.activeGoal,
                    useMetric: context.useMetric,
                    experienceLevel: context.experienceLevel,
                    phase: phase
                )
            } else if context.preferredLongRunWeekday != nil && weekday == 7 && !isRecoveryGoal {
                template = WeekdayTemplateSpec(
                    kind: "run",
                    title: context.useMetric ? "6 km Easy Aerobic Run" : "3.5 mi Easy Aerobic Run",
                    intensityZone: .zone2Base,
                    minutesLow: 30,
                    minutesHigh: 35,
                    primerTitle: nil,
                    iconName: "figure.run"
                )
            }

            // Frequency reduction to rest days
            if effectiveDays < 6 && !isRecoveryGoal {
                if restDaysSet.contains(weekday) {
                    template = WeekdayTemplateSpec(
                        kind: "rest",
                        title: "Rest Day",
                        intensityZone: .rest,
                        minutesLow: 0,
                        minutesHigh: 0,
                        primerTitle: nil,
                        iconName: "bed.double.fill"
                    )
                } else if effectiveDays == 3 && (template.intensityZone == .zone4Tempo || template.intensityZone == .zone5Interval) && weekday != 2 && weekday != 3 {
                    let easyTitle: String = {
                        if context.activeGoal.localizedCaseInsensitiveContains("5K") {
                            return context.useMetric ? "5 km Easy Aerobic Run" : "3 mi Easy Aerobic Run"
                        } else {
                            return context.useMetric ? "6 km Easy Aerobic Run" : "3.5 mi Easy Aerobic Run"
                        }
                    }()
                    template = WeekdayTemplateSpec(
                        kind: "run",
                        title: easyTitle,
                        intensityZone: .zone2Base,
                        minutesLow: 30,
                        minutesHigh: 35,
                        primerTitle: nil,
                        iconName: "figure.run"
                    )
                }
            }

            // Recovery & rest overrides on first day
            if isFirstDay && isTomorrowRecovery {
                template = WeekdayTemplateSpec(
                    kind: "run",
                    title: "Zone 1 Recovery Flush (40m)",
                    intensityZone: .zone1Flush,
                    minutesLow: 35,
                    minutesHigh: 40,
                    primerTitle: nil,
                    iconName: "leaf.fill"
                )
            } else if isFirstDay && isTomorrowRest {
                template = WeekdayTemplateSpec(
                    kind: "rest",
                    title: "Rest Day",
                    intensityZone: .rest,
                    minutesLow: 0,
                    minutesHigh: 0,
                    primerTitle: nil,
                    iconName: "bed.double.fill"
                )
            } else if isDayUnderMultiDayRecovery && (template.intensityZone == .zone4Tempo || template.intensityZone == .zone5Interval) {
                let easyTitle: String = {
                    if context.activeGoal.localizedCaseInsensitiveContains("5K") {
                        return context.useMetric ? "5 km Easy Aerobic Run" : "3 mi Easy Aerobic Run"
                    } else {
                        return context.useMetric ? "6 km Easy Aerobic Run" : "3.5 mi Easy Aerobic Run"
                    }
                }()
                template = WeekdayTemplateSpec(
                    kind: "run",
                    title: easyTitle,
                    intensityZone: .zone2Base,
                    minutesLow: 30,
                    minutesHigh: 35,
                    primerTitle: nil,
                    iconName: "figure.run"
                )
            } else if offset == 4 && !hasRecentLongRun && !days.contains(where: { $0.sessionTitle.lowercased().contains("long") }) && !isRecoveryGoal {
                let willEncounterLongRunDay = (offset..<daysCount).contains { futureOffset in
                    guard let futureDate = cal.date(byAdding: .day, value: futureOffset, to: startDate) else { return false }
                    let fw = cal.component(.weekday, from: cal.startOfDay(for: futureDate))
                    return fw == longRunWeekday
                }
                if !willEncounterLongRunDay {
                    template = makeLongRunTemplate(
                        km: longRunKm,
                        activeGoal: context.activeGoal,
                        useMetric: context.useMetric,
                        experienceLevel: context.experienceLevel,
                        phase: phase
                    )
                }
            }

            // Trajectory / deload intensity downgrade
            if needsDowngrade && (template.intensityZone == .zone4Tempo || template.intensityZone == .zone5Interval) {
                let easyTitle: String = {
                    if context.activeGoal.localizedCaseInsensitiveContains("5K") {
                        return context.useMetric ? "5 km Easy Aerobic Run" : "3 mi Easy Aerobic Run"
                    } else {
                        return context.useMetric ? "6 km Easy Aerobic Run" : "3.5 mi Easy Aerobic Run"
                    }
                }()
                let trimmedLow = max(20, Int(round(Double(template.minutesLow) * 0.80)))
                let trimmedHigh = max(trimmedLow, Int(round(Double(template.minutesHigh) * 0.80)))
                template = WeekdayTemplateSpec(
                    kind: "run",
                    title: easyTitle,
                    intensityZone: .zone2Base,
                    minutesLow: trimmedLow,
                    minutesHigh: trimmedHigh,
                    primerTitle: nil,
                    iconName: "figure.run"
                )
            }

            template = applyVolumeAndMesocycleAdjustments(
                to: template,
                shouldExtendEasyForVolumeGap: shouldExtendEasyForVolumeGap,
                isMesocycleConsolidationWeek: isMesocycleConsolidationWeek,
                isRecoveryGoal: isRecoveryGoal,
                needsDowngrade: needsDowngrade
            )

            // Limiter primer attachment on next eligible day
            if let primer = limiterPrimerToAttach {
                if template.kind != "rest"
                    && (template.intensityZone == .zone2Base || template.intensityZone == .zone3Steady)
                    && template.primerTitle == nil
                    && !template.title.lowercased().contains("long") {
                    template = WeekdayTemplateSpec(
                        kind: template.kind,
                        title: template.title,
                        intensityZone: template.intensityZone,
                        minutesLow: template.minutesLow,
                        minutesHigh: template.minutesHigh,
                        primerTitle: primer,
                        iconName: template.iconName
                    )
                    limiterPrimerToAttach = nil
                }
            }

            let isRest = template.kind == "rest" || template.intensityZone == .rest
            let intent: DailySessionIntent = isRest ? .fullRest : (template.intensityZone == .zone1Flush ? .recoveryFlush : .train)
            let paceBand = SessionSynthesisCore.resolvePaceBand(for: template.intensityZone, matrix: matrix, useMetric: context.useMetric)
            let hrCap: String = {
                if isRest || template.intensityZone == .rest {
                    return "HR: Rest / < 125 BPM"
                }
                let dynamicMax = resolveDynamicMaxHeartRate(
                    zone: template.intensityZone,
                    zone1Ceiling: zone1Ceiling,
                    zone2Ceiling: zone2Ceiling,
                    zone4TempoCeiling: zone4TempoCeiling,
                    zone5IntervalCeiling: zone5IntervalCeiling
                )
                return "HR: \(dynamicMax)"
            }()
            let dayCadFloor: Int? = {
                if isRest { return nil }
                if template.intensityZone == .zone1Flush { return max(140, floorSPM - 6) }
                if template.intensityZone == .zone4Tempo { return max(155, floorSPM) }
                if template.intensityZone == .zone5Interval { return max(160, floorSPM) }
                return floorSPM
            }()

            let spec = PlannedSessionSpec(
                kind: isRest ? "rest" : "run",
                intent: intent,
                title: template.title,
                minutesLow: template.minutesLow,
                minutesHigh: template.minutesHigh,
                paceBand: paceBand,
                hrCap: hrCap,
                cadenceFloor: dayCadFloor,
                primerTitle: template.primerTitle,
                adjustmentTriggers: [],
                provisional: true
            )

            let formatter = DateFormatter()
            formatter.calendar = cal
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd"
            let isoId = formatter.string(from: canonicalDate)

            days.append(SynthesizedHorizonDay(
                id: isoId,
                date: canonicalDate,
                dayLabel: label,
                sessionTitle: template.title,
                iconName: template.iconName,
                isRestDay: isRest,
                spec: spec
            ))
        }

        return days
    }

    // MARK: - Frequency Reduction Helpers

    private static func restWeekdays(
        effectiveDays: Int,
        longRunWeekday: Int
    ) -> Set<Int> {
        guard effectiveDays < 6 else { return [4] }

        if effectiveDays == 5 {
            let preLong = (longRunWeekday == 1) ? 7 : (longRunWeekday - 1)
            return [4, preLong]
        } else if effectiveDays == 4 {
            if longRunWeekday == 1 {
                return [2, 4, 7]
            } else {
                return [1, 4, 6]
            }
        } else {
            // effectiveDays == 3 (4 rest days)
            if longRunWeekday == 1 {
                return [2, 4, 6, 7]
            } else {
                return [1, 3, 4, 6]
            }
        }
    }
}
