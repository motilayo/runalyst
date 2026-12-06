import Foundation

// MARK: - Weekday Templates & Duration Scaling

extension SessionHorizonCore {

    public static func templateSpecForWeekday(
        weekday: Int,
        activeGoal: String,
        experienceLevel: String,
        useMetric: Bool,
        phase: TrainingPhase = .base,
        weekOfYear: Int = 0
    ) -> WeekdayTemplateSpec {
        let (_, defaultMins) = SessionSynthesisCore.aerobicDurationForExperience(experienceLevel)

        if activeGoal.localizedCaseInsensitiveContains("5K") {
            let (q2Low, q2High) = scaledDuration(low: 30, high: 35, experienceLevel: experienceLevel, phase: phase, isQuality: true)
            let (q5Low, q5High) = scaledDuration(low: 25, high: 30, experienceLevel: experienceLevel, phase: phase, isQuality: true)
            let (lrLow, lrHigh) = scaledDuration(low: 40, high: 50, experienceLevel: experienceLevel, phase: phase, isQuality: false)
            switch weekday {
            case 1:
                return WeekdayTemplateSpec(kind: "run", title: useMetric ? "Aerobic Consistency Run (5 km)" : "Aerobic Consistency Run (3 mi)", intensityZone: .zone2Base, minutesLow: 25, minutesHigh: 35, primerTitle: nil, iconName: "figure.run")
            case 2:
                return WeekdayTemplateSpec(kind: "run", title: "4x800m 5K Rhythm Intervals (\(q2High)m)", intensityZone: .zone5Interval, minutesLow: q2Low, minutesHigh: q2High, primerTitle: "Rhythm Intervals", iconName: "flag.fill")
            case 3:
                return WeekdayTemplateSpec(kind: "run", title: useMetric ? "5 km Easy Aerobic Run" : "3 mi Easy Aerobic Run", intensityZone: .zone2Base, minutesLow: 25, minutesHigh: 30, primerTitle: nil, iconName: "figure.run")
            case 4:
                return WeekdayTemplateSpec(kind: "rest", title: "Rest Day", intensityZone: .rest, minutesLow: 0, minutesHigh: 0, primerTitle: nil, iconName: "bed.double.fill")
            case 5:
                return WeekdayTemplateSpec(kind: "run", title: "8x1 min Hill Surges (\(q5High)m)", intensityZone: .zone5Interval, minutesLow: q5Low, minutesHigh: q5High, primerTitle: "Cadence Pyramids", iconName: "flag.fill")
            case 6:
                return WeekdayTemplateSpec(kind: "run", title: useMetric ? "5 km Easy Aerobic Run" : "3 mi Easy Aerobic Run", intensityZone: .zone2Base, minutesLow: 25, minutesHigh: 30, primerTitle: nil, iconName: "figure.run")
            case 7:
                return WeekdayTemplateSpec(kind: "run", title: useMetric ? "Long Run 7 km" : "Long Run 4.5 mi", intensityZone: .zone2Base, minutesLow: lrLow, minutesHigh: lrHigh, primerTitle: nil, iconName: "point.topleft.down.to.point.bottomright.curvepath.fill")
            default:
                return WeekdayTemplateSpec(kind: "run", title: "Easy Aerobic Run", intensityZone: .zone2Base, minutesLow: 30, minutesHigh: 35, primerTitle: nil, iconName: "figure.run")
            }
        } else if activeGoal.localizedCaseInsensitiveContains("10K") {
            let isOddQualityWeek = (phase == .build || phase == .peak) && (weekOfYear % 2 == 1)
            let (q2Low, q2High) = scaledDuration(
                low: isOddQualityWeek ? 30 : 35,
                high: isOddQualityWeek ? 35 : 40,
                experienceLevel: experienceLevel,
                phase: phase,
                isQuality: true
            )
            let (q5Low, q5High) = scaledDuration(
                low: isOddQualityWeek ? 35 : 30,
                high: isOddQualityWeek ? 40 : 35,
                experienceLevel: experienceLevel,
                phase: phase,
                isQuality: true
            )
            let (lrLow, lrHigh) = scaledDuration(low: 50, high: 65, experienceLevel: experienceLevel, phase: phase, isQuality: false)
            switch weekday {
            case 1:
                return WeekdayTemplateSpec(kind: "run", title: useMetric ? "Aerobic Consistency Run (6 km)" : "Aerobic Consistency Run (3.5 mi)", intensityZone: .zone2Base, minutesLow: 30, minutesHigh: 40, primerTitle: nil, iconName: "figure.run")
            case 2:
                if isOddQualityWeek {
                    return WeekdayTemplateSpec(kind: "run", title: "6x400m VO2max Repeats (\(q2High)m)", intensityZone: .zone5Interval, minutesLow: q2Low, minutesHigh: q2High, primerTitle: "Rhythm Intervals", iconName: "flag.fill")
                }
                return WeekdayTemplateSpec(kind: "run", title: "5x1 km Threshold Intervals (\(q2High)m)", intensityZone: .zone4Tempo, minutesLow: q2Low, minutesHigh: q2High, primerTitle: "Rhythm Intervals", iconName: "flag.fill")
            case 3:
                return WeekdayTemplateSpec(kind: "run", title: useMetric ? "6 km Easy Aerobic Run" : "3.5 mi Easy Aerobic Run", intensityZone: .zone2Base, minutesLow: 30, minutesHigh: 35, primerTitle: nil, iconName: "figure.run")
            case 4:
                return WeekdayTemplateSpec(kind: "rest", title: "Rest Day", intensityZone: .rest, minutesLow: 0, minutesHigh: 0, primerTitle: nil, iconName: "bed.double.fill")
            case 5:
                let thuTitle = isOddQualityWeek ? "10K Pace Cruise Tempo (\(q5High)m)" : "Tempo Progression (\(q5High)m)"
                return WeekdayTemplateSpec(kind: "run", title: thuTitle, intensityZone: .zone4Tempo, minutesLow: q5Low, minutesHigh: q5High, primerTitle: "Tempo Surges", iconName: "bolt.fill")
            case 6:
                return WeekdayTemplateSpec(kind: "run", title: useMetric ? "6 km Easy Aerobic Run" : "3.5 mi Easy Aerobic Run", intensityZone: .zone2Base, minutesLow: 30, minutesHigh: 35, primerTitle: nil, iconName: "figure.run")
            case 7:
                return WeekdayTemplateSpec(kind: "run", title: useMetric ? "Long Run 10 km" : "Long Run 6 mi", intensityZone: .zone2Base, minutesLow: lrLow, minutesHigh: lrHigh, primerTitle: nil, iconName: "point.topleft.down.to.point.bottomright.curvepath.fill")
            default:
                return WeekdayTemplateSpec(kind: "run", title: "Easy Aerobic Run", intensityZone: .zone2Base, minutesLow: 30, minutesHigh: 35, primerTitle: nil, iconName: "figure.run")
            }
        } else if activeGoal.localizedCaseInsensitiveContains("Half") {
            let (q5Low, q5High) = scaledDuration(low: 30, high: 35, experienceLevel: experienceLevel, phase: phase, isQuality: true)
            let (lrLow, lrHigh) = scaledDuration(low: 70, high: 85, experienceLevel: experienceLevel, phase: phase, isQuality: false)
            switch weekday {
            case 1:
                return WeekdayTemplateSpec(kind: "run", title: useMetric ? "Aerobic Consistency Run (8 km)" : "Aerobic Consistency Run (5 mi)", intensityZone: .zone2Base, minutesLow: 40, minutesHigh: 50, primerTitle: nil, iconName: "figure.run")
            case 2:
                return WeekdayTemplateSpec(kind: "run", title: "Zone 2 Steady (45m)", intensityZone: .zone3Steady, minutesLow: 40, minutesHigh: 45, primerTitle: "Cadence Pyramids", iconName: "figure.run")
            case 3:
                return WeekdayTemplateSpec(kind: "run", title: useMetric ? "6 km Easy Aerobic Run" : "3.5 mi Easy Aerobic Run", intensityZone: .zone2Base, minutesLow: 30, minutesHigh: 35, primerTitle: nil, iconName: "figure.run")
            case 4:
                return WeekdayTemplateSpec(kind: "rest", title: "Rest Day", intensityZone: .rest, minutesLow: 0, minutesHigh: 0, primerTitle: nil, iconName: "bed.double.fill")
            case 5:
                return WeekdayTemplateSpec(kind: "run", title: "Tempo Surges (\(q5High)m)", intensityZone: .zone4Tempo, minutesLow: q5Low, minutesHigh: q5High, primerTitle: "Tempo Surges", iconName: "bolt.fill")
            case 6:
                return WeekdayTemplateSpec(kind: "run", title: useMetric ? "7 km Easy Aerobic Run" : "4 mi Easy Aerobic Run", intensityZone: .zone2Base, minutesLow: 35, minutesHigh: 40, primerTitle: nil, iconName: "figure.run")
            case 7:
                return WeekdayTemplateSpec(kind: "run", title: useMetric ? "Long Run 14 km" : "Long Run 8.5 mi", intensityZone: .zone2Base, minutesLow: lrLow, minutesHigh: lrHigh, primerTitle: nil, iconName: "point.topleft.down.to.point.bottomright.curvepath.fill")
            default:
                return WeekdayTemplateSpec(kind: "run", title: "Easy Aerobic Run", intensityZone: .zone2Base, minutesLow: 35, minutesHigh: 45, primerTitle: nil, iconName: "figure.run")
            }
        } else if activeGoal.localizedCaseInsensitiveContains("Marathon") {
            let (q5Low, q5High) = scaledDuration(low: 35, high: 45, experienceLevel: experienceLevel, phase: phase, isQuality: true)
            let (lrLow, lrHigh) = scaledDuration(low: 90, high: 115, experienceLevel: experienceLevel, phase: phase, isQuality: false)
            switch weekday {
            case 1:
                return WeekdayTemplateSpec(kind: "run", title: useMetric ? "Aerobic Consistency Run (10 km)" : "Aerobic Consistency Run (6 mi)", intensityZone: .zone2Base, minutesLow: 45, minutesHigh: 55, primerTitle: nil, iconName: "figure.run")
            case 2:
                return WeekdayTemplateSpec(kind: "run", title: "Marathon Pace Steady (50m)", intensityZone: .zone3Steady, minutesLow: 45, minutesHigh: 55, primerTitle: "Cadence Pyramids", iconName: "figure.run")
            case 3:
                return WeekdayTemplateSpec(kind: "run", title: useMetric ? "8 km Easy Aerobic Run" : "5 mi Easy Aerobic Run", intensityZone: .zone2Base, minutesLow: 35, minutesHigh: 45, primerTitle: nil, iconName: "figure.run")
            case 4:
                return WeekdayTemplateSpec(kind: "rest", title: "Rest Day", intensityZone: .rest, minutesLow: 0, minutesHigh: 0, primerTitle: nil, iconName: "bed.double.fill")
            case 5:
                return WeekdayTemplateSpec(kind: "run", title: "Marathon Tempo Surges (\(q5High)m)", intensityZone: .zone4Tempo, minutesLow: q5Low, minutesHigh: q5High, primerTitle: "Tempo Surges", iconName: "bolt.fill")
            case 6:
                return WeekdayTemplateSpec(kind: "run", title: useMetric ? "8 km Easy Aerobic Run" : "5 mi Easy Aerobic Run", intensityZone: .zone2Base, minutesLow: 40, minutesHigh: 45, primerTitle: nil, iconName: "figure.run")
            case 7:
                return WeekdayTemplateSpec(kind: "run", title: useMetric ? "Marathon Long Run 18 km" : "Marathon Long Run 11 mi", intensityZone: .zone2Base, minutesLow: lrLow, minutesHigh: lrHigh, primerTitle: nil, iconName: "point.topleft.down.to.point.bottomright.curvepath.fill")
            default:
                return WeekdayTemplateSpec(kind: "run", title: "Easy Aerobic Run", intensityZone: .zone2Base, minutesLow: 40, minutesHigh: 50, primerTitle: nil, iconName: "figure.run")
            }
        } else if activeGoal.localizedCaseInsensitiveContains("Recovery") || activeGoal.localizedCaseInsensitiveContains("Injury") {
            switch weekday {
            case 1:
                return WeekdayTemplateSpec(kind: "run", title: "Zone 1 Easy Aerobic (30m)", intensityZone: .zone1Flush, minutesLow: 25, minutesHigh: 30, primerTitle: nil, iconName: "leaf.fill")
            case 2:
                return WeekdayTemplateSpec(kind: "rest", title: "Rest & Mobility Day", intensityZone: .rest, minutesLow: 0, minutesHigh: 0, primerTitle: nil, iconName: "bed.double.fill")
            case 3:
                return WeekdayTemplateSpec(kind: "run", title: "Zone 1 Recovery Flush (25m)", intensityZone: .zone1Flush, minutesLow: 20, minutesHigh: 25, primerTitle: nil, iconName: "leaf.fill")
            case 4:
                return WeekdayTemplateSpec(kind: "rest", title: "Rest Day", intensityZone: .rest, minutesLow: 0, minutesHigh: 0, primerTitle: nil, iconName: "bed.double.fill")
            case 5:
                return WeekdayTemplateSpec(kind: "run", title: "Walk-Jog Progression (20m)", intensityZone: .zone1Flush, minutesLow: 15, minutesHigh: 20, primerTitle: nil, iconName: "leaf.fill")
            case 6:
                return WeekdayTemplateSpec(kind: "rest", title: "Rest Day", intensityZone: .rest, minutesLow: 0, minutesHigh: 0, primerTitle: nil, iconName: "bed.double.fill")
            case 7:
                return WeekdayTemplateSpec(kind: "run", title: "Zone 1 Easy Aerobic (30m)", intensityZone: .zone1Flush, minutesLow: 25, minutesHigh: 30, primerTitle: nil, iconName: "leaf.fill")
            default:
                return WeekdayTemplateSpec(kind: "run", title: "Recovery Flush (20m)", intensityZone: .zone1Flush, minutesLow: 15, minutesHigh: 20, primerTitle: nil, iconName: "leaf.fill")
            }
        } else {
            // Base Building
            switch weekday {
            case 1:
                return WeekdayTemplateSpec(kind: "run", title: "Aerobic Consistency Run (35m)", intensityZone: .zone2Base, minutesLow: 30, minutesHigh: 35, primerTitle: "Cadence Pyramids", iconName: "figure.run")
            case 2:
                return WeekdayTemplateSpec(kind: "run", title: useMetric ? "Aerobic Long Run (8 km)" : "Aerobic Long Run (5 mi)", intensityZone: .zone2Base, minutesLow: 45, minutesHigh: 55, primerTitle: "Strides", iconName: "point.topleft.down.to.point.bottomright.curvepath.fill")
            case 3:
                return WeekdayTemplateSpec(kind: "run", title: "Zone 2 Easy Aerobic Base", intensityZone: .zone2Base, minutesLow: max(25, defaultMins - 5), minutesHigh: defaultMins, primerTitle: "Cadence Pyramids", iconName: "figure.run")
            case 4:
                return WeekdayTemplateSpec(kind: "rest", title: "Rest Day", intensityZone: .rest, minutesLow: 0, minutesHigh: 0, primerTitle: nil, iconName: "bed.double.fill")
            case 5:
                return WeekdayTemplateSpec(kind: "run", title: "Zone 2 Easy Aerobic Base (40m)", intensityZone: .zone2Base, minutesLow: 35, minutesHigh: 40, primerTitle: nil, iconName: "figure.run")
            case 6:
                return WeekdayTemplateSpec(kind: "run", title: "Aerobic Consistency Run (30m)", intensityZone: .zone2Base, minutesLow: 25, minutesHigh: 30, primerTitle: "Rhythm Intervals", iconName: "figure.run")
            case 7:
                return WeekdayTemplateSpec(kind: "rest", title: "Rest Day", intensityZone: .rest, minutesLow: 0, minutesHigh: 0, primerTitle: nil, iconName: "bed.double.fill")
            default:
                return WeekdayTemplateSpec(kind: "run", title: "Zone 2 Steady (40m)", intensityZone: .zone2Base, minutesLow: 35, minutesHigh: 40, primerTitle: nil, iconName: "figure.run")
            }
        }
    }

