import Foundation

// MARK: - Watch Companion Phase

/// Biomechanical execution phase of an active or completed Apple Watch workout session.
public enum WatchCompanionPhase: String, Sendable, Codable, Equatable, CaseIterable {
    case idle
    case calibrating
    case running
    case surge
    case recover
    case paused
    case completed

    /// Whether this phase indicates an active, in-progress, or paused workout session.
    public var isActiveWorkout: Bool {
        switch self {
        case .calibrating, .running, .surge, .recover, .paused:
            return true
        case .idle, .completed:
            return false
        }
    }
}

// MARK: - Remote Companion Commands

/// Bidirectional control command transmitted between paired iPhone and Apple Watch companion sessions.
public enum WatchRemoteCommand: String, Sendable, Codable, Equatable, CaseIterable {
    case pauseWorkout
    case resumeWorkout
    case endWorkout
    case toggleVoiceCues
    case requestContextSync

    /// User-facing descriptive title for companion buttons and remote action indicators.
    public var title: String {
        switch self {
        case .pauseWorkout:
            return "Pause Workout"
        case .resumeWorkout:
            return "Resume Workout"
        case .endWorkout:
            return "End Workout"
        case .toggleVoiceCues:
            return "Toggle Voice Cues"
        case .requestContextSync:
            return "Request Context Sync"
        }
    }
}

// MARK: - Location Presentation Extension

extension PacingLocation {
    /// Human-readable title for workout environment display.
    public var title: String {
        switch self {
        case .outdoor:
            return "Outdoor"
        case .indoor:
            return "Indoor"
        }
    }
}

// MARK: - Watch Live Run Snapshot

/// Pure, serializable snapshot of live Apple Watch workout telemetry and hollow presentation states.
public struct WatchLiveRunSnapshot: Sendable, Codable, Equatable {
    public static let currentSchemaVersion: Int = 1

    /// Schema version for payload forward compatibility.
    public let schemaVersion: Int
    /// Biomechanical phase of the workout session.
    public let phase: WatchCompanionPhase
    /// Workout operating environment (indoor treadmill vs outdoor GPS).
    public let location: PacingLocation
    /// Athlete high-level running intent.
    public let runIntent: WatchRunIntent
    /// Prescribed drill title if the session was seeded from an iPhone prescription.
    public let prescribedDrillTitle: String?
    /// User-facing descriptive state title (e.g. "Calibrating", "Adaptive Pacing", "Paused").
    public let stateTitle: String
    /// Empathetic biometric coaching label (e.g. "Cadence & HR Nominal").
    public let biometricStatusLabel: String
    /// Accent color token bound to the current pacing state and telemetry signals.
    public let biometricStatusToken: PacingAccentToken
    /// Pre-formatted current filtered pace string (e.g. "5:12 /km").
    public let filteredPaceFormatted: String
    /// Pre-formatted target pace band string (e.g. "5:15 /km").
    public let targetPaceFormatted: String
    /// Pre-formatted heart rate string (e.g. "148 BPM").
    public let filteredHeartRateFormatted: String
    /// Pre-formatted cadence string (e.g. "172 SPM").
    public let filteredCadenceFormatted: String
    /// Pre-formatted workout elapsed time string (e.g. "14:28").
    public let elapsedTimeFormatted: String
    /// Concise pace deviation label (e.g. "+3 s/km fast" or "On Target").
    public let deviationTitle: String
    /// Normalized gauge needle position along the 0.0...1.0 dial arc.
    public let paceGaugeNormalizedPosition: Double
    /// Lower bound of the target pace green band on the normalized dial (0.0...1.0).
    public let targetBandLowerNormalized: Double
    /// Upper bound of the target pace green band on the normalized dial (0.0...1.0).
    public let targetBandUpperNormalized: Double
    /// Calibration phase progress (0.0...1.0), or `nil` once calibration is complete.
    public let calibrationProgress: Double?
    /// Post-run 3-bullet takeaway summary populated upon session completion.
    public let completedDebrief: WatchRunDebrief?
    /// Active adaptive micro-block visual badge (e.g. "CADENCE 158->162"), or `nil` when inactive.
    public let activeBlockBadge: String?
    /// Pre-formatted remaining countdown for the active micro-block (e.g. "2:45"), or `nil`.
    public let activeBlockRemainingFormatted: String?
    /// Active short-burst tactile cue snapshot driving watchOS haptics, or `nil` when silent.
    public let activeTactileCue: ActiveTactileCue?
    /// Epoch timestamp (in seconds) when this snapshot was captured on Apple Watch.
    public let updatedAtEpochSeconds: TimeInterval
    /// Deterministic 400m track lap kinematics snapshot, or `nil` when omitted.
    public let trackSnapshot: LiveTrackSnapshot?
    /// Bounded 8-minute rolling trajectory summary, or `nil` when omitted.
    public let trajectorySummary: LiveTrajectorySummary?
    /// Active prescribed segment title (e.g. "Cadence Pyramids"), or `nil` outside a session plan.
    public let segmentTitle: String?
    /// Active prescribed segment index label (e.g. "1/2"), or `nil` outside a session plan.
    public let segmentIndexLabel: String?
    /// Remaining seconds in the active prescribed segment, or `nil` outside a session plan.
    public let segmentRemainingSeconds: Int?

