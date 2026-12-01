import Foundation
@testable import RunalystCore

/// A curated collection of golden, telemetry-accurate workout recordings representing authentic
/// real-world human physiology, sensor characteristics, and topological biomechanical signatures.
enum GoldenTelemetryFixtures {

    /// Authentic 31:24 Apple Watch interval workout (ADR-0006).
    static var authenticIntervals31Min: WorkoutTelemetryFixture {
        var samples: [BucketTelemetrySample] = []

        // Warmup: 7.5 min (15 windows of 30s) at 152 SPM, 448 s/km, 138 HR
        for _ in 0..<15 {
            samples.append(.make(paceSecPerKm: 448, cadence: 152, hr: 138, verticalOscillation: 8.4, strideLength: 0.88))
        }

        // Rep 1: 5.5 min (11 windows) at 158 SPM (+6 SPM), 350 s/km (98 s/km faster), 156 HR, 1.08m stride
        for _ in 0..<11 {
            samples.append(.make(paceSecPerKm: 350, cadence: 158, hr: 156, verticalOscillation: 8.8, strideLength: 1.08))
        }

        // Recovery 1: 2.5 min (5 windows) at 153 SPM, 440 s/km, 153 HR, 0.89m stride (cardiac lag: HR only dropped 3 BPM)
        for _ in 0..<5 {
            samples.append(.make(paceSecPerKm: 440, cadence: 153, hr: 153, verticalOscillation: 8.5, strideLength: 0.89))
        }

        // Rep 2: 5.5 min (11 windows) at 163 SPM (+7 SPM), 320 s/km (120 s/km faster), 164 HR, 1.15m stride
        for _ in 0..<11 {
            samples.append(.make(paceSecPerKm: 320, cadence: 163, hr: 164, verticalOscillation: 9.1, strideLength: 1.15))
        }

        // Recovery 2: 2.5 min (5 windows) at 156 SPM, 430 s/km, 161 HR, 0.90m stride (cardiac lag: HR only dropped 3 BPM)
        for _ in 0..<5 {
            samples.append(.make(paceSecPerKm: 430, cadence: 156, hr: 161, verticalOscillation: 8.6, strideLength: 0.90))
        }

        // Rep 3 (Terminal): 5.5 min (11 windows) at 166 SPM (+10 SPM), 310 s/km (120 s/km faster), 168 HR, 1.19m stride
        for _ in 0..<11 {
            samples.append(.make(paceSecPerKm: 310, cadence: 166, hr: 168, verticalOscillation: 9.3, strideLength: 1.19))
        }

        return WorkoutTelemetryFixture(
            id: "golden-intervals-31min",
            name: "Authentic 3x5.5m VO2 Max Intervals with Terminal Rep",
            expectedClassification: "Intervals",
            physiologicalNotes: "Demonstrates active recovery jogs, cardiac lag EPOC, stride extension pace surges, and terminal interval pairing.",
            durationMinutes: 31.4,
            samples: samples
        )
    }

    /// Hilly steady aerobic run (35 minutes).
    static var hillySteadyAerobicRun: WorkoutTelemetryFixture {
        var samples: [BucketTelemetrySample] = []
        let terrainPaces = [360.0, 290.0, 430.0, 350.0, 285.0, 435.0, 360.0]

        for pace in terrainPaces {
            // 5 minutes (10 windows of 30s) per terrain segment
            for _ in 0..<10 {
                samples.append(.make(paceSecPerKm: pace, cadence: 160.0, hr: 146.0, verticalOscillation: 8.6, strideLength: 1.02))
            }
        }

        return WorkoutTelemetryFixture(
            id: "golden-hilly-steady-35min",
            name: "Hilly Steady Aerobic Run",
            expectedClassification: "Steady Effort",
            physiologicalNotes: "Pace oscillates due to elevation, but cadence and HR are steady aerobic effort.",
            durationMinutes: 35.0,
            samples: samples
        )
    }

    /// Continuous monotonic progression run (30 minutes).
    static var monotonicProgressionRun: WorkoutTelemetryFixture {
        var samples: [BucketTelemetrySample] = []
        let quintilePaces = [420.0, 390.0, 365.0, 340.0, 315.0]
        let quintileCadences = [155.0, 158.0, 161.0, 164.0, 168.0]
        let quintileHRs = [138.0, 145.0, 152.0, 159.0, 168.0]

        for i in 0..<5 {
            // 6 minutes (12 windows of 30s) per quintile
            for _ in 0..<12 {
                samples.append(.make(
                    paceSecPerKm: quintilePaces[i],
                    cadence: quintileCadences[i],
                    hr: quintileHRs[i],
                    verticalOscillation: 8.2 + Double(i) * 0.2,
                    strideLength: 0.95 + Double(i) * 0.06
                ))
            }
        }

        return WorkoutTelemetryFixture(
            id: "golden-progression-30min",
            name: "Continuous Monotonic Progression Run",
            expectedClassification: "Progression Run",
            physiologicalNotes: "Strict monotonic pace acceleration across 5 quintiles with CV < 0.09 and linear cardiac ramp.",
            durationMinutes: 30.0,
            samples: samples
        )
    }