    // MARK: - Template Duration & Long Run Helpers

    static func scaledDuration(
        low: Int,
        high: Int,
        experienceLevel: String,
        phase: TrainingPhase,
        isQuality: Bool
    ) -> (low: Int, high: Int) {
        var adj = 0
        if experienceLevel.localizedCaseInsensitiveContains("Novice") {
            adj -= 5
        } else if experienceLevel.localizedCaseInsensitiveContains("Advanced")
            || experienceLevel.localizedCaseInsensitiveContains("Competitive")
            || experienceLevel.localizedCaseInsensitiveContains("Elite") {
            adj += 5
        }

        switch phase {
        case .taper:
            adj -= 5
        case .build, .peak:
            adj += (isQuality ? 5 : 0)
        case .recovery:
            adj -= 5
        case .base:
            break
        }

        let newLow = max(20, low + adj)
        let newHigh = max(newLow, high + adj)
        return (newLow, newHigh)
    }

    static func applyVolumeAndMesocycleAdjustments(
        to template: WeekdayTemplateSpec,
        shouldExtendEasyForVolumeGap: Bool,
        isMesocycleConsolidationWeek: Bool,
        isRecoveryGoal: Bool,
        needsDowngrade: Bool
    ) -> WeekdayTemplateSpec {
        guard template.kind == "run" else { return template }
        var low = template.minutesLow
        var high = template.minutesHigh

        if isMesocycleConsolidationWeek {
            low = max(20, Int(round(Double(low) * 0.85)))
            high = max(low, Int(round(Double(high) * 0.85)))
        } else if shouldExtendEasyForVolumeGap,
                  !isRecoveryGoal,
                  !needsDowngrade,
                  template.intensityZone == .zone2Base,
                  !template.title.lowercased().contains("long") {
            low = min(50, low + 5)
            high = min(55, high + 5)
        }

        return WeekdayTemplateSpec(
            kind: template.kind,
            title: template.title,
            intensityZone: template.intensityZone,
            minutesLow: low,
            minutesHigh: high,
            primerTitle: template.primerTitle,
            iconName: template.iconName
        )
    }

