import Foundation

// MARK: - Virtual Runner Environment & Scenario Models

/// Running environment modeled by the Wind Tunnel physics engine.
public enum WindTunnelEnvironment: String, Codable, Sendable, CaseIterable {
    case indoorTreadmill
    case outdoorTrack
    case outdoorRoad
    case outdoorTrail

    public var isIndoor: Bool {
        self == .indoorTreadmill
    }

    public var pacingLocation: PacingLocation {
        isIndoor ? .indoor : .outdoor
    }
}

/// Deterministic physiological profile of a virtual runner.
public struct VirtualRunnerProfile: Codable, Sendable, Equatable {
    public let age: Int
    public let heightCm: Double
    public let restingHR: Double
    public let maxHR: Double
    public let thresholdPaceSecPerKm: Double
    public let easyPaceSecPerKm: Double
    public let baseCadenceSPM: Double
    public let trainingGoal: String
    public let hasFootpod: Bool

    public init(
        age: Int,
        heightCm: Double,
        restingHR: Double,
        maxHR: Double,
        thresholdPaceSecPerKm: Double,
        easyPaceSecPerKm: Double,
        baseCadenceSPM: Double,
        trainingGoal: String,
        hasFootpod: Bool
    ) {
        self.age = age
        self.heightCm = heightCm
        self.restingHR = restingHR
        self.maxHR = maxHR
        self.thresholdPaceSecPerKm = thresholdPaceSecPerKm
        self.easyPaceSecPerKm = easyPaceSecPerKm
        self.baseCadenceSPM = baseCadenceSPM
        self.trainingGoal = trainingGoal
        self.hasFootpod = hasFootpod
    }
}

/// Segment specification within a virtual workout session.
public struct WindTunnelSegmentSpec: Codable, Sendable, Equatable {
    public let role: SegmentRole
    public let title: String
    public let drillId: String?
    public let targetCadence: String?
    public let durationSeconds: TimeInterval
    public let targetPaceSecPerKm: Double
    public let targetCadenceSPM: Double
    public let hrFractionOfReserve: Double
    public let isWalkRecovery: Bool
    public let gradeFraction: Double

    public init(
        role: SegmentRole,
        title: String,
        drillId: String? = nil,
        targetCadence: String? = nil,
        durationSeconds: TimeInterval,
        targetPaceSecPerKm: Double,
        targetCadenceSPM: Double,
        hrFractionOfReserve: Double,
        isWalkRecovery: Bool = false,
        gradeFraction: Double = 0.0
    ) {
        self.role = role
        self.title = title
        self.drillId = drillId
        self.targetCadence = targetCadence
        self.durationSeconds = durationSeconds
        self.targetPaceSecPerKm = targetPaceSecPerKm
        self.targetCadenceSPM = targetCadenceSPM
        self.hrFractionOfReserve = hrFractionOfReserve
        self.isWalkRecovery = isWalkRecovery
        self.gradeFraction = gradeFraction
    }
}

/// Adversarial biomechanical or sensor disturbance planted inside a scenario.
public enum WindTunnelAdversarialEvent: Codable, Sendable, Equatable {
    case wristGlanceCadenceDip(startOffset: TimeInterval, duration: TimeInterval, dippedCadenceSPM: Double)
    case inclineRamp(startOffset: TimeInterval, duration: TimeInterval, gradeFraction: Double)
    case redLightDeadStop(startOffset: TimeInterval, duration: TimeInterval)
    case gpsMultipathSpike(atOffset: TimeInterval, duration: TimeInterval, spikeSpeedMPS: Double)
    case lateCadenceFade(startOffset: TimeInterval, dropSPM: Double)
    case cardiacDriftSurge(startOffset: TimeInterval, hrRiseBPM: Double)
}

/// Seed record specification used to populate deterministic 30-day runner history.
public struct WindTunnelHistorySeedSpec: Codable, Sendable, Equatable {
    public let daysAgo: Int
    public let durationSeconds: Double
    public let distanceMeters: Double
    public let workingAvgPaceSecPerKm: Double
    public let workingAvgCadenceSPM: Double
    public let workingAvgHeartRateBPM: Double
    public let percentZone4: Double
    public let detectedType: String
    public let isIndoor: Bool
    public let isPrimer: Bool
    public let hadCardiacDrift: Bool
    public let driftBPM: Int
    public let hadCadenceFade: Bool
    public let verticalOscillationCm: Double?

