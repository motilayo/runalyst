import SwiftUI
import SwiftData

struct UserProfileView: View {
    @Query(sort: \RunRecord.date, order: .reverse) private var runRecords: [RunRecord]

    @AppStorage("runnerName") private var runnerName: String = ""
    @AppStorage("runnerAge") private var runnerAge: Int = 0
    @AppStorage("useMetricSystem") private var useMetricSystem: Bool = Locale.current.measurementSystem == .metric
    @AppStorage("trainingGoal") private var trainingGoal: String = "5K Race"
    @AppStorage("userExperienceLevel") private var userExperienceLevel: String = "Auto"
    @AppStorage("userHeightCm") private var userHeightCm: Double = 175.0
    @AppStorage("cachedVO2Max") private var cachedVO2Max: Double = 0.0
    @AppStorage("targetRaceDateTimestamp") private var targetRaceDateTimestamp: Double = 0
    @AppStorage("targetFinishTimeSeconds") private var targetFinishTimeSeconds: Double = 0
    @AppStorage("targetDaysPerWeek") private var targetDaysPerWeek: Int = 0
    @AppStorage("preferredLongRunWeekday") private var preferredLongRunWeekday: Int = 1

    let goalOptions = [
        "5K Race",
        "10K Race",
        "Half Marathon",
        "Marathon",
        "Base Building",
        "Injury Recovery",
        "Just for Fun"
    ]