    public init(
        schemaVersion: Int = WatchLiveRunSnapshot.currentSchemaVersion,
        phase: WatchCompanionPhase,
        location: PacingLocation,
        runIntent: WatchRunIntent,
        prescribedDrillTitle: String? = nil,
        stateTitle: String,
        biometricStatusLabel: String,
        biometricStatusToken: PacingAccentToken,
        filteredPaceFormatted: String,
        targetPaceFormatted: String,
        filteredHeartRateFormatted: String,
        filteredCadenceFormatted: String,
        elapsedTimeFormatted: String,
        deviationTitle: String,
        paceGaugeNormalizedPosition: Double,
        targetBandLowerNormalized: Double,
        targetBandUpperNormalized: Double,
        calibrationProgress: Double? = nil,
        completedDebrief: WatchRunDebrief? = nil,
        activeBlockBadge: String? = nil,
        activeBlockRemainingFormatted: String? = nil,
        activeTactileCue: ActiveTactileCue? = nil,
        updatedAtEpochSeconds: TimeInterval,
        trackSnapshot: LiveTrackSnapshot? = nil,
        trajectorySummary: LiveTrajectorySummary? = nil,
        segmentTitle: String? = nil,
        segmentIndexLabel: String? = nil,
        segmentRemainingSeconds: Int? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.phase = phase
        self.location = location
        self.runIntent = runIntent
        self.prescribedDrillTitle = prescribedDrillTitle
        self.stateTitle = stateTitle
        self.biometricStatusLabel = biometricStatusLabel
        self.biometricStatusToken = biometricStatusToken
        self.filteredPaceFormatted = filteredPaceFormatted
        self.targetPaceFormatted = targetPaceFormatted
        self.filteredHeartRateFormatted = filteredHeartRateFormatted
        self.filteredCadenceFormatted = filteredCadenceFormatted
        self.elapsedTimeFormatted = elapsedTimeFormatted
        self.deviationTitle = deviationTitle
        self.paceGaugeNormalizedPosition = paceGaugeNormalizedPosition
        self.targetBandLowerNormalized = targetBandLowerNormalized
        self.targetBandUpperNormalized = targetBandUpperNormalized
        self.calibrationProgress = calibrationProgress
        self.completedDebrief = completedDebrief
        self.activeBlockBadge = activeBlockBadge
        self.activeBlockRemainingFormatted = activeBlockRemainingFormatted
        self.activeTactileCue = activeTactileCue
        self.updatedAtEpochSeconds = updatedAtEpochSeconds
        self.trackSnapshot = trackSnapshot
        self.trajectorySummary = trajectorySummary
        self.segmentTitle = segmentTitle
        self.segmentIndexLabel = segmentIndexLabel
        self.segmentRemainingSeconds = segmentRemainingSeconds
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case phase
        case location
        case runIntent
        case prescribedDrillTitle
        case stateTitle
        case biometricStatusLabel
        case biometricStatusToken
        case filteredPaceFormatted
        case targetPaceFormatted
        case filteredHeartRateFormatted
        case filteredCadenceFormatted
        case elapsedTimeFormatted
        case deviationTitle
        case paceGaugeNormalizedPosition
        case targetBandLowerNormalized
        case targetBandUpperNormalized
        case calibrationProgress
        case completedDebrief
        case activeBlockBadge
        case activeBlockRemainingFormatted
        case activeTactileCue
        case updatedAtEpochSeconds
        case trackSnapshot
        case trajectorySummary
        case segmentTitle
        case segmentIndexLabel
        case segmentRemainingSeconds
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? Self.currentSchemaVersion
        self.phase = try container.decode(WatchCompanionPhase.self, forKey: .phase)
        self.location = try container.decode(PacingLocation.self, forKey: .location)
        self.runIntent = try container.decode(WatchRunIntent.self, forKey: .runIntent)
        self.prescribedDrillTitle = try container.decodeIfPresent(String.self, forKey: .prescribedDrillTitle)
        self.stateTitle = try container.decode(String.self, forKey: .stateTitle)
        self.biometricStatusLabel = try container.decode(String.self, forKey: .biometricStatusLabel)
        self.biometricStatusToken = try container.decode(PacingAccentToken.self, forKey: .biometricStatusToken)
        self.filteredPaceFormatted = try container.decode(String.self, forKey: .filteredPaceFormatted)
        self.targetPaceFormatted = try container.decode(String.self, forKey: .targetPaceFormatted)
        self.filteredHeartRateFormatted = try container.decode(String.self, forKey: .filteredHeartRateFormatted)
        self.filteredCadenceFormatted = try container.decode(String.self, forKey: .filteredCadenceFormatted)
        self.elapsedTimeFormatted = try container.decode(String.self, forKey: .elapsedTimeFormatted)
        self.deviationTitle = try container.decode(String.self, forKey: .deviationTitle)
        self.paceGaugeNormalizedPosition = try container.decode(Double.self, forKey: .paceGaugeNormalizedPosition)
        self.targetBandLowerNormalized = try container.decode(Double.self, forKey: .targetBandLowerNormalized)
        self.targetBandUpperNormalized = try container.decode(Double.self, forKey: .targetBandUpperNormalized)
        self.calibrationProgress = try container.decodeIfPresent(Double.self, forKey: .calibrationProgress)
        self.completedDebrief = try container.decodeIfPresent(WatchRunDebrief.self, forKey: .completedDebrief)
        self.activeBlockBadge = try container.decodeIfPresent(String.self, forKey: .activeBlockBadge)
        self.activeBlockRemainingFormatted = try container.decodeIfPresent(String.self, forKey: .activeBlockRemainingFormatted)
        self.activeTactileCue = try container.decodeIfPresent(ActiveTactileCue.self, forKey: .activeTactileCue)
        self.updatedAtEpochSeconds = try container.decode(TimeInterval.self, forKey: .updatedAtEpochSeconds)
        self.trackSnapshot = try container.decodeIfPresent(LiveTrackSnapshot.self, forKey: .trackSnapshot)
        self.trajectorySummary = try container.decodeIfPresent(LiveTrajectorySummary.self, forKey: .trajectorySummary)
        self.segmentTitle = try container.decodeIfPresent(String.self, forKey: .segmentTitle)
        self.segmentIndexLabel = try container.decodeIfPresent(String.self, forKey: .segmentIndexLabel)
        self.segmentRemainingSeconds = try container.decodeIfPresent(Int.self, forKey: .segmentRemainingSeconds)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(phase, forKey: .phase)
        try container.encode(location, forKey: .location)
        try container.encode(runIntent, forKey: .runIntent)
        try container.encodeIfPresent(prescribedDrillTitle, forKey: .prescribedDrillTitle)
        try container.encode(stateTitle, forKey: .stateTitle)
        try container.encode(biometricStatusLabel, forKey: .biometricStatusLabel)
        try container.encode(biometricStatusToken, forKey: .biometricStatusToken)
        try container.encode(filteredPaceFormatted, forKey: .filteredPaceFormatted)
        try container.encode(targetPaceFormatted, forKey: .targetPaceFormatted)
        try container.encode(filteredHeartRateFormatted, forKey: .filteredHeartRateFormatted)
        try container.encode(filteredCadenceFormatted, forKey: .filteredCadenceFormatted)
        try container.encode(elapsedTimeFormatted, forKey: .elapsedTimeFormatted)
        try container.encode(deviationTitle, forKey: .deviationTitle)
        try container.encode(paceGaugeNormalizedPosition, forKey: .paceGaugeNormalizedPosition)
        try container.encode(targetBandLowerNormalized, forKey: .targetBandLowerNormalized)
        try container.encode(targetBandUpperNormalized, forKey: .targetBandUpperNormalized)
        try container.encodeIfPresent(calibrationProgress, forKey: .calibrationProgress)
        try container.encodeIfPresent(completedDebrief, forKey: .completedDebrief)
        try container.encodeIfPresent(activeBlockBadge, forKey: .activeBlockBadge)
        try container.encodeIfPresent(activeBlockRemainingFormatted, forKey: .activeBlockRemainingFormatted)
        try container.encodeIfPresent(activeTactileCue, forKey: .activeTactileCue)
        try container.encode(updatedAtEpochSeconds, forKey: .updatedAtEpochSeconds)
        try container.encodeIfPresent(trackSnapshot, forKey: .trackSnapshot)
        try container.encodeIfPresent(trajectorySummary, forKey: .trajectorySummary)
        try container.encodeIfPresent(segmentTitle, forKey: .segmentTitle)
        try container.encodeIfPresent(segmentIndexLabel, forKey: .segmentIndexLabel)
        try container.encodeIfPresent(segmentRemainingSeconds, forKey: .segmentRemainingSeconds)
    }