    public init(
        daysAgo: Int,
        durationSeconds: Double,
        distanceMeters: Double,
        workingAvgPaceSecPerKm: Double,
        workingAvgCadenceSPM: Double,
        workingAvgHeartRateBPM: Double,
        percentZone4: Double,
        detectedType: String,
        isIndoor: Bool,
        isPrimer: Bool = false,
        hadCardiacDrift: Bool = false,
        driftBPM: Int = 0,
        hadCadenceFade: Bool = false,
        verticalOscillationCm: Double? = nil
    ) {
        self.daysAgo = daysAgo
        self.durationSeconds = durationSeconds
        self.distanceMeters = distanceMeters
        self.workingAvgPaceSecPerKm = workingAvgPaceSecPerKm
        self.workingAvgCadenceSPM = workingAvgCadenceSPM
        self.workingAvgHeartRateBPM = workingAvgHeartRateBPM
        self.percentZone4 = percentZone4
        self.detectedType = detectedType
        self.isIndoor = isIndoor
        self.isPrimer = isPrimer
        self.hadCardiacDrift = hadCardiacDrift
        self.driftBPM = driftBPM
        self.hadCadenceFade = hadCadenceFade
        self.verticalOscillationCm = verticalOscillationCm
    }
}

/// Complete Wind Tunnel scenario definition including physics inputs and oracle expectations.
public struct WindTunnelScenario: Codable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let environment: WindTunnelEnvironment
    public let runnerProfile: VirtualRunnerProfile
    public let historySeedSpecs: [WindTunnelHistorySeedSpec]
    public let plannedSessionTitle: String
    public let watchIntent: WatchRunIntent
    public let segments: [WindTunnelSegmentSpec]
    public let events: [WindTunnelAdversarialEvent]
    public let oracle: WindTunnelOracle

    public init(
        id: String,
        name: String,
        environment: WindTunnelEnvironment,
        runnerProfile: VirtualRunnerProfile,
        historySeedSpecs: [WindTunnelHistorySeedSpec],
        plannedSessionTitle: String,
        watchIntent: WatchRunIntent,
        segments: [WindTunnelSegmentSpec],
        events: [WindTunnelAdversarialEvent],
        oracle: WindTunnelOracle
    ) {
        self.id = id
        self.name = name
        self.environment = environment
        self.runnerProfile = runnerProfile
        self.historySeedSpecs = historySeedSpecs
        self.plannedSessionTitle = plannedSessionTitle
        self.watchIntent = watchIntent
        self.segments = segments
        self.events = events
        self.oracle = oracle
    }
}

/// Deterministic output produced by `WindTunnelPhysicsEngine`.
public struct WindTunnelGeneratedRun: Sendable, Equatable {
    public let scenarioId: String
    public let seed: UInt64
    public let isIndoor: Bool
    public let hasFootpod: Bool
    public let totalDurationSeconds: TimeInterval
    public let totalDistanceMeters: Double
    public let ticks: [TelemetryTick]
    public let buckets: [TelemetryBucket]
    public let primerSegmentEndOffsetSeconds: TimeInterval?
    public let primerDrillId: String?
    public let primerTargetCadence: String?
    public let seedHistory: [SynthesisRunSample]

    public init(
        scenarioId: String,
        seed: UInt64,
        isIndoor: Bool,
        hasFootpod: Bool,
        totalDurationSeconds: TimeInterval,
        totalDistanceMeters: Double,
        ticks: [TelemetryTick],
        buckets: [TelemetryBucket],
        primerSegmentEndOffsetSeconds: TimeInterval?,
        primerDrillId: String?,
        primerTargetCadence: String?,
        seedHistory: [SynthesisRunSample]
    ) {
        self.scenarioId = scenarioId
        self.seed = seed
        self.isIndoor = isIndoor
        self.hasFootpod = hasFootpod
        self.totalDurationSeconds = totalDurationSeconds
        self.totalDistanceMeters = totalDistanceMeters
        self.ticks = ticks
        self.buckets = buckets
        self.primerSegmentEndOffsetSeconds = primerSegmentEndOffsetSeconds
        self.primerDrillId = primerDrillId
        self.primerTargetCadence = primerTargetCadence
        self.seedHistory = seedHistory
    }
}

// MARK: - Deterministic Seeded PRNG

/// SplitMix64 deterministic pseudo-random generator for reproducible sensor simulation.
public struct SplitMix64: Sendable {
    private var state: UInt64

    public init(seed: UInt64) {
        self.state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed
    }

    public mutating func nextUInt64() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    public mutating func nextUnitDouble() -> Double {
        let bits = nextUInt64() >> 11
        return Double(bits) / Double(1 << 53)
    }

