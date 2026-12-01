import Foundation

// MARK: - Canonical Wind Tunnel Scenario Catalog

/// Curated virtual runner scenarios across all four running environments plus adversarial traps.
public enum WindTunnelScenarioCatalog {

    public static var allScenarios: [WindTunnelScenario] {
        [
            treadmillPK97Scenario,
            treadmillInclineTrapScenario,
            track400mIntervalsScenario,
            roadUrbanStopsScenario,
            trailRollingClimbsScenario,
            overreachingStrainGateScenario
        ]
    }

    public static func scenario(id: String) -> WindTunnelScenario? {
        let normalized = id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return allScenarios.first { $0.id.lowercased() == normalized }
    }

    // MARK: - Shared Runner Profiles & Seed History

    private static let intermediateProfile = VirtualRunnerProfile(
        age: 28,
        heightCm: 171.0,
        restingHR: 54.0,
        maxHR: 188.0,
        thresholdPaceSecPerKm: 365.0,
        easyPaceSecPerKm: 495.0,
        baseCadenceSPM: 150.0,
        trainingGoal: "10K Race",
        hasFootpod: false
    )

    private static let trackFootpodProfile = VirtualRunnerProfile(
        age: 28,
        heightCm: 175.0,
        restingHR: 50.0,
        maxHR: 190.0,
        thresholdPaceSecPerKm: 310.0,
        easyPaceSecPerKm: 390.0,
        baseCadenceSPM: 162.0,
        trainingGoal: "5K Race",
        hasFootpod: true
    )

    private static let healthyMixedHistory: [WindTunnelHistorySeedSpec] = [
        WindTunnelHistorySeedSpec(daysAgo: 26, durationSeconds: 2400, distanceMeters: 5000, workingAvgPaceSecPerKm: 480, workingAvgCadenceSPM: 149, workingAvgHeartRateBPM: 138, percentZone4: 0.0, detectedType: "Easy Run", isIndoor: true),
        WindTunnelHistorySeedSpec(daysAgo: 23, durationSeconds: 2200, distanceMeters: 5600, workingAvgPaceSecPerKm: 392, workingAvgCadenceSPM: 155, workingAvgHeartRateBPM: 159, percentZone4: 0.50, detectedType: "Tempo Run", isIndoor: true),
        WindTunnelHistorySeedSpec(daysAgo: 20, durationSeconds: 2700, distanceMeters: 5400, workingAvgPaceSecPerKm: 500, workingAvgCadenceSPM: 148, workingAvgHeartRateBPM: 139, percentZone4: 0.0, detectedType: "Easy Run", isIndoor: true),
        WindTunnelHistorySeedSpec(daysAgo: 17, durationSeconds: 2400, distanceMeters: 5050, workingAvgPaceSecPerKm: 475, workingAvgCadenceSPM: 150, workingAvgHeartRateBPM: 137, percentZone4: 0.0, detectedType: "Easy Run", isIndoor: true),
        WindTunnelHistorySeedSpec(daysAgo: 13, durationSeconds: 2400, distanceMeters: 5100, workingAvgPaceSecPerKm: 470, workingAvgCadenceSPM: 150, workingAvgHeartRateBPM: 138, percentZone4: 0.0, detectedType: "Easy Run", isIndoor: true),
        WindTunnelHistorySeedSpec(daysAgo: 9, durationSeconds: 2450, distanceMeters: 5150, workingAvgPaceSecPerKm: 475, workingAvgCadenceSPM: 150, workingAvgHeartRateBPM: 139, percentZone4: 0.0, detectedType: "Easy Run", isIndoor: true),
        WindTunnelHistorySeedSpec(daysAgo: 5, durationSeconds: 1900, distanceMeters: 5050, workingAvgPaceSecPerKm: 375, workingAvgCadenceSPM: 156, workingAvgHeartRateBPM: 162, percentZone4: 0.65, detectedType: "Tempo Run", isIndoor: true),
        WindTunnelHistorySeedSpec(daysAgo: 3, durationSeconds: 2400, distanceMeters: 5000, workingAvgPaceSecPerKm: 480, workingAvgCadenceSPM: 151, workingAvgHeartRateBPM: 137, percentZone4: 0.0, detectedType: "Easy Run", isIndoor: true)
    ]