    /// Whether this snapshot schema version is supported by the compiled runtime.
    public var isSupportedSchema: Bool {
        schemaVersion <= WatchLiveRunSnapshot.currentSchemaVersion
    }

    /// Whether the watch is currently in an active or paused workout state.
    public var isActiveWorkout: Bool {
        phase.isActiveWorkout
    }

    /// Whether the watch workout is currently in a paused state.
    public var isPaused: Bool {
        phase == .paused
    }

    /// Determines whether the snapshot telemetry has become stale based on elapsed seconds.
    /// Active sessions expire after `maxAgeSeconds` (default 45s), while paused or completed
    /// sessions expire after `maxPausedOrCompletedAgeSeconds` (default 4 hours / 14,400s).
    public func isStale(
        at nowEpochSeconds: TimeInterval,
        maxAgeSeconds: TimeInterval = 45.0,
        maxPausedOrCompletedAgeSeconds: TimeInterval = 14_400.0
    ) -> Bool {
        if phase == .completed || isPaused {
            return (nowEpochSeconds - updatedAtEpochSeconds) > maxPausedOrCompletedAgeSeconds
        }
        return (nowEpochSeconds - updatedAtEpochSeconds) > maxAgeSeconds
    }

    /// High-level presentation header title (Run Debrief on completion, paused notice, active segment title, prescribed drill if within primer window, or run intent).
    public var headerTitle: String {
        if phase == .completed {
            return "Run Debrief"
        }
        if phase == .paused {
            return "Apple Watch Paused"
        }
        if let activeSegment = segmentTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !activeSegment.isEmpty {
            return activeSegment
        }
        if let prescribed = prescribedDrillTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
           !prescribed.isEmpty,
           Self.parseElapsedSeconds(elapsedTimeFormatted) <= 1200 {
            return prescribed
        }
        return runIntent.title
    }

