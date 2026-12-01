import Foundation

/// Tri-state daily training intent resolving semantic ambiguity between full recovery, active recovery flush, and structured progression.
public enum DailySessionIntent: String, Sendable, Codable, Equatable, CaseIterable {
    /// Zero running prescribed. Complete structural rest, passive recovery, mobility, or walking only.
    case fullRest = "fullRest"
    /// Short 15–20 minute Zone 1 active recovery flush to clear metabolic fatigue.
    case recoveryFlush = "recoveryFlush"
    /// Normal structured microcycle progression according to the runner's training phase.
    case train = "train"
}

/// Pure mathematical model for 5-zone cardiovascular and mechanical pacing targets.
///
/// Designed to execute with zero I/O and zero framework dependencies.
public struct PaceRange: Sendable, Equatable {
    public let lowSecPerKm: Double
    public let highSecPerKm: Double

    public init(lowSecPerKm: Double, highSecPerKm: Double) {
        self.lowSecPerKm = lowSecPerKm
        self.highSecPerKm = highSecPerKm
    }

    /// Formats the pace range string in either min/km or min/mi.
    public func formatted(useMetric: Bool) -> String {
        let low = Int(lowSecPerKm.rounded())
        let high = Int(highSecPerKm.rounded())
        let p1M = low / 60
        let p1S = low % 60
        let p2M = high / 60
        let p2S = high % 60

        if useMetric {
            return String(format: "%d:%02d–%d:%02d/km", p1M, p1S, p2M, p2S)
        } else {
            let lowMi = Int((lowSecPerKm * 1.609344).rounded())
            let highMi = Int((highSecPerKm * 1.609344).rounded())
            let mi1M = lowMi / 60
            let mi1S = lowMi % 60
            let mi2M = highMi / 60
            let mi2S = highMi % 60
            return String(format: "%d:%02d–%d:%02d/mi", mi1M, mi1S, mi2M, mi2S)
        }
    }
}

/// The definitive 5-zone pacing matrix computed deterministically from an anchor pace.
public struct TrainingZoneMatrix: Sendable, Equatable {
    public let zone1Recovery: PaceRange
    public let zone2AerobicBase: PaceRange
    public let zone3Steady: PaceRange
    public let zone4Threshold: PaceRange
    public let zone5Interval: PaceRange

    public init(
        zone1Recovery: PaceRange,
        zone2AerobicBase: PaceRange,
        zone3Steady: PaceRange,
        zone4Threshold: PaceRange,
        zone5Interval: PaceRange
    ) {
        self.zone1Recovery = zone1Recovery
        self.zone2AerobicBase = zone2AerobicBase
        self.zone3Steady = zone3Steady
        self.zone4Threshold = zone4Threshold
        self.zone5Interval = zone5Interval
    }
}

/// Lightweight sample carrying demonstrated working metrics used to anchor fitness-proximate training zones.
public struct TrainingZoneAnchorSample: Sendable, Equatable {
    public let workingAvgPaceSecPerKm: Double
    public let workingAvgHeartRateBPM: Double
    public let percentZone4: Double
    public let detectedType: String
    public let durationSeconds: Double
    public let isPrimer: Bool

    public init(
        workingAvgPaceSecPerKm: Double,
        workingAvgHeartRateBPM: Double = 0.0,
        percentZone4: Double = 0.0,
        detectedType: String = "",
        durationSeconds: Double,
        isPrimer: Bool = false
    ) {
        self.workingAvgPaceSecPerKm = workingAvgPaceSecPerKm
        self.workingAvgHeartRateBPM = workingAvgHeartRateBPM
        self.percentZone4 = percentZone4
        self.detectedType = detectedType
        self.durationSeconds = durationSeconds
        self.isPrimer = isPrimer
    }
}

/// Stateless biomechanical calculation engine for physiological pacing zones.
public enum TrainingZoneCore {

    /// Resolves a fitness-proximate threshold anchor pace (sec/km) from demonstrated working efforts
    /// so Zone 4/5 targets reflect true tempo capacity rather than slow-skewed recovery jogs.
    public static func resolveFitnessAnchorPace(
        samples: [TrainingZoneAnchorSample],
        fallbackBaselinePaceSecPerKm: Double
    ) -> Double {
        let safeFallback = fallbackBaselinePaceSecPerKm > 0.0 ? fallbackBaselinePaceSecPerKm : 340.0
        guard !samples.isEmpty else { return safeFallback }

        var weightedPaceSum = 0.0
        var totalWeight = 0.0

        for sample in samples {
            guard !sample.isPrimer,
                  sample.durationSeconds >= 900.0,
                  sample.workingAvgPaceSecPerKm > 150.0,
                  sample.workingAvgPaceSecPerKm < 900.0 else {
                continue
            }

            let lowerType = sample.detectedType.lowercased()
            let weightMultiplier: Double?
            if lowerType.contains("tempo")
                || lowerType.contains("progression")
                || lowerType.contains("threshold")
                || lowerType.contains("surge")
                || sample.percentZone4 >= 0.35 {
                weightMultiplier = 1.0
            } else if lowerType.contains("interval")
                || lowerType.contains("fartlek")
                || sample.percentZone4 >= 0.25 {
                weightMultiplier = 0.7
            } else if lowerType.contains("steady") {
                weightMultiplier = 0.6
            } else {
                weightMultiplier = nil
            }

            if let mult = weightMultiplier {
                let weight = sample.durationSeconds * mult
                weightedPaceSum += sample.workingAvgPaceSecPerKm * weight
                totalWeight += weight
            }
        }

        if totalWeight > 0.0 {
            let qualityAnchor = weightedPaceSum / totalWeight
            let minSafePace = safeFallback * 0.72
            let maxSafePace = safeFallback
            return min(maxSafePace, max(minSafePace, qualityAnchor))
        }

        return safeFallback * 0.90
    }