    /// Reproduces the `2026-11-23` overreaching / declining-EF 30-day history (ACWR ~ 1.32, `.easeUp`).
    private static let pk97OverreachingHistory: [WindTunnelHistorySeedSpec] = [
        WindTunnelHistorySeedSpec(daysAgo: 28, durationSeconds: 2400, distanceMeters: 5020, workingAvgPaceSecPerKm: 478, workingAvgCadenceSPM: 151, workingAvgHeartRateBPM: 135, percentZone4: 0.0, detectedType: "Easy Run", isIndoor: true),
        WindTunnelHistorySeedSpec(daysAgo: 25, durationSeconds: 2400, distanceMeters: 4420, workingAvgPaceSecPerKm: 493, workingAvgCadenceSPM: 148, workingAvgHeartRateBPM: 142, percentZone4: 0.0, detectedType: "Easy Run", isIndoor: true),
        WindTunnelHistorySeedSpec(daysAgo: 22, durationSeconds: 2260, distanceMeters: 5010, workingAvgPaceSecPerKm: 438, workingAvgCadenceSPM: 151, workingAvgHeartRateBPM: 139, percentZone4: 0.0, detectedType: "Easy Run", isIndoor: true),
        WindTunnelHistorySeedSpec(daysAgo: 18, durationSeconds: 2100, distanceMeters: 4550, workingAvgPaceSecPerKm: 461, workingAvgCadenceSPM: 145, workingAvgHeartRateBPM: 143, percentZone4: 0.0, detectedType: "Easy Run", isIndoor: true),
        WindTunnelHistorySeedSpec(daysAgo: 13, durationSeconds: 2540, distanceMeters: 6200, workingAvgPaceSecPerKm: 391, workingAvgCadenceSPM: 155, workingAvgHeartRateBPM: 161, percentZone4: 0.50, detectedType: "Tempo Run", isIndoor: true, hadCardiacDrift: true, driftBPM: 14),
        WindTunnelHistorySeedSpec(daysAgo: 10, durationSeconds: 2570, distanceMeters: 5150, workingAvgPaceSecPerKm: 482, workingAvgCadenceSPM: 150, workingAvgHeartRateBPM: 145, percentZone4: 0.0, detectedType: "Easy Run", isIndoor: true, hadCardiacDrift: true, driftBPM: 10),
        WindTunnelHistorySeedSpec(daysAgo: 7, durationSeconds: 3207, distanceMeters: 6066, workingAvgPaceSecPerKm: 520, workingAvgCadenceSPM: 146, workingAvgHeartRateBPM: 144, percentZone4: 0.0, detectedType: "Easy Run", isIndoor: true, hadCardiacDrift: true, driftBPM: 12),
        WindTunnelHistorySeedSpec(daysAgo: 5, durationSeconds: 1909, distanceMeters: 5053, workingAvgPaceSecPerKm: 375, workingAvgCadenceSPM: 156, workingAvgHeartRateBPM: 169, percentZone4: 0.74, detectedType: "Tempo Run", isIndoor: true),
        WindTunnelHistorySeedSpec(daysAgo: 4, durationSeconds: 3305, distanceMeters: 5532, workingAvgPaceSecPerKm: 515, workingAvgCadenceSPM: 144, workingAvgHeartRateBPM: 146, percentZone4: 0.0, detectedType: "Easy Run", isIndoor: true)
    ]

    // MARK: - Scenarios