    /// Parses `"m:ss"` or `"h:mm:ss"` elapsed strings into total seconds.
    internal static func parseElapsedSeconds(_ formatted: String) -> Int {
        let parts = formatted.split(separator: ":").compactMap { Int($0) }
        switch parts.count {
        case 2:
            return parts[0] * 60 + parts[1]
        case 3:
            return parts[0] * 3600 + parts[1] * 60 + parts[2]
        default:
            return 0
        }
    }

    /// Pre-computed subtitle combining run intent and environment (e.g. "Adaptive Base • Outdoor").
    public var intentAndLocationSubtitle: String {
        "\(runIntent.title) • \(location.title)"
    }

    /// Pre-formatted remaining countdown for the active prescribed segment (e.g. "6:45"), or `nil`.
    public var segmentRemainingFormatted: String? {
        Self.formatSegmentRemaining(seconds: segmentRemainingSeconds)
    }

    /// Pure formatter for remaining segment countdown seconds (`m:ss`), or `nil` when absent or negative.
    public static func formatSegmentRemaining(seconds: Int?) -> String? {
        guard let seconds, seconds >= 0 else { return nil }
        return AdaptivePacingCore.formatMinutesSeconds(seconds)
    }

    /// Compact combined segment step label (e.g. "1/2 · Cadence Pyramids"), or `nil` when inactive.
    public static func formatSegmentStepLabel(indexLabel: String?, title: String?) -> String? {
        let parts = [indexLabel, title]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !parts.isEmpty else { return nil }
        return parts.joined(separator: " · ")
    }