    var body: some View {
        let profile = RunnerProfile.compute(
            from: runRecords,
            trainingGoal: trainingGoal,
            experienceLevel: userExperienceLevel == "Auto" ? nil : userExperienceLevel,
            userHeightCm: userHeightCm,
            runnerName: runnerName.isEmpty ? nil : runnerName,
            runnerAge: runnerAge > 0 ? runnerAge : nil,
            vo2Max: cachedVO2Max > 0 ? cachedVO2Max : nil
        )

        Form {
            Section(
                header: Text("Runner Identity"),
                footer: Text(userExperienceLevel == "Auto"
                    ? "Experience level and goal benchmarks are automatically calibrated from your 30-day running volume, frequency, and personal records."
                    : "Manual override active. Select 'Auto' to let Runalyst calibrate your experience level from your running telemetry.")
            ) {
                HStack {
                    Text("Name")
                    Spacer()
                    TextField("Runner", text: $runnerName)
                        .multilineTextAlignment(.trailing)
                        .foregroundColor(.secondary)
                }

                Stepper(value: $runnerAge, in: 0...100) {
                    HStack {
                        Text("Age")
                        Spacer()
                        Text(runnerAge > 0 ? "\(runnerAge) yrs" : "Optional")
                            .foregroundColor(.secondary)
                    }
                }

                Picker("Training Goal", selection: $trainingGoal) {
                    ForEach(goalOptions, id: \.self) { option in
                        Text(option).tag(option)
                    }
                }

                Picker("Experience Level", selection: $userExperienceLevel) {
                    Text("Auto (\(profile.calculatedExperienceLevel))").tag("Auto")
                    ForEach(RunnerProfile.experienceLevelOptions, id: \.self) { option in
                        Text(option).tag(option)
                    }
                }

                HStack {
                    Text("Height")
                    Spacer()
                    Stepper(
                        value: $userHeightCm,
                        in: 130...220,
                        step: 1
                    ) {
                        if useMetricSystem {
                            Text("\(Int(userHeightCm)) cm")
                                .foregroundColor(.secondary)
                        } else {
                            let totalInches = Int((userHeightCm / 2.54).rounded())
                            let feet = totalInches / 12
                            let inches = totalInches % 12
                            Text("\(feet)'\(inches)\" (\(Int(userHeightCm)) cm)")
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }

            Section(
                header: Text("Goal Timeline & Schedule"),
                footer: Text("Runalyst uses your race target date and weekly schedule preferences to synthesize progressive mesocycles and periodized long runs.")
            ) {
                Toggle("Target Race Date", isOn: hasTargetRaceDate)

                if targetRaceDateTimestamp > 0 {
                    DatePicker(
                        "Race Date",
                        selection: targetRaceDateBinding,
                        in: targetRaceDateRange,
                        displayedComponents: .date
                    )
                }

                Picker("Target Finish Time", selection: $targetFinishTimeSeconds) {
                    ForEach(finishTimeOptions, id: \.seconds) { option in
                        Text(option.label).tag(option.seconds)
                    }
                }

                if targetFinishTimeSeconds > 0 {
                    Stepper(
                        value: $targetFinishTimeSeconds,
                        in: 300...86400,
                        step: 60
                    ) {
                        HStack {
                            Text("Fine-Tune Time")
                            Spacer()
                            Text(formattedFinishTime(targetFinishTimeSeconds))
                                .foregroundColor(.secondary)
                                .monospacedDigit()
                        }
                    }
                }

                Picker("Run Days / Week", selection: $targetDaysPerWeek) {
                    Text("Auto (Habitual)").tag(0)
                    Text("3 days / week").tag(3)
                    Text("4 days / week").tag(4)
                    Text("5 days / week").tag(5)
                    Text("6 days / week").tag(6)
                }

                Picker("Preferred Long Run Day", selection: $preferredLongRunWeekday) {
                    Text("Sunday").tag(1)
                    Text("Monday").tag(2)
                    Text("Tuesday").tag(3)
                    Text("Wednesday").tag(4)
                    Text("Thursday").tag(5)
                    Text("Friday").tag(6)
                    Text("Saturday").tag(7)
                }
            }

            Section(
                header: Text("Current 30-Day Training Load"),
                footer: Text("Runalyst automatically tracks your empirical load, cadence floor, and goal readiness from your last 30 days of workout telemetry.")
            ) {
                HStack {
                    Text("Athletic Maturity Tier")
                    Spacer()
                    HStack(spacing: 4) {
                        if profile.isAutoCalculated {
                            Image(systemName: "sparkles")
                                .font(.caption2)
                                .foregroundColor(.purple)
                        }
                        Text(profile.experienceLevel)
                            .foregroundColor(.secondary)
                    }
                }

                HStack {
                    Text("VO2 Max")
                    Spacer()
                    Text(cachedVO2Max > 0 ? String(format: "%.1f mL/kg/min", cachedVO2Max) : "Syncing HealthKit...")
                        .foregroundColor(.secondary)
                }

                HStack {
                    Text("Cadence Floor")
                    Spacer()
                    Text("\(profile.heightAdjustedCadenceFloor) SPM")
                        .foregroundColor(.secondary)
                }

                HStack {
                    Text("Weekly Volume")
                    Spacer()
                    let displayVolume = useMetricSystem
                        ? String(format: "%.1f km/wk", profile.weeklyAverageKm)
                        : String(format: "%.1f mi/wk", profile.weeklyAverageKm * 0.621371)
                    Text(displayVolume)
                        .foregroundColor(.secondary)
                }

                HStack {
                    Text("Goal Target Volume")
                    Spacer()
                    Text("\(Int(profile.goalBenchmark.targetWeeklyKmMin))–\(Int(profile.goalBenchmark.targetWeeklyKmMax)) km/wk (\(profile.goalBenchmark.weeklyVolumeStatus.displayText))")
                        .foregroundColor(.secondary)
                }

                HStack {
                    Text("Run Frequency")
                    Spacer()
                    Text(String(format: "%.1f runs/wk", profile.runsPerWeek))
                        .foregroundColor(.secondary)
                }
            }
        }
        .navigationTitle("User Profile")
        .task {
            if let healthHeight = try? await HealthKitManager.shared.fetchUserHeight(), healthHeight > 0 {
                if UserDefaults.standard.object(forKey: "userHeightCm") == nil || userHeightCm == 175.0 {
                    userHeightCm = healthHeight
                }
            }
            if let vo2s = try? await HealthKitManager.shared.fetchRecentGlobalVO2Maxes(limit: 1), let latestVO2 = vo2s.first, latestVO2 > 0 {
                cachedVO2Max = latestVO2
            }
        }
    }

    private var hasTargetRaceDate: Binding<Bool> {
        Binding(
            get: { targetRaceDateTimestamp > 0 },
            set: { enabled in
                if enabled {
                    let defaultDate = Calendar.current.date(byAdding: .weekOfYear, value: 8, to: Date()) ?? Date()
                    targetRaceDateTimestamp = defaultDate.timeIntervalSince1970
                } else {
                    targetRaceDateTimestamp = 0
                }
            }
        )
    }

    private var targetRaceDateBinding: Binding<Date> {
        Binding(
            get: {
                if targetRaceDateTimestamp > 0 {
                    return Date(timeIntervalSince1970: targetRaceDateTimestamp)
                }
                return Calendar.current.date(byAdding: .weekOfYear, value: 8, to: Date()) ?? Date()
            },
            set: { newDate in
                targetRaceDateTimestamp = newDate.timeIntervalSince1970
            }
        )
    }

    private var targetRaceDateRange: PartialRangeFrom<Date> {
        let startOfToday = Calendar.current.startOfDay(for: Date())
        if targetRaceDateTimestamp > 0 {
            let savedDate = Date(timeIntervalSince1970: targetRaceDateTimestamp)
            return min(savedDate, startOfToday)...
        }
        return startOfToday...
    }

    private var finishTimeOptions: [(label: String, seconds: Double)] {
        var baseOptions: [(label: String, seconds: Double)] = [(label: "None (Open)", seconds: 0.0)]
        switch trainingGoal {
        case "5K Race":
            baseOptions.append(contentsOf: [
                (label: "18:00 (Sub-18)", seconds: 1080.0),
                (label: "20:00 (Sub-20)", seconds: 1200.0),
                (label: "22:30", seconds: 1350.0),
                (label: "25:00 (Sub-25)", seconds: 1500.0),
                (label: "27:30", seconds: 1650.0),
                (label: "30:00 (Sub-30)", seconds: 1800.0),
                (label: "35:00", seconds: 2100.0)
            ])
        case "10K Race":
            baseOptions.append(contentsOf: [
                (label: "40:00 (Sub-40)", seconds: 2400.0),
                (label: "45:00 (Sub-45)", seconds: 2700.0),
                (label: "50:00 (Sub-50)", seconds: 3000.0),
                (label: "55:00", seconds: 3300.0),
                (label: "1:00:00 (Sub-60)", seconds: 3600.0),
                (label: "1:10:00", seconds: 4200.0)
            ])
        case "Half Marathon":
            baseOptions.append(contentsOf: [
                (label: "1:30:00 (Sub-1:30)", seconds: 5400.0),
                (label: "1:40:00", seconds: 6000.0),
                (label: "1:45:00 (Sub-1:45)", seconds: 6300.0),
                (label: "1:50:00", seconds: 6600.0),
                (label: "2:00:00 (Sub-2:00)", seconds: 7200.0),
                (label: "2:15:00", seconds: 8100.0),
                (label: "2:30:00", seconds: 9000.0)
            ])
        case "Marathon":
            baseOptions.append(contentsOf: [
                (label: "3:15:00 (Sub-3:15)", seconds: 11700.0),
                (label: "3:30:00 (Sub-3:30)", seconds: 12600.0),
                (label: "3:45:00", seconds: 13500.0),
                (label: "4:00:00 (Sub-4:00)", seconds: 14400.0),
                (label: "4:30:00", seconds: 16200.0),
                (label: "5:00:00", seconds: 18000.0)
            ])
        default:
            baseOptions.append(contentsOf: [
                (label: "20:00 (5K)", seconds: 1200.0),
                (label: "25:00 (5K)", seconds: 1500.0),
                (label: "45:00 (10K)", seconds: 2700.0),
                (label: "50:00 (10K)", seconds: 3000.0),
                (label: "1:45:00 (Half)", seconds: 6300.0),
                (label: "4:00:00 (Full)", seconds: 14400.0)
            ])
        }
        if targetFinishTimeSeconds > 0 && !baseOptions.contains(where: { $0.seconds == targetFinishTimeSeconds }) {
            baseOptions.append((label: formattedFinishTime(targetFinishTimeSeconds), seconds: targetFinishTimeSeconds))
        }
        return baseOptions.sorted(by: { $0.seconds < $1.seconds })
    }

    private func formattedFinishTime(_ totalSeconds: Double) -> String {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = totalSeconds >= 3600 ? [.hour, .minute, .second] : [.minute, .second]
        formatter.zeroFormattingBehavior = .pad
        return formatter.string(from: totalSeconds) ?? "\(Int(totalSeconds))s"
    }
}