    public mutating func nextGaussian(mean: Double = 0.0, stdDev: Double = 1.0) -> Double {
        let u1 = max(1e-12, nextUnitDouble())
        let u2 = nextUnitDouble()
        let mag = sqrt(-2.0 * log(u1))
        let z0 = mag * cos(2.0 * Double.pi * u2)
        return mean + z0 * stdDev
    }
}

// MARK: - Physics Engine

/// Pure Sans-I/O biomechanical simulation engine generating 1 Hz ticks and 15-second buckets.
public enum WindTunnelPhysicsEngine {

    private struct TickMotionState {
        var speedMPS: Double
        var cadenceSPM: Double
        var grade: Double
        var hrSurgeBPM: Double
        var isDeadStop: Bool
    }

    public static func generate(
        scenario: WindTunnelScenario,
        startDate: Date,
        seed: UInt64 = 42
    ) -> WindTunnelGeneratedRun {
        var rng = SplitMix64(seed: seed)
        let profile = scenario.runnerProfile
        let env = scenario.environment

        let totalDuration = scenario.segments.reduce(0.0) { $0 + max(0.0, $1.durationSeconds) }
        let totalSeconds = max(1, Int(totalDuration.rounded()))

        var currentHR = profile.restingHR + 24.0
        var cumulativeDistance = 0.0
        var ticks: [TelemetryTick] = []
        ticks.reserveCapacity(totalSeconds)

        let primerMetadata = resolvePrimerMetadata(from: scenario.segments)
        var currentSegmentIndex = 0
        var currentSegmentStart = 0.0

        for sec in 0..<totalSeconds {
            let elapsed = Double(sec)
            while currentSegmentIndex + 1 < scenario.segments.count,
                  elapsed >= currentSegmentStart + scenario.segments[currentSegmentIndex].durationSeconds {
                currentSegmentStart += scenario.segments[currentSegmentIndex].durationSeconds
                currentSegmentIndex += 1
            }

            let segment = scenario.segments[currentSegmentIndex]
            let motion = computeMotionState(
                elapsed: elapsed,
                segment: segment,
                environment: env,
                events: scenario.events,
                rng: &rng
            )

            let hrReserve = max(20.0, profile.maxHR - profile.restingHR)
            let thermalDriftBPM = env.isIndoor ? max(0.0, (elapsed - 600.0) / 60.0) * 0.25 : 0.0
            let gradeCostBPM = motion.isDeadStop ? 0.0 : (max(0.0, motion.grade) * 220.0)
            let targetHR = min(
                profile.maxHR - 2.0,
                profile.restingHR + hrReserve * segment.hrFractionOfReserve + gradeCostBPM + thermalDriftBPM + motion.hrSurgeBPM
            )
            // First-order exponential cardiac lag (time constant tau = 35s)
            let alpha = 1.0 - exp(-1.0 / 35.0)
            currentHR += alpha * (targetHR - currentHR)
            let noisyHR = min(profile.maxHR, max(profile.restingHR, currentHR + rng.nextGaussian(stdDev: 0.7)))

            cumulativeDistance += max(0.0, motion.speedMPS)

            let strideLen: Double? = (!env.isIndoor || profile.hasFootpod) && motion.cadenceSPM > 60.0
                ? (motion.speedMPS * 60.0) / motion.cadenceSPM
                : nil
            let vertOsc: Double? = profile.hasFootpod && motion.cadenceSPM > 110.0
                ? max(6.0, min(12.5, 9.2 - (motion.cadenceSPM - 155.0) * 0.05 + rng.nextGaussian(stdDev: 0.2)))
                : nil
            let gctMs: Double? = profile.hasFootpod && motion.cadenceSPM > 110.0
                ? max(180.0, min(310.0, 265.0 - (motion.speedMPS - 2.5) * 18.0 + rng.nextGaussian(stdDev: 3.0)))
                : nil
            let powerWatts: Double? = profile.hasFootpod && !motion.isDeadStop
                ? max(120.0, motion.speedMPS * 82.0 * (1.0 + max(0.0, motion.grade) * 2.5))
                : nil

            let tick = TelemetryTick(
                elapsedSeconds: elapsed,
                heartRateBPM: noisyHR,
                speedMetersPerSecond: motion.speedMPS,
                powerWatts: powerWatts,
                cadenceSPM: motion.cadenceSPM,
                imuCadenceSPM: motion.cadenceSPM,
                groundContactTimeMs: gctMs,
                verticalOscillationCm: vertOsc,
                strideLengthMeters: strideLen,
                gradeFraction: motion.grade,
                totalDistanceMeters: cumulativeDistance
            )
            ticks.append(tick)
        }

        let buckets = aggregateBuckets(ticks: ticks, startDate: startDate, bucketDuration: 15.0)
        let seedHistory = buildSeedHistory(specs: scenario.historySeedSpecs, anchorDate: startDate)

        return WindTunnelGeneratedRun(
            scenarioId: scenario.id,
            seed: seed,
            isIndoor: env.isIndoor,
            hasFootpod: profile.hasFootpod,
            totalDurationSeconds: Double(totalSeconds),
            totalDistanceMeters: cumulativeDistance,
            ticks: ticks,
            buckets: buckets,
            primerSegmentEndOffsetSeconds: primerMetadata.endOffset,
            primerDrillId: primerMetadata.drillId,
            primerTargetCadence: primerMetadata.targetCadence,
            seedHistory: seedHistory
        )
    }