    /// Factory mapping an active `PacingDisplayState` and context to a pure `WatchLiveRunSnapshot`.
    public static func from(
        displayState: PacingDisplayState,
        location: PacingLocation,
        runIntent: WatchRunIntent,
        prescribedDrillTitle: String? = nil,
        isPaused: Bool = false,
        isCompleted: Bool = false,
        completedDebrief: WatchRunDebrief? = nil,
        useMetricSystem: Bool = true,
        trackSnapshot: LiveTrackSnapshot? = nil,
        trajectorySummary: LiveTrajectorySummary? = nil,
        segmentTitle: String? = nil,
        segmentIndexLabel: String? = nil,
        segmentRemainingSeconds: Int? = nil,
        updatedAtEpochSeconds: TimeInterval
    ) -> WatchLiveRunSnapshot {
        let phase: WatchCompanionPhase = {
            if isCompleted {
                return .completed
            }
            if isPaused {
                return .paused
            }
            switch displayState.state {
            case .calibrating:
                return .calibrating
            case .tracking:
                return .running
            case .surge:
                return .surge
            case .recover:
                return .recover
            }
        }()

        let stateTitle: String = {
            if isCompleted {
                return "Completed"
            }
            if isPaused {
                return "Paused"
            }
            return displayState.stateTitle
        }()

        let resolvedSegmentTitle = segmentTitle ?? (isCompleted ? nil : displayState.segmentTitle)
        let resolvedSegmentIndex = segmentIndexLabel ?? (isCompleted ? nil : displayState.segmentIndexLabel)
        let resolvedSegmentRemaining = segmentRemainingSeconds ?? (isCompleted ? nil : displayState.segmentRemainingSeconds)
        let resolvedDeviationTitle = isCompleted ? "" : displayState.deviationTitle
        let resolvedStatusLabel = isCompleted ? "Session Complete" : displayState.biometricStatusLabel
        let resolvedStatusToken = isCompleted ? .vibrantGreen : displayState.biometricStatusToken

        return WatchLiveRunSnapshot(
            schemaVersion: currentSchemaVersion,
            phase: phase,
            location: location,
            runIntent: runIntent,
            prescribedDrillTitle: prescribedDrillTitle,
            stateTitle: stateTitle,
            biometricStatusLabel: resolvedStatusLabel,
            biometricStatusToken: resolvedStatusToken,
            filteredPaceFormatted: displayState.filteredPaceFormatted(useMetric: useMetricSystem),
            targetPaceFormatted: displayState.targetPaceFormatted(useMetric: useMetricSystem),
            filteredHeartRateFormatted: displayState.filteredHeartRateFormatted,
            filteredCadenceFormatted: displayState.filteredCadenceFormatted,
            elapsedTimeFormatted: displayState.elapsedTimeFormatted,
            deviationTitle: resolvedDeviationTitle,
            paceGaugeNormalizedPosition: displayState.paceGaugeNormalizedPosition,
            targetBandLowerNormalized: displayState.targetBandLowerNormalized,
            targetBandUpperNormalized: displayState.targetBandUpperNormalized,
            calibrationProgress: displayState.calibrationProgress,
            completedDebrief: completedDebrief,
            activeBlockBadge: displayState.activeBlockBadge,
            activeBlockRemainingFormatted: displayState.activeBlockRemainingFormatted,
            activeTactileCue: displayState.activeTactileCue,
            updatedAtEpochSeconds: updatedAtEpochSeconds,
            trackSnapshot: trackSnapshot,
            trajectorySummary: trajectorySummary,
            segmentTitle: resolvedSegmentTitle,
            segmentIndexLabel: resolvedSegmentIndex,
            segmentRemainingSeconds: resolvedSegmentRemaining
        )
    }