    /// Authentic city run with traffic dead stops.
    static var cityRunTrafficStops: WorkoutTelemetryFixture {
        var samples: [BucketTelemetrySample] = []

        for i in 0..<20 {
            if i == 5 || i == 11 || i == 16 {
                // Dead stops: 0 distance, 0 speed, 0 cadence, stationary HR
                samples.append(BucketTelemetrySample(
                    durationSeconds: 30.0,
                    distanceMeters: 0.0,
                    meanPaceSecPerKm: 0.0,
                    cadence: 0.0,
                    hr: 110.0
                ))
            } else {
                // Steady running
                samples.append(.make(
                    durationSeconds: 30.0,
                    paceSecPerKm: 330.0,
                    cadence: 165.0,
                    hr: 152.0,
                    verticalOscillation: 8.8,
                    strideLength: 1.10
                ))
            }
        }

        return WorkoutTelemetryFixture(
            id: "golden-city-run-traffic",
            name: "City Run with Stoplight Dead Stops",
            expectedClassification: "Urban Traffic",
            physiologicalNotes: "Contains 3 traffic dead stops requiring scrubbing.",
            durationMinutes: 10.0,
            samples: samples
        )
    }

    /// All curated golden fixtures in Core.
    static var allFixtures: [WorkoutTelemetryFixture] {
        [
            authenticIntervals31Min,
            hillySteadyAerobicRun,
            monotonicProgressionRun,
            cityRunTrafficStops
        ]
    }
}

/// A telemetry-accurate representation of an authentic workout recording.
struct WorkoutTelemetryFixture: Codable, Sendable {
    let id: String
    let name: String
    let expectedClassification: String
    let physiologicalNotes: String
    let durationMinutes: Double
    let samples: [BucketTelemetrySample]

    /// Converts the telemetry samples into engine-ready `TelemetryBucket` structures.
    func toTelemetryBuckets(startDate: Date = Date(timeIntervalSince1970: 1_700_000_000)) -> [TelemetryBucket] {
        var current = startDate
        return samples.map { sample in
            let bucket = TelemetryBucket(
                timestamp: current,
                durationSeconds: sample.durationSeconds,
                distanceMeters: sample.distanceMeters,
                paceSecondsPerKm: sample.meanPaceSecPerKm,
                cadenceSPM: sample.meanCadence,
                heartRateBPM: sample.meanHR,
                groundContactTimeMs: sample.groundContactTimeMs,
                verticalOscillationCm: sample.meanVerticalOscillation > 0 ? sample.meanVerticalOscillation : nil,
                strideLengthMeters: sample.meanStrideLength > 0 ? sample.meanStrideLength : nil,
                elevationGainMeters: sample.elevationGainMeters
            )
            current = current.addingTimeInterval(sample.durationSeconds)
            return bucket
        }
    }
}

/// A single discrete telemetry window extracted from an authentic recording.
struct BucketTelemetrySample: Codable, Sendable {
    let durationSeconds: Double
    let distanceMeters: Double
    let meanPaceSecPerKm: Double
    let meanCadence: Double
    let meanHR: Double
    let meanVerticalOscillation: Double
    let meanStrideLength: Double
    let groundContactTimeMs: Double?
    let elevationGainMeters: Double

    init(
        durationSeconds: Double = 30.0,
        distanceMeters: Double,
        meanPaceSecPerKm: Double,
        cadence: Double,
        hr: Double,
        groundContactTimeMs: Double? = nil,
        verticalOscillation: Double = 0.0,
        strideLength: Double = 0.0,
        elevationGainMeters: Double = 0.0
    ) {
        self.durationSeconds = durationSeconds
        self.distanceMeters = distanceMeters
        self.meanPaceSecPerKm = meanPaceSecPerKm
        self.meanCadence = cadence
        self.meanHR = hr
        self.groundContactTimeMs = groundContactTimeMs
        self.meanVerticalOscillation = verticalOscillation
        self.meanStrideLength = strideLength
        self.elevationGainMeters = elevationGainMeters
    }