    private static func resolvePrimerMetadata(
        from segments: [WindTunnelSegmentSpec]
    ) -> (endOffset: TimeInterval?, drillId: String?, targetCadence: String?) {
        var offset = 0.0
        var lastPrimerEndOffset: TimeInterval?
        var primerDrillId: String?
        var primerTargetCadence: String?

        for segment in segments {
            offset += max(0.0, segment.durationSeconds)
            if segment.role == .primer {
                lastPrimerEndOffset = offset
                if primerDrillId == nil {
                    primerDrillId = segment.drillId
                }
                if primerTargetCadence == nil {
                    primerTargetCadence = segment.targetCadence
                }
            }
        }
        return (lastPrimerEndOffset, primerDrillId, primerTargetCadence)
    }

    private static func computeMotionState(
        elapsed: TimeInterval,
        segment: WindTunnelSegmentSpec,
        environment: WindTunnelEnvironment,
        events: [WindTunnelAdversarialEvent],
        rng: inout SplitMix64
    ) -> TickMotionState {
        var baseSpeed = segment.targetPaceSecPerKm > 0 ? (1000.0 / segment.targetPaceSecPerKm) : 0.0
        var cadence = segment.targetCadenceSPM
        var grade = segment.gradeFraction
        var hrSurge = 0.0
        var isDeadStop = false

        let speedJitterFraction: Double = {
            switch environment {
            case .indoorTreadmill: return 0.055
            case .outdoorTrack: return 0.015
            case .outdoorRoad: return 0.03
            case .outdoorTrail: return 0.04
            }
        }()

        baseSpeed *= max(0.5, 1.0 + rng.nextGaussian(stdDev: speedJitterFraction))
        cadence += rng.nextGaussian(stdDev: 1.2)

        if environment == .outdoorTrail && !segment.isWalkRecovery {
            if grade > 0 {
                baseSpeed *= max(0.55, 1.0 - grade * 3.0)
                cadence -= grade * 40.0
            } else if grade < 0 {
                baseSpeed *= min(1.18, 1.0 - grade * 1.4)
            }
        }

        for event in events {
            switch event {
            case let .wristGlanceCadenceDip(start, duration, dippedCadence):
                if elapsed >= start && elapsed < start + duration {
                    cadence = dippedCadence + rng.nextGaussian(stdDev: 1.0)
                }
            case let .inclineRamp(start, duration, rampGrade):
                if elapsed >= start && elapsed < start + duration {
                    grade = rampGrade
                    if environment.isIndoor {
                        cadence -= max(0.0, rampGrade * 55.0)
                    } else {
                        baseSpeed *= max(0.55, 1.0 - rampGrade * 3.0)
                    }
                }
            case let .redLightDeadStop(start, duration):
                if elapsed >= start && elapsed < start + duration {
                    isDeadStop = true
                    baseSpeed = 0.1
                    cadence = 0.0
                }
            case let .gpsMultipathSpike(atOffset, duration, spikeSpeedMPS):
                if elapsed >= atOffset && elapsed < atOffset + duration {
                    baseSpeed = spikeSpeedMPS
                }
            case let .lateCadenceFade(start, dropSPM):
                if elapsed >= start && !segment.isWalkRecovery {
                    cadence -= dropSPM
                }
            case let .cardiacDriftSurge(start, hrRiseBPM):
                if elapsed >= start {
                    hrSurge += hrRiseBPM
                }
            }
        }

        return TickMotionState(
            speedMPS: max(0.0, baseSpeed),
            cadenceSPM: max(0.0, cadence),
            grade: grade,
            hrSurgeBPM: hrSurge,
            isDeadStop: isDeadStop
        )
    }