    /// 1. Faithful reconstruction of the `2026-11-23 PK=97` combined indoor treadmill session.
    private static let treadmillPK97Scenario: WindTunnelScenario = {
        var segments: [WindTunnelSegmentSpec] = [
            // 10m Primer: 2m warmup + 4 x (35s work / 40s rec) + 3m cooldown = 600s
            WindTunnelSegmentSpec(role: .primer, title: "Cadence Pyramids", drillId: "cadence_pyramids", targetCadence: "152-158", durationSeconds: 120, targetPaceSecPerKm: 540, targetCadenceSPM: 132, hrFractionOfReserve: 0.35, isWalkRecovery: true),
            WindTunnelSegmentSpec(role: .primer, title: "Cadence Pyramids", drillId: "cadence_pyramids", targetCadence: "152-158", durationSeconds: 35, targetPaceSecPerKm: 390, targetCadenceSPM: 148, hrFractionOfReserve: 0.58),
            WindTunnelSegmentSpec(role: .primer, title: "Cadence Pyramids", drillId: "cadence_pyramids", targetCadence: "152-158", durationSeconds: 40, targetPaceSecPerKm: 495, targetCadenceSPM: 144, hrFractionOfReserve: 0.52, isWalkRecovery: true),
            WindTunnelSegmentSpec(role: .primer, title: "Cadence Pyramids", drillId: "cadence_pyramids", targetCadence: "152-158", durationSeconds: 35, targetPaceSecPerKm: 365, targetCadenceSPM: 154, hrFractionOfReserve: 0.65),
            WindTunnelSegmentSpec(role: .primer, title: "Cadence Pyramids", drillId: "cadence_pyramids", targetCadence: "152-158", durationSeconds: 40, targetPaceSecPerKm: 500, targetCadenceSPM: 145, hrFractionOfReserve: 0.58, isWalkRecovery: true),
            WindTunnelSegmentSpec(role: .primer, title: "Cadence Pyramids", drillId: "cadence_pyramids", targetCadence: "152-158", durationSeconds: 35, targetPaceSecPerKm: 360, targetCadenceSPM: 151, hrFractionOfReserve: 0.68),
            WindTunnelSegmentSpec(role: .primer, title: "Cadence Pyramids", drillId: "cadence_pyramids", targetCadence: "152-158", durationSeconds: 40, targetPaceSecPerKm: 495, targetCadenceSPM: 144, hrFractionOfReserve: 0.62, isWalkRecovery: true),
            WindTunnelSegmentSpec(role: .primer, title: "Cadence Pyramids", drillId: "cadence_pyramids", targetCadence: "152-158", durationSeconds: 35, targetPaceSecPerKm: 355, targetCadenceSPM: 155, hrFractionOfReserve: 0.70),
            WindTunnelSegmentSpec(role: .primer, title: "Cadence Pyramids", drillId: "cadence_pyramids", targetCadence: "152-158", durationSeconds: 220, targetPaceSecPerKm: 560, targetCadenceSPM: 120, hrFractionOfReserve: 0.45, isWalkRecovery: true),
            // 35m Main Run: 4m warmup + 26.5m steady tempo (5:54/km) + 4.5m cooldown = 2100s
            WindTunnelSegmentSpec(role: .mainRun, title: "10K Threshold Surges", drillId: "tempo_surges", durationSeconds: 240, targetPaceSecPerKm: 540, targetCadenceSPM: 126, hrFractionOfReserve: 0.48, isWalkRecovery: true),
            WindTunnelSegmentSpec(role: .mainRun, title: "10K Threshold Surges", drillId: "tempo_surges", durationSeconds: 1590, targetPaceSecPerKm: 354, targetCadenceSPM: 153, hrFractionOfReserve: 0.79),
            WindTunnelSegmentSpec(role: .mainRun, title: "10K Threshold Surges", drillId: "tempo_surges", durationSeconds: 270, targetPaceSecPerKm: 580, targetCadenceSPM: 118, hrFractionOfReserve: 0.50, isWalkRecovery: true)
        ]

        let events: [WindTunnelAdversarialEvent] = [
            .wristGlanceCadenceDip(startOffset: 1020, duration: 15, dippedCadenceSPM: 121.0),
            .wristGlanceCadenceDip(startOffset: 1425, duration: 15, dippedCadenceSPM: 122.0),
            .cardiacDriftSurge(startOffset: 1860, hrRiseBPM: 8.0)
        ]

        return WindTunnelScenario(
            id: "treadmill_pk97",
            name: "Indoor Treadmill Combined (PK=97 Replay)",
            environment: .indoorTreadmill,
            runnerProfile: intermediateProfile,
            historySeedSpecs: pk97OverreachingHistory,
            plannedSessionTitle: "10K Threshold Surges",
            watchIntent: .pushPerformance,
            segments: segments,
            events: events,
            oracle: WindTunnelOracle(
                expectedClassifications: ["Tempo Run", "Steady Effort"],
                minWorkingDurationSeconds: 1500,
                maxWorkingDurationSeconds: 2400,
                expectedMinPhaseEndOffsetSeconds: 2300,
                expectedInclineReviewFlag: false,
                expectedTargetCadenceTag: "drillTarget:152-158",
                expectedMinPrimerRepCount: 4,
                expectedHeaderTitleDuringMain: "Zone 2 Easy Aerobic Maintenance",
                forbiddenLiveDeviationTitles: ["Too Slow", "Too Fast"],
                expectedTodayDowngraded: true,
                prohibitedPromptSubstrings: ["prolonged ground contact", "longer ground contact"],
                expectedMinLiveSnapshots: 4
            )
        )
    }()