    /// Factory creating an idle placeholder snapshot when no active session is running on Apple Watch.
    public static func idle(
        location: PacingLocation = .outdoor,
        runIntent: WatchRunIntent = .adaptiveBase,
        updatedAtEpochSeconds: TimeInterval = 0
    ) -> WatchLiveRunSnapshot {
        WatchLiveRunSnapshot(
            schemaVersion: currentSchemaVersion,
            phase: .idle,
            location: location,
            runIntent: runIntent,
            prescribedDrillTitle: nil,
            stateTitle: "Ready",
            biometricStatusLabel: "",
            biometricStatusToken: .neutral,
            filteredPaceFormatted: "--",
            targetPaceFormatted: "--",
            filteredHeartRateFormatted: "--",
            filteredCadenceFormatted: "--",
            elapsedTimeFormatted: "0:00",
            deviationTitle: "",
            paceGaugeNormalizedPosition: 0.5,
            targetBandLowerNormalized: 0.42,
            targetBandUpperNormalized: 0.58,
            calibrationProgress: nil,
            completedDebrief: nil,
            activeBlockBadge: nil,
            activeBlockRemainingFormatted: nil,
            activeTactileCue: nil,
            updatedAtEpochSeconds: updatedAtEpochSeconds,
            trackSnapshot: nil,
            trajectorySummary: nil,
            segmentTitle: nil,
            segmentIndexLabel: nil,
            segmentRemainingSeconds: nil
        )
    }
}

// MARK: - PacingDisplayState Live Snapshot Extension

extension PacingDisplayState {
    /// Maps this active display state into a pure `WatchLiveRunSnapshot` for companion broadcast.
    public func makeLiveSnapshot(
        location: PacingLocation,
        runIntent: WatchRunIntent,
        prescribedDrillTitle: String? = nil,
        isPaused: Bool = false,
        isCompleted: Bool = false,
        completedDebrief: WatchRunDebrief? = nil,
        useMetricSystem: Bool = true,
        trackSnapshot: LiveTrackSnapshot? = nil,
        trajectorySummary: LiveTrajectorySummary? = nil,
        segmentTitle: String? = nil,
        segmentIndexLabel: String? = nil,
        segmentRemainingSeconds: Int? = nil,
        updatedAtEpochSeconds: TimeInterval
    ) -> WatchLiveRunSnapshot {
        WatchLiveRunSnapshot.from(
            displayState: self,
            location: location,
            runIntent: runIntent,
            prescribedDrillTitle: prescribedDrillTitle,
            isPaused: isPaused,
            isCompleted: isCompleted,
            completedDebrief: completedDebrief,
            useMetricSystem: useMetricSystem,
            trackSnapshot: trackSnapshot,
            trajectorySummary: trajectorySummary,
            segmentTitle: segmentTitle,
            segmentIndexLabel: segmentIndexLabel,
            segmentRemainingSeconds: segmentRemainingSeconds,
            updatedAtEpochSeconds: updatedAtEpochSeconds
        )
    }
}