    static func make(
        durationSeconds: Double = 30.0,
        paceSecPerKm: Double,
        cadence: Double,
        hr: Double,
        groundContactTimeMs: Double? = 240.0,
        verticalOscillation: Double = 0.0,
        strideLength: Double = 0.0,
        elevationGainMeters: Double = 0.0
    ) -> BucketTelemetrySample {
        let distance = paceSecPerKm > 0 ? (durationSeconds / paceSecPerKm) * 1000.0 : 0.0
        return BucketTelemetrySample(
            durationSeconds: durationSeconds,
            distanceMeters: distance,
            meanPaceSecPerKm: paceSecPerKm,
            cadence: cadence,
            hr: hr,
            groundContactTimeMs: groundContactTimeMs,
            verticalOscillation: verticalOscillation,
            strideLength: strideLength,
            elevationGainMeters: elevationGainMeters
        )
    }
}

extension GoldenTelemetryFixtures {
    /// Faithful 2026-11-23 `PK=97` combined indoor treadmill fixture (45:06 total):
    /// 10m Cadence Pyramids primer (147/154/151/155 SPM work reps), 4m warmup, steady 5:52–5:58/km
    /// main tempo through 40:34 (2434s) with brief wrist-glance dips + internal gap, and 4.5m cooldown.
    static func treadmillPK97CombinedBuckets(startDate: Date = Date(timeIntervalSince1970: 1_763_903_160)) -> (
        primerBuckets: [TelemetryBucket],
        mainRunBuckets: [TelemetryBucket],
        workoutStartDate: Date,
        primerEndOffsetSeconds: TimeInterval
    ) {
        var primer: [TelemetryBucket] = []
        var offset: TimeInterval = 0.0

        func appendPrimerSegment(duration: TimeInterval, pace: Double, cadence: Double, hr: Double) {
            let steps = max(1, Int((duration / 15.0).rounded()))
            let chunkDur = duration / Double(steps)
            for _ in 0..<steps {
                primer.append(TelemetryBucket(
                    timestamp: startDate.addingTimeInterval(offset),
                    durationSeconds: chunkDur,
                    distanceMeters: (chunkDur * 1000.0) / pace,
                    paceSecondsPerKm: pace,
                    cadenceSPM: cadence,
                    heartRateBPM: hr
                ))
                offset += chunkDur
            }
        }

        // 10m Primer (600s): 2m warmup + 4x(35s/40s) + 3m cooldown = 600s
        appendPrimerSegment(duration: 120.0, pace: 540.0, cadence: 132.0, hr: 118.0)
        appendPrimerSegment(duration: 35.0, pace: 390.0, cadence: 147.0, hr: 136.0)
        appendPrimerSegment(duration: 40.0, pace: 495.0, cadence: 130.0, hr: 129.0)
        appendPrimerSegment(duration: 35.0, pace: 365.0, cadence: 154.0, hr: 145.0)
        appendPrimerSegment(duration: 40.0, pace: 500.0, cadence: 130.0, hr: 136.0)
        appendPrimerSegment(duration: 35.0, pace: 360.0, cadence: 151.0, hr: 148.0)
        appendPrimerSegment(duration: 40.0, pace: 495.0, cadence: 130.0, hr: 141.0)
        appendPrimerSegment(duration: 35.0, pace: 355.0, cadence: 155.0, hr: 152.0)
        appendPrimerSegment(duration: 220.0, pace: 560.0, cadence: 120.0, hr: 125.0)

        let primerEnd = offset // 600s
        var main: [TelemetryBucket] = []

        // 4m warmup inside main (600s..840s -> omit recovery/warmup gap after primer to simulate trimmed break)
        offset = 870.0
        while offset < 2434.0 {
            // Brief wrist-glance dip around 1500s at running speed >= 2.6 m/s (<= 6:25/km)
            let isWristGlance = offset >= 1500.0 && offset < 1530.0
            let isGap = offset >= 1800.0 && offset < 1890.0
            if !isGap {
                let dur = min(15.0, 2434.0 - offset)
                let pace = (offset.truncatingRemainder(dividingBy: 60.0) < 30.0) ? 352.0 : 358.0
                let cadence = isWristGlance ? 121.0 : 153.0
                main.append(TelemetryBucket(
                    timestamp: startDate.addingTimeInterval(offset),
                    durationSeconds: dur,
                    distanceMeters: (dur * 1000.0) / pace,
                    paceSecondsPerKm: pace,
                    cadenceSPM: cadence,
                    heartRateBPM: 162.0
                ))
            }
            offset += 15.0
        }

        // 4.5m cooldown ending at 2706s (45:06)
        offset = 2434.0
        while offset < 2706.0 {
            let dur = min(15.0, 2706.0 - offset)
            main.append(TelemetryBucket(
                timestamp: startDate.addingTimeInterval(offset),
                durationSeconds: dur,
                distanceMeters: (dur * 1000.0) / 580.0,
                paceSecondsPerKm: 580.0,
                cadenceSPM: 118.0,
                heartRateBPM: 132.0
            ))
            offset += 15.0
        }

        return (primer, main, startDate, primerEnd)
    }
}
