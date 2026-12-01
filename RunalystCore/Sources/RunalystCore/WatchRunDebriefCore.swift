import Foundation

// MARK: - Post-Run Debrief Model

/// Pure sports science post-run debrief summary for on-wrist review.
public struct WatchRunDebrief: Sendable, Equatable, Codable {
    /// Bullet 1: Pace adaptations, surges, and recovery adjustments.
    public let adaptationsBullet: String
    /// Bullet 2: Aerobic stability and time to cardiac drift.
    public let efficiencyScoreBullet: String
    /// Bullet 3: Cadence and biomechanical form consistency.
    public let formInsightBullet: String

    // Summary strip formatted values (Hollow view renderers)
    public let elapsedFormatted: String
    public let distanceFormatted: String
    public let averagePaceFormatted: String
    public let averageHeartRateFormatted: String
    public let averageCadenceFormatted: String

    /// Companion handoff badge indicating the completed session was saved.
    public var companionSyncBadgeText: String { "RUN COMPLETE" }
    /// Companion handoff subtitle informing the runner that the session is saved to Apple Health.
    public var companionSyncSubtitle: String { "Saved to Apple Health" }

    // MARK: - Compact Hero Presentation Formatters

    private func token(at index: Int, in formatted: String) -> String? {
        let tokens = formatted.split(separator: " ")
        guard index >= 0 && index < tokens.count else { return nil }
        return String(tokens[index])
    }

    /// Leading numerical token of formatted distance (e.g. `"6.20"` from `"6.20 km"`).
    public var primaryDistanceValue: String {
        token(at: 0, in: distanceFormatted) ?? distanceFormatted
    }

    /// Uppercased unit token of formatted distance (e.g. `"KM"` or `"MI"`), or empty if absent.
    public var distanceUnitLabel: String {
        token(at: 1, in: distanceFormatted)?.uppercased() ?? ""
    }

    /// Compact representation of average pace (e.g. `"5:17"` or `"--:--"`).
    public var compactPaceValue: String {
        token(at: 0, in: averagePaceFormatted) ?? averagePaceFormatted
    }

    /// Compact representation of average heart rate (e.g. `"152"` or `"--"`).
    public var compactHeartRateValue: String {
        token(at: 0, in: averageHeartRateFormatted) ?? averageHeartRateFormatted
    }

    /// Compact representation of average cadence (e.g. `"172"` or `"--"`).
    public var compactCadenceValue: String {
        token(at: 0, in: averageCadenceFormatted) ?? averageCadenceFormatted
    }

    public init(
        adaptationsBullet: String,
        efficiencyScoreBullet: String,
        formInsightBullet: String,
        elapsedFormatted: String,
        distanceFormatted: String,
        averagePaceFormatted: String,
        averageHeartRateFormatted: String,
        averageCadenceFormatted: String
    ) {
        self.adaptationsBullet = adaptationsBullet
        self.efficiencyScoreBullet = efficiencyScoreBullet
        self.formInsightBullet = formInsightBullet
        self.elapsedFormatted = elapsedFormatted
        self.distanceFormatted = distanceFormatted
        self.averagePaceFormatted = averagePaceFormatted
        self.averageHeartRateFormatted = averageHeartRateFormatted
        self.averageCadenceFormatted = averageCadenceFormatted
    }
}

// MARK: - AdaptivePacingCore Debrief Builder Extension

extension AdaptivePacingCore {