    /// 2. Indoor treadmill incline trap (flat belt pace, +6% incline HR strain + cadence compression).
    private static let treadmillInclineTrapScenario = WindTunnelScenario(
        id: "treadmill_incline_trap",
        name: "Indoor Treadmill Incline Trap",
        environment: .indoorTreadmill,
        runnerProfile: intermediateProfile,
        historySeedSpecs: healthyMixedHistory,
        plannedSessionTitle: "Zone 2 Aerobic Base",
        watchIntent: .adaptiveBase,
        segments: [
            WindTunnelSegmentSpec(role: .mainRun, title: "Zone 2 Aerobic Base", drillId: "zone2_run", durationSeconds: 1500, targetPaceSecPerKm: 420, targetCadenceSPM: 154, hrFractionOfReserve: 0.62)
        ],
        events: [
            .inclineRamp(startOffset: 540, duration: 900, gradeFraction: 0.06),
            .cardiacDriftSurge(startOffset: 600, hrRiseBPM: 16.0)
        ],
        oracle: WindTunnelOracle(
            expectedClassifications: ["Easy Run", "Steady Effort", "Tempo Run", "Mixed Effort (Review)"],
            minWorkingDurationSeconds: 1300,
            maxWorkingDurationSeconds: 1550,
            expectedInclineReviewFlag: true,
            forbiddenLiveDeviationTitles: ["Too Slow", "Too Fast"],
            expectedMinLiveSnapshots: 3
        )
    )

    /// 3. Outdoor 400m Track interval workout with footpod dynamics.
    private static let track400mIntervalsScenario: WindTunnelScenario = {
        var segments: [WindTunnelSegmentSpec] = [
            WindTunnelSegmentSpec(role: .mainRun, title: "Warm-up", durationSeconds: 240, targetPaceSecPerKm: 410, targetCadenceSPM: 156, hrFractionOfReserve: 0.55)
        ]
        for _ in 0..<5 {
            segments.append(WindTunnelSegmentSpec(role: .mainRun, title: "5K Rhythm Intervals", drillId: "rhythm_intervals", durationSeconds: 95, targetPaceSecPerKm: 280, targetCadenceSPM: 170, hrFractionOfReserve: 0.86))
            segments.append(WindTunnelSegmentSpec(role: .mainRun, title: "5K Rhythm Intervals", drillId: "rhythm_intervals", durationSeconds: 95, targetPaceSecPerKm: 450, targetCadenceSPM: 132, hrFractionOfReserve: 0.60, isWalkRecovery: true))
        }
        segments.append(WindTunnelSegmentSpec(role: .mainRun, title: "Cool-down", durationSeconds: 180, targetPaceSecPerKm: 430, targetCadenceSPM: 148, hrFractionOfReserve: 0.52))

        return WindTunnelScenario(
            id: "track_400m_intervals",
            name: "Outdoor Track 400m Intervals",
            environment: .outdoorTrack,
            runnerProfile: trackFootpodProfile,
            historySeedSpecs: healthyMixedHistory,
            plannedSessionTitle: "5K Rhythm Intervals",
            watchIntent: .pushPerformance,
            segments: segments,
            events: [],
            oracle: WindTunnelOracle(
                expectedClassifications: ["Intervals", "Fartlek"],
                minWorkingDurationSeconds: 800,
                maxWorkingDurationSeconds: 1400,
                expectedInclineReviewFlag: false,
                expectedMinLiveSnapshots: 3
            )
        )
    }()