    private static func aggregateBuckets(
        ticks: [TelemetryTick],
        startDate: Date,
        bucketDuration: TimeInterval
    ) -> [TelemetryBucket] {
        guard !ticks.isEmpty else { return [] }
        let bucketSize = max(1, Int(bucketDuration.rounded()))
        var buckets: [TelemetryBucket] = []
        buckets.reserveCapacity((ticks.count / bucketSize) + 1)

        var idx = 0
        while idx < ticks.count {
            let end = min(ticks.count, idx + bucketSize)
            let slice = ticks[idx..<end]
            let count = Double(slice.count)
            let sliceDuration = count

            let speeds = slice.compactMap(\.speedMetersPerSecond)
            let avgSpeed = speeds.isEmpty ? 0.0 : (speeds.reduce(0.0, +) / Double(speeds.count))
            let dist = avgSpeed * sliceDuration
            let pace = avgSpeed > 0.15 ? min(1500.0, 1000.0 / avgSpeed) : 0.0

            let cads = slice.compactMap(\.cadenceSPM)
            let avgCad = cads.isEmpty ? 0.0 : (cads.reduce(0.0, +) / Double(cads.count))

            let hrs = slice.compactMap(\.heartRateBPM)
            let avgHR = hrs.isEmpty ? 0.0 : (hrs.reduce(0.0, +) / Double(hrs.count))

            let gcts = slice.compactMap(\.groundContactTimeMs)
            let avgGCT = gcts.isEmpty ? nil : (gcts.reduce(0.0, +) / Double(gcts.count))

            let vos = slice.compactMap(\.verticalOscillationCm)
            let avgVO = vos.isEmpty ? nil : (vos.reduce(0.0, +) / Double(vos.count))

            let strides = slice.compactMap(\.strideLengthMeters)
            let avgStride = strides.isEmpty ? nil : (strides.reduce(0.0, +) / Double(strides.count))

            let watts = slice.compactMap(\.powerWatts)
            let avgPower = watts.isEmpty ? nil : (watts.reduce(0.0, +) / Double(watts.count))

            let elevGain = slice.reduce(0.0) { acc, tick in
                let grade = tick.gradeFraction ?? 0.0
                let speed = tick.speedMetersPerSecond ?? 0.0
                return acc + (grade > 0 ? grade * speed : 0.0)
            }

            let timestamp = startDate.addingTimeInterval(Double(idx))
            buckets.append(
                TelemetryBucket(
                    timestamp: timestamp,
                    durationSeconds: sliceDuration,
                    distanceMeters: dist,
                    paceSecondsPerKm: pace,
                    cadenceSPM: avgCad,
                    heartRateBPM: avgHR,
                    groundContactTimeMs: avgGCT,
                    verticalOscillationCm: avgVO,
                    strideLengthMeters: avgStride,
                    elevationGainMeters: elevGain > 0 ? elevGain : nil,
                    powerWatts: avgPower
                )
            )
            idx = end
        }
        return buckets
    }

    private static func buildSeedHistory(
        specs: [WindTunnelHistorySeedSpec],
        anchorDate: Date
    ) -> [SynthesisRunSample] {
        specs.enumerated().map { index, spec in
            let date = anchorDate.addingTimeInterval(-Double(spec.daysAgo) * 86400.0)
            let ef: Double? = spec.workingAvgPaceSecPerKm > 0 && spec.workingAvgHeartRateBPM > 0
                ? ((1000.0 / spec.workingAvgPaceSecPerKm) * 60.0) / spec.workingAvgHeartRateBPM
                : nil
            return SynthesisRunSample(
                id: deterministicUUID(index: index, daysAgo: spec.daysAgo),
                date: date,
                durationSeconds: spec.durationSeconds,
                distanceMeters: spec.distanceMeters,
                workingAvgPaceSecPerKm: spec.workingAvgPaceSecPerKm,
                workingAvgCadenceSPM: spec.workingAvgCadenceSPM,
                workingAvgHeartRateBPM: spec.workingAvgHeartRateBPM,
                percentZone4: spec.percentZone4,
                detectedType: spec.detectedType,
                isPrimer: spec.isPrimer,
                hadCardiacDrift: spec.hadCardiacDrift,
                driftBPM: spec.driftBPM,
                hadCadenceFade: spec.hadCadenceFade,
                efficiencyFactor: ef,
                verticalOscillationCm: spec.verticalOscillationCm
            )
        }
    }

    private static func deterministicUUID(index: Int, daysAgo: Int) -> UUID {
        let a = UInt8(truncatingIfNeeded: max(0, index + 1))
        let b = UInt8(truncatingIfNeeded: max(0, daysAgo))
        return UUID(uuid: (0x57, 0x54, a, b, 0x00, 0x01, 0x40, 0x00, 0x80, 0x00, 0x00, 0x00, 0x00, 0x00, a, b))
    }
}