    /// Builds a deterministic, unit-aware post-run debrief from session accumulators.
    ///
    /// - Parameters:
    ///   - elapsedSeconds: Total workout duration in seconds.
    ///   - totalDistanceMeters: Cumulative distance covered, or `nil` to fall back to the engine's tracked distance.
    ///   - useMetricSystem: Whether to format in metric (km, s/km) or imperial (mi, s/mi) units.
    /// - Returns: A pre-computed, display-ready `WatchRunDebrief`.
    public func buildRunDebrief(
        elapsedSeconds: TimeInterval,
        totalDistanceMeters: Double? = nil,
        useMetricSystem: Bool = true
    ) -> WatchRunDebrief {
        let distance = totalDistanceMeters ?? latestTotalDistanceMeters ?? 0.0

        // Elapsed time formatting
        let totalSecs = max(0, Int(elapsedSeconds.rounded()))
        let mins = totalSecs / 60
        let secs = totalSecs % 60
        let hours = mins / 60
        let elapsedFormatted: String = (hours > 0)
            ? String(format: "%d:%02d:%02d", hours, mins % 60, secs)
            : String(format: "%d:%02d", mins, secs)

        // Distance formatting
        let distanceFormatted: String
        if useMetricSystem {
            let km = distance / 1000.0
            distanceFormatted = String(format: "%.2f km", km)
        } else {
            let miles = distance / 1609.344
            distanceFormatted = String(format: "%.2f mi", miles)
        }

        // Average pace formatting
        let averagePaceFormatted: String
        if distance >= 10.0 && elapsedSeconds >= 5.0 {
            let secPerKm = elapsedSeconds / (distance / 1000.0)
            if secPerKm > 1800.0 {
                averagePaceFormatted = "--:--"
            } else if useMetricSystem {
                let paceInt = max(0, Int(secPerKm.rounded()))
                averagePaceFormatted = String(format: "%d:%02d /km", paceInt / 60, paceInt % 60)
            } else {
                let paceMile = max(0, Int((secPerKm * 1.609344).rounded()))
                averagePaceFormatted = String(format: "%d:%02d /mi", paceMile / 60, paceMile % 60)
            }
        } else if paceSampleCount > 0 && elapsedSeconds >= 5.0 {
            let avgSecsPerKm = totalPaceSumSecondsPerKm / Double(paceSampleCount)
            if avgSecsPerKm > 1800.0 {
                averagePaceFormatted = "--:--"
            } else if useMetricSystem {
                let paceInt = max(0, Int(avgSecsPerKm.rounded()))
                averagePaceFormatted = String(format: "%d:%02d /km", paceInt / 60, paceInt % 60)
            } else {
                let paceMile = max(0, Int((avgSecsPerKm * 1.609344).rounded()))
                averagePaceFormatted = String(format: "%d:%02d /mi", paceMile / 60, paceMile % 60)
            }
        } else {
            averagePaceFormatted = "--:--"
        }

        // Average HR formatting
        let averageHeartRateFormatted: String = (hrSampleCount > 0)
            ? "\(Int((totalHRSum / Double(hrSampleCount)).rounded())) BPM"
            : "--"

        // Resolve working/running cadence once so summary metric and form insight stay strictly coherent
        let measuredRunningSPM: Int? = {
            let candidate: Int?
            if mainRunCadenceCount >= 30 {
                candidate = Int((mainRunCadenceSum / Double(mainRunCadenceCount)).rounded())
            } else if runningCadenceSampleCount >= 30 {
                candidate = Int((runningCadenceSum / Double(runningCadenceSampleCount)).rounded())
            } else if cadenceSampleCount > 0 {
                candidate = Int((totalCadenceSum / Double(cadenceSampleCount)).rounded())
            } else {
                candidate = nil
            }
            guard let candidate, candidate >= 80 else { return nil }
            return candidate
        }()

        // Average Cadence formatting
        let averageCadenceFormatted: String = measuredRunningSPM.map { "\($0) SPM" } ?? "--"

        // 1. Adaptations bullet
        let adaptationsBullet: String
        let hasAdaptiveActivity = surgeCount > 0
            || recoveryAdjustmentCount > 0
            || cadenceResetCount > 0
            || thresholdBlockCount > 0
            || effortEaseCount > 0
            || blockBackoffCount > 0
        if (elapsedSeconds < 60 || isCalibrating) && !hasAdaptiveActivity {
            adaptationsBullet = "Ended before baseline pacing lock."
        } else if !hasAdaptiveActivity {
            adaptationsBullet = "Held steady baseline pacing throughout."
        } else {
            var parts: [String] = []
            if surgeCount > 0 {
                let surgeNoun = (surgeCount == 1) ? "1 surge" : "\(surgeCount) surges"
                let peakDeltaStr: String
                if useMetricSystem {
                    peakDeltaStr = "+\(peakSurgeDeltaSecondsPerKm)s/km"
                } else {
                    let peakMile = Int((Double(peakSurgeDeltaSecondsPerKm) * 1.609344).rounded())
                    peakDeltaStr = "+\(peakMile)s/mi"
                }
                parts.append("\(surgeNoun) (\(peakDeltaStr) peak)")
            }
            if recoveryAdjustmentCount > 0 {
                let recNoun = (recoveryAdjustmentCount == 1)
                    ? "1 recovery adjustment"
                    : "\(recoveryAdjustmentCount) recovery adjustments"
                parts.append(recNoun)
            }
            if cadenceResetCount > 0 {
                let blockNoun = (cadenceResetCount == 1)
                    ? "1 cadence reset block"
                    : "\(cadenceResetCount) cadence reset blocks"
                parts.append(blockNoun)
            }
            if thresholdBlockCount > 0 {
                let blockNoun = (thresholdBlockCount == 1)
                    ? "1 threshold block"
                    : "\(thresholdBlockCount) threshold blocks"
                parts.append(blockNoun)
            }
            if effortEaseCount > 0 {
                let blockNoun = (effortEaseCount == 1)
                    ? "1 effort-ease block"
                    : "\(effortEaseCount) effort-ease blocks"
                parts.append(blockNoun)
            }
            if blockBackoffCount > 0 {
                let backoffNoun = (blockBackoffCount == 1)
                    ? "1 block backoff"
                    : "\(blockBackoffCount) block backoffs"
                parts.append(backoffNoun)
            }
            adaptationsBullet = parts.joined(separator: ", ") + "."
        }

        // 2. Efficiency score bullet
        let efficiencyScoreBullet: String
        let totalElapsedMinutes = max(1, Int((elapsedSeconds / 60.0).rounded()))
        if let driftSec = firstDriftElapsedSeconds {
            let driftMinutes = max(1, Int((driftSec / 60.0).rounded()))
            let driftUnit = (driftMinutes == 1) ? "minute" : "minutes"
            efficiencyScoreBullet = "Stayed in live aerobic band for \(driftMinutes) \(driftUnit) before recovery shift."
        } else if effortEaseCount > 0 {
            let easeNoun = (effortEaseCount == 1) ? "1 effort-ease block" : "\(effortEaseCount) effort-ease blocks"
            efficiencyScoreBullet = "Heart rate exceeded ceiling (\(easeNoun) triggered)."
        } else if elapsedSeconds < 60 || isCalibrating {
            efficiencyScoreBullet = "Ended before baseline calibration completed."
        } else {
            let minuteNoun = (totalElapsedMinutes == 1) ? "1 minute" : "\(totalElapsedMinutes) minutes"
            efficiencyScoreBullet = "Stayed in live aerobic band for all \(minuteNoun)."
        }

        // 3. Form insight bullet (reuses coherent working cadence resolved above)
        let formInsightBullet: String

        if let cadenceValue = measuredRunningSPM, cadenceValue >= 80 {
            let thresholdMeters = useMetricSystem ? 1000.0 : 1609.344
            let isConfirmedLateDrop: Bool = {
                guard solidCadenceUntilDistanceMeters != nil else { return false }
                if postCadenceDropCount < 15 {
                    return true
                }
                guard preCadenceDropCount > 0 else { return false }
                let postAvg = postCadenceDropSum / Double(postCadenceDropCount)
                let preAvg = preCadenceDropSum / Double(preCadenceDropCount)
                return postAvg < preAvg - 2.0
            }()

            let floorSPM = configuration.cadenceFloorSPM
            if let solidDist = solidCadenceUntilDistanceMeters,
               solidDist >= thresholdMeters,
               isConfirmedLateDrop {
                if useMetricSystem {
                    let km = max(1, Int((solidDist / 1000.0).rounded()))
                    formInsightBullet = "Held steady \(cadenceValue) SPM turnover until kilometer \(km)."
                } else {
                    let mi = max(1, Int((solidDist / 1609.344).rounded()))
                    formInsightBullet = "Held steady \(cadenceValue) SPM turnover until mile \(mi)."
                }
            } else if cadenceValue < floorSPM - 3,
                      solidCadenceUntilDistanceMeters == nil,
                      runningCadenceSampleCount >= 60 {
                formInsightBullet = "Averaged \(cadenceValue) SPM turnover (floor \(floorSPM) SPM)."
            } else {
                formInsightBullet = "Held steady \(cadenceValue) SPM turnover across the run."
            }
        } else {
            formInsightBullet = "Insufficient cadence data recorded."
        }

        return WatchRunDebrief(
            adaptationsBullet: adaptationsBullet,
            efficiencyScoreBullet: efficiencyScoreBullet,
            formInsightBullet: formInsightBullet,
            elapsedFormatted: elapsedFormatted,
            distanceFormatted: distanceFormatted,
            averagePaceFormatted: averagePaceFormatted,
            averageHeartRateFormatted: averageHeartRateFormatted,
            averageCadenceFormatted: averageCadenceFormatted
        )
    }
}