    /// 4. Outdoor Road / Urban run with red-light dead stops and a GPS multipath spike.
    private static let roadUrbanStopsScenario = WindTunnelScenario(
        id: "road_urban_stops",
        name: "Outdoor Road Urban Stops & GPS Spike",
        environment: .outdoorRoad,
        runnerProfile: intermediateProfile,
        historySeedSpecs: healthyMixedHistory,
        plannedSessionTitle: "Zone 2 Aerobic Base",
        watchIntent: .adaptiveBase,
        segments: [
            WindTunnelSegmentSpec(role: .mainRun, title: "Zone 2 Aerobic Base", drillId: "zone2_run", durationSeconds: 1500, targetPaceSecPerKm: 410, targetCadenceSPM: 156, hrFractionOfReserve: 0.64)
        ],
        events: [
            .redLightDeadStop(startOffset: 420, duration: 45),
            .gpsMultipathSpike(atOffset: 630, duration: 2, spikeSpeedMPS: 8.5),
            .redLightDeadStop(startOffset: 960, duration: 45)
        ],
        oracle: WindTunnelOracle(
            expectedClassifications: ["Easy Run", "Steady Effort", "Urban Traffic", "Mixed Effort (Review)"],
            minWorkingDurationSeconds: 1200,
            maxWorkingDurationSeconds: 1440,
            expectedInclineReviewFlag: false,
            expectedMinLiveSnapshots: 3
        )
    )

    /// 5. Outdoor Trail rolling climbs (+/- 9% grades, cadence compression, elevation gain).
    private static let trailRollingClimbsScenario: WindTunnelScenario = {
        var segments: [WindTunnelSegmentSpec] = [
            WindTunnelSegmentSpec(role: .mainRun, title: "Trail Warm-up", durationSeconds: 180, targetPaceSecPerKm: 450, targetCadenceSPM: 154, hrFractionOfReserve: 0.58, gradeFraction: 0.01)
        ]
        for _ in 0..<4 {
            segments.append(WindTunnelSegmentSpec(role: .mainRun, title: "Trail Climb", durationSeconds: 150, targetPaceSecPerKm: 410, targetCadenceSPM: 156, hrFractionOfReserve: 0.80, gradeFraction: 0.09))
            segments.append(WindTunnelSegmentSpec(role: .mainRun, title: "Trail Descent", durationSeconds: 150, targetPaceSecPerKm: 420, targetCadenceSPM: 152, hrFractionOfReserve: 0.62, gradeFraction: -0.07))
        }
        segments.append(WindTunnelSegmentSpec(role: .mainRun, title: "Trail Cool-down", durationSeconds: 180, targetPaceSecPerKm: 460, targetCadenceSPM: 148, hrFractionOfReserve: 0.52, gradeFraction: 0.0))

        return WindTunnelScenario(
            id: "trail_rolling_climbs",
            name: "Outdoor Trail Rolling Climbs",
            environment: .outdoorTrail,
            runnerProfile: intermediateProfile,
            historySeedSpecs: healthyMixedHistory,
            plannedSessionTitle: "Aerobic Trail Endurance",
            watchIntent: .adaptiveBase,
            segments: segments,
            events: [],
            oracle: WindTunnelOracle(
                expectedClassifications: ["Hill Repeats", "Fartlek", "Intervals", "Steady Effort", "Tempo Run"],
                minWorkingDurationSeconds: 1200,
                maxWorkingDurationSeconds: 1600,
                expectedInclineReviewFlag: false,
                expectedMinLiveSnapshots: 3
            )
        )
    }()

    /// 6. Overreaching strain gate scenario (`.easeUp` trajectory must downgrade Today's Session).
    private static let overreachingStrainGateScenario = WindTunnelScenario(
        id: "overreaching_strain_gate",
        name: "Overreaching Strain Downgrade Gate",
        environment: .indoorTreadmill,
        runnerProfile: intermediateProfile,
        historySeedSpecs: pk97OverreachingHistory,
        plannedSessionTitle: "Zone 1 Active Recovery Flush",
        watchIntent: .recovery,
        segments: [
            WindTunnelSegmentSpec(role: .mainRun, title: "Zone 1 Active Recovery Flush", drillId: "recovery_jog", durationSeconds: 900, targetPaceSecPerKm: 510, targetCadenceSPM: 146, hrFractionOfReserve: 0.45)
        ],
        events: [],
        oracle: WindTunnelOracle(
            expectedClassifications: ["Recovery Run", "Easy Run"],
            minWorkingDurationSeconds: 750,
            maxWorkingDurationSeconds: 920,
            expectedInclineReviewFlag: false,
            forbiddenLiveDeviationTitles: ["Too Slow", "Too Fast"],
            expectedTodayDowngraded: true,
            expectedMinLiveSnapshots: 3
        )
    )
}