    static func makeLongRunTemplate(
        km: Double,
        activeGoal: String,
        useMetric: Bool,
        experienceLevel: String,
        phase: TrainingPhase
    ) -> WeekdayTemplateSpec {
        let distStr: String
        if useMetric {
            distStr = (km.truncatingRemainder(dividingBy: 1) == 0) ? "\(Int(km)) km" : String(format: "%.1f km", km)
        } else {
            let miles = (km * 0.621371 * 2.0).rounded() / 2.0
            distStr = (miles.truncatingRemainder(dividingBy: 1) == 0) ? "\(Int(miles)) mi" : String(format: "%.1f mi", miles)
        }

        let isMarathon = activeGoal.localizedCaseInsensitiveContains("Marathon")
            && !activeGoal.localizedCaseInsensitiveContains("Half")
        let title = isMarathon ? "Marathon Long Run \(distStr)" : "Long Run \(distStr)"

        let baseLow = Int(round(km * 5.0))
        let baseHigh = Int(round(km * 6.5))
        let (scaledLow, scaledHigh) = scaledDuration(
            low: max(35, baseLow),
            high: max(45, baseHigh),
            experienceLevel: experienceLevel,
            phase: phase,
            isQuality: false
        )

        return WeekdayTemplateSpec(
            kind: "run",
            title: title,
            intensityZone: .zone2Base,
            minutesLow: scaledLow,
            minutesHigh: scaledHigh,
            primerTitle: nil,
            iconName: "point.topleft.down.to.point.bottomright.curvepath.fill"
        )
    }
}