    /// Computes full 5-zone pacing matrix from an anchor pace (in seconds per kilometer).
    ///
    /// - Parameters:
    ///   - anchorPaceSecPerKm: Current fitness anchor pace in seconds per kilometer.
    ///   - activeGoal: Active training goal archetype (e.g. "5K Race", "10K Race", "Half Marathon", "Marathon", "Fun").
    ///   - targetPaceSecPerKm: Optional goal race pace in seconds per kilometer used to safely bridge quality tempo/threshold bands.
    public static func calculateZones(
        anchorPaceSecPerKm: Double,
        activeGoal: String,
        targetPaceSecPerKm: Double? = nil
    ) -> TrainingZoneMatrix {
        let z1 = PaceRange(
            lowSecPerKm: anchorPaceSecPerKm + 60.0,
            highSecPerKm: anchorPaceSecPerKm + 90.0
        )
        let z2 = PaceRange(
            lowSecPerKm: anchorPaceSecPerKm + 30.0,
            highSecPerKm: anchorPaceSecPerKm + 50.0
        )
        let z3 = PaceRange(
            lowSecPerKm: anchorPaceSecPerKm + 10.0,
            highSecPerKm: anchorPaceSecPerKm + 25.0
        )

        // Safe goal-pace bridging for quality (tempo/threshold) bands.
        // Protection Mandate: Quality bands nudge toward target pace by at most 5% faster than current fitness.
        let qualityAnchor: Double = {
            guard let target = targetPaceSecPerKm, target > 0.0, target < anchorPaceSecPerKm else {
                return anchorPaceSecPerKm
            }
            return max(anchorPaceSecPerKm * 0.95, target)
        }()

        let isHalf = activeGoal.contains("Half")
        let isMarathon = activeGoal.contains("Marathon") && !isHalf
        let is5K = activeGoal.contains("5K")
        let is10K = activeGoal.contains("10K")
        let isFun = activeGoal.contains("Fun")

        // Goal-specific Zone 4 threshold offset
        let z4Low: Double
        let z4High: Double
        if isMarathon {
            z4Low = max(180.0, qualityAnchor - 5.0)
            z4High = qualityAnchor + 8.0
        } else if isFun {
            z4Low = max(180.0, qualityAnchor - 5.0)
            z4High = qualityAnchor + 10.0
        } else {
            z4Low = max(180.0, qualityAnchor - 10.0)
            z4High = qualityAnchor + 5.0
        }
        let z4 = PaceRange(lowSecPerKm: z4Low, highSecPerKm: z4High)

        // Goal-specific Zone 5 neuromuscular offset
        let z5Low: Double
        let z5High: Double
        if is5K {
            z5Low = max(150.0, qualityAnchor - 30.0)
            z5High = max(160.0, qualityAnchor - 20.0)
        } else if is10K {
            z5Low = max(160.0, qualityAnchor - 20.0)
            z5High = max(170.0, qualityAnchor - 10.0)
        } else if isHalf {
            z5Low = max(170.0, qualityAnchor - 10.0)
            z5High = qualityAnchor
        } else if isMarathon {
            z5Low = max(175.0, qualityAnchor - 15.0)
            z5High = max(185.0, qualityAnchor - 5.0)
        } else if isFun {
            z5Low = max(180.0, qualityAnchor - 5.0)
            z5High = qualityAnchor + 10.0
        } else {
            z5Low = max(180.0, qualityAnchor - 5.0)
            z5High = qualityAnchor + 10.0
        }

        let z5 = PaceRange(lowSecPerKm: z5Low, highSecPerKm: z5High)

        return TrainingZoneMatrix(
            zone1Recovery: z1,
            zone2AerobicBase: z2,
            zone3Steady: z3,
            zone4Threshold: z4,
            zone5Interval: z5
        )
    }

    /// Provides cold-start baseline anchor paces by athletic tier.
    public static func defaultPaceForExperience(_ level: String) -> Double {
        if level.contains("Elite") {
            return 255.0 // ~4:15/km
        } else if level.contains("Advanced") || level.contains("Veteran") {
            return 290.0 // ~4:50/km
        } else if level.contains("Intermediate") || level.contains("Enthusiast") {
            return 340.0 // ~5:40/km
        } else {
            return 400.0 // ~6:40/km (Novice)
        }
    }

    /// Direct formatting utility for arbitrary pace ranges.
    public static func formatRange(lowSec: Double, highSec: Double, useMetric: Bool) -> String {
        PaceRange(lowSecPerKm: lowSec, highSecPerKm: highSec).formatted(useMetric: useMetric)
    }
}
