import Foundation

// MARK: - Main Run Structured Step Builder

extension SessionPlanCore {

    /// Builds ordered warmup, alternating work/recovery repeats, and cooldown `PrescribedStep`
    /// sequences for structured quality Main Runs so Watch pacing cues align with the Workouts phase bar.
    public static func buildMainRunSteps(for mainRun: MainRunPlanInput) -> [PrescribedStep] {
        guard mainRun.durationMinutes > 0, mainRun.intensityZone != .rest else {
            return []
        }

        let totalSeconds = mainRun.durationMinutes * 60
        let normalizedId = DrillScheduleCore.normalizeDrillIdentifier(mainRun.drillId ?? "")
        let lowerTitle = mainRun.title.lowercased()

        let isThresholdSurges = normalizedId == "tempo_surges"
            || lowerTitle.contains("threshold surge")
            || lowerTitle.contains("tempo surge")
        let isRhythmIntervals = normalizedId == "rhythm_intervals"
            || lowerTitle.contains("rhythm interval")

        if isThresholdSurges {
            return buildStructuredIntervalSteps(
                totalSeconds: totalSeconds,
                workPrefix: "Threshold Surge",
                recoveryLabel: "Recovery Jog",
                targetCadenceSPM: mainRun.targetCadenceSPM,
                canonicalTotalSeconds: 2100,
                canonicalWarmupSeconds: 240,
                canonicalReps: 4,
                canonicalWorkSeconds: 180,
                canonicalRecoverySeconds: 180,
                canonicalCooldownSeconds: 420
            )
        }

        if isRhythmIntervals {
            return buildStructuredIntervalSteps(
                totalSeconds: totalSeconds,
                workPrefix: "Rhythm Interval",
                recoveryLabel: "Recovery Float",
                targetCadenceSPM: mainRun.targetCadenceSPM,
                canonicalTotalSeconds: 1800,
                canonicalWarmupSeconds: 240,
                canonicalReps: 6,
                canonicalWorkSeconds: 90,
                canonicalRecoverySeconds: 120,
                canonicalCooldownSeconds: 300
            )
        }

        return []
    }

    // swiftlint:disable:next function_parameter_count
    private static func buildStructuredIntervalSteps(
        totalSeconds: Int,
        workPrefix: String,
        recoveryLabel: String,
        targetCadenceSPM: Int?,
        canonicalTotalSeconds: Int,
        canonicalWarmupSeconds: Int,
        canonicalReps: Int,
        canonicalWorkSeconds: Int,
        canonicalRecoverySeconds: Int,
        canonicalCooldownSeconds: Int
    ) -> [PrescribedStep] {
        let warmupSec: Int
        let reps: Int
        let workSec: Int
        let recSec: Int
        var cooldownSec: Int

        if totalSeconds == canonicalTotalSeconds {
            warmupSec = canonicalWarmupSeconds
            reps = canonicalReps
            workSec = canonicalWorkSeconds
            recSec = canonicalRecoverySeconds
            cooldownSec = canonicalCooldownSeconds
        } else {
            let scale = Double(totalSeconds) / Double(max(1, canonicalTotalSeconds))
            reps = totalSeconds >= 1800 ? canonicalReps : max(3, canonicalReps - 1)
            warmupSec = max(120, Int((Double(canonicalWarmupSeconds) * scale).rounded()))
            workSec = max(60, Int((Double(canonicalWorkSeconds) * scale).rounded()))
            recSec = max(60, Int((Double(canonicalRecoverySeconds) * scale).rounded()))
            let middleTotal = reps * (workSec + recSec)
            let remaining = totalSeconds - warmupSec - middleTotal
            if remaining >= 120 {
                cooldownSec = remaining
            } else {
                // Rebalance uniformly when scaled reps + warmup overrun totalSeconds
                let minCool = max(120, Int((Double(canonicalCooldownSeconds) * scale).rounded()))
                let availableMiddle = max(reps * 120, totalSeconds - warmupSec - minCool)
                let perPair = availableMiddle / reps
                let adjustedWork = max(60, perPair / 2)
                let adjustedRec = max(60, perPair - adjustedWork)
                var steps: [PrescribedStep] = [
                    PrescribedStep(id: "main_warmup", label: "Warm-up", durationSeconds: warmupSec, targetCadenceSPM: nil)
                ]
                for index in 1...reps {
                    steps.append(
                        PrescribedStep(
                            id: "main_work_\(index)",
                            label: "\(workPrefix) \(index)/\(reps)",
                            durationSeconds: adjustedWork,
                            targetCadenceSPM: targetCadenceSPM
                        )
                    )
                    steps.append(
                        PrescribedStep(
                            id: "main_recovery_\(index)",
                            label: "\(recoveryLabel) \(index)/\(reps)",
                            durationSeconds: adjustedRec,
                            targetCadenceSPM: nil
                        )
                    )
                }
                let finalCooldown = max(60, totalSeconds - warmupSec - reps * (adjustedWork + adjustedRec))
                steps.append(PrescribedStep(id: "main_cooldown", label: "Cool-down", durationSeconds: finalCooldown, targetCadenceSPM: nil))
                return steps
            }
        }

        var steps: [PrescribedStep] = [
            PrescribedStep(id: "main_warmup", label: "Warm-up", durationSeconds: warmupSec, targetCadenceSPM: nil)
        ]
        for index in 1...reps {
            steps.append(
                PrescribedStep(
                    id: "main_work_\(index)",
                    label: "\(workPrefix) \(index)/\(reps)",
                    durationSeconds: workSec,
                    targetCadenceSPM: targetCadenceSPM
                )
            )
            steps.append(
                PrescribedStep(
                    id: "main_recovery_\(index)",
                    label: "\(recoveryLabel) \(index)/\(reps)",
                    durationSeconds: recSec,
                    targetCadenceSPM: nil
                )
            )
        }
        steps.append(PrescribedStep(id: "main_cooldown", label: "Cool-down", durationSeconds: cooldownSec, targetCadenceSPM: nil))
        return steps
    }
}
