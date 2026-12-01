import Foundation

// MARK: - Watch Context & Session Configuration

/// Versioned payload transferred from iPhone to Apple Watch via `WCSession.updateApplicationContext`.
public struct WatchPacingContext: Sendable, Codable, Equatable {
    public static let currentSchemaVersion: Int = 2

    /// Schema version for forward-compatibility validation.
    public let schemaVersion: Int
    /// Athlete physiological calibration profile.
    public let profile: AthleteCalibrationProfile
    /// Today's synthesized training intent.
    public let intent: PacingSessionIntent
    /// Persisted environment preference from iOS app (indoor vs outdoor).
    public let isIndoorPreferred: Bool?
    /// Preferred unit system: metric (true) vs imperial (false).
    public let useMetricSystem: Bool?
    /// Whether spoken pacing audio cues are enabled on watch.
    public let watchVoiceCuesEnabled: Bool?
    /// Whether today's prescribed session has already been completed and logged.
    public let isTodayCompleted: Bool
    /// Concise completed-run summary shown on the watch companion card (e.g. "5.2 km • 28:14").
    public let completedSummaryLabel: String?

    public init(
        schemaVersion: Int = WatchPacingContext.currentSchemaVersion,
        profile: AthleteCalibrationProfile,
        intent: PacingSessionIntent,
        isIndoorPreferred: Bool? = nil,
        useMetricSystem: Bool? = nil,
        watchVoiceCuesEnabled: Bool? = nil,
        isTodayCompleted: Bool = false,
        completedSummaryLabel: String? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.profile = profile
        self.intent = intent
        self.isIndoorPreferred = isIndoorPreferred
        self.useMetricSystem = useMetricSystem
        self.watchVoiceCuesEnabled = watchVoiceCuesEnabled
        self.isTodayCompleted = isTodayCompleted
        self.completedSummaryLabel = completedSummaryLabel
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case profile
        case intent
        case isIndoorPreferred
        case useMetricSystem
        case watchVoiceCuesEnabled
        case isTodayCompleted
        case completedSummaryLabel
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        self.profile = try container.decode(AthleteCalibrationProfile.self, forKey: .profile)
        self.intent = try container.decode(PacingSessionIntent.self, forKey: .intent)
        self.isIndoorPreferred = try container.decodeIfPresent(Bool.self, forKey: .isIndoorPreferred)
        self.useMetricSystem = try container.decodeIfPresent(Bool.self, forKey: .useMetricSystem)
        self.watchVoiceCuesEnabled = try container.decodeIfPresent(Bool.self, forKey: .watchVoiceCuesEnabled)
        self.isTodayCompleted = try container.decodeIfPresent(Bool.self, forKey: .isTodayCompleted) ?? false
        self.completedSummaryLabel = try container.decodeIfPresent(String.self, forKey: .completedSummaryLabel)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(profile, forKey: .profile)
        try container.encode(intent, forKey: .intent)
        try container.encodeIfPresent(isIndoorPreferred, forKey: .isIndoorPreferred)
        try container.encodeIfPresent(useMetricSystem, forKey: .useMetricSystem)
        try container.encodeIfPresent(watchVoiceCuesEnabled, forKey: .watchVoiceCuesEnabled)
        try container.encode(isTodayCompleted, forKey: .isTodayCompleted)
        try container.encodeIfPresent(completedSummaryLabel, forKey: .completedSummaryLabel)
    }

    /// Whether the watch app's compiled runtime supports this schema version.
    public var isSupportedSchema: Bool {
        schemaVersion <= WatchPacingContext.currentSchemaVersion
    }
}

/// Discrete target pace selection option presented on Apple Watch.
public struct WatchTargetPaceOption: Identifiable, Sendable, Codable, Equatable, Hashable {
    public let id: String
    public let paceSecondsPerKm: Int?
    public let label: String

    public init(id: String, paceSecondsPerKm: Int?, label: String) {
        self.id = id
        self.paceSecondsPerKm = paceSecondsPerKm
        self.label = label
    }

    /// Returns a unit-aware formatted pace label in metric (`/km`) or imperial (`/mi`), falling back to `label` when unset.
    ///
    /// - Parameter useMetric: When `true`, formats in seconds per kilometer; when `false`, converts to seconds per mile.
    /// - Returns: A formatted string such as `"5:00 /km"`, `"8:03 /mi"`, or `"Just Run"`.
    public func label(useMetric: Bool) -> String {
        guard let seconds = paceSecondsPerKm, seconds > 0 else {
            return label
        }
        if useMetric {
            let minutes = seconds / 60
            let secs = seconds % 60
            return String(format: "%d:%02d /km", minutes, secs)
        } else {
            let displaySeconds = Int((Double(seconds) * 1.609344).rounded())
            let minutes = displaySeconds / 60
            let secs = displaySeconds % 60
            return String(format: "%d:%02d /mi", minutes, secs)
        }
    }

    /// Default option where no explicit pace is targeted, adapting around the athlete's natural baseline.
    public static let justRun = WatchTargetPaceOption(
        id: "just-run",
        paceSecondsPerKm: nil,
        label: "Just Run"
    )

    /// Standard presets ranging from 4:00 /km (240 s) to 8:00 /km (480 s) in 15-second steps.
    public static let allOptions: [WatchTargetPaceOption] = {
        var options: [WatchTargetPaceOption] = [.justRun]
        for pace in stride(from: 240, through: 480, by: 15) {
            let minutes = pace / 60
            let seconds = pace % 60
            let label = String(format: "%d:%02d /km", minutes, seconds)
            options.append(WatchTargetPaceOption(id: "\(pace)", paceSecondsPerKm: pace, label: label))
        }
        return options
    }()
}

/// Resolved runtime configuration for an Apple Watch workout session.
public struct WatchResolvedSessionConfig: Sendable, Equatable {
    public let profile: AthleteCalibrationProfile
    public let intent: PacingSessionIntent
    public let requiresTargetPacePicker: Bool
    public let isIndoorPreferred: Bool
    public let isPhoneSessionSynced: Bool
    public let isUserIntentOverride: Bool
    public let isTodayCompleted: Bool
    public let completedSummaryLabel: String?

    public var hasPrescribedDrill: Bool {
        intent.prescribedDrillTitle != nil
    }

    public var prescribedDrillTitle: String? {
        intent.prescribedDrillTitle
    }

    public var targetCadenceFormatted: String? {
        guard let spm = intent.targetCadenceSPM else { return nil }
        return "\(spm) SPM"
    }

    public var durationFormatted: String? {
        guard let mins = intent.prescribedDurationMinutes else { return nil }
        return "\(mins) Min"
    }

    /// Default selection for the watch intent picker. Returns `nil` when a prescribed drill is active.
    /// When synced with iPhone, returns a default selection only when the synced intent maps 1:1
    /// to a watch intent (`.steady` -> `.adaptiveBase`, `.tempo` -> `.pushPerformance`, `.recovery` -> `.recovery`),
    /// and returns `nil` for composite intents (`.easyAerobic`, `.progression`, `.intervals`).
    /// For unsynced standalone runs, maps via `WatchRunIntent.matching(intentKind:)`.
    public var defaultRunIntentSelection: WatchRunIntent? {
        guard !hasPrescribedDrill else { return nil }
        if isPhoneSessionSynced {
            switch intent.intent {
            case .steady:
                return .adaptiveBase
            case .tempo:
                return .pushPerformance
            case .recovery:
                return .recovery
            case .easyAerobic, .progression, .intervals:
                return nil
            }
        }
        return WatchRunIntent.matching(intentKind: intent.intent)
    }

    public init(
        profile: AthleteCalibrationProfile,
        intent: PacingSessionIntent,
        requiresTargetPacePicker: Bool? = nil,
        isIndoorPreferred: Bool = false,
        isPhoneSessionSynced: Bool = false,
        isUserIntentOverride: Bool = false,
        isTodayCompleted: Bool = false,
        completedSummaryLabel: String? = nil
    ) {
        self.profile = profile
        self.intent = intent
        self.requiresTargetPacePicker = requiresTargetPacePicker ?? false
        self.isIndoorPreferred = isIndoorPreferred
        self.isPhoneSessionSynced = isPhoneSessionSynced
        self.isUserIntentOverride = isUserIntentOverride
        self.isTodayCompleted = isTodayCompleted
        self.completedSummaryLabel = completedSummaryLabel
    }

    /// Derives a session configuration tailored to a user-selected running intent and optional selected pace.
    ///
    /// When `runIntent` is `nil`, or `.adaptiveBase` without `isExplicitOverride`, prescribed drills, iPhone
    /// pacing intent, target cadence, duration, and readiness hints are preserved with `requiresTargetPacePicker`
    /// forced to `false`.
    /// When `isExplicitOverride` is `true` for `.adaptiveBase`, or when `.recovery` or `.pushPerformance`
    /// overrides a differing intent or drill, drill fields and stale synced paces are cleared (respecting
    /// `subjectiveDistress`), `requiresTargetPacePicker` stays `false`, and `isUserIntentOverride` is marked
    /// when the session was synced from iPhone.
    public func applying(
        runIntent: WatchRunIntent?,
        selectedPace: Int? = nil,
        isExplicitOverride: Bool = false
    ) -> WatchResolvedSessionConfig {
        guard let runIntent, runIntent != .adaptiveBase || isExplicitOverride else {
            let effectivePace = selectedPace ?? intent.targetPaceSecondsPerKm
            let preservedIntent = PacingSessionIntent(
                targetPaceSecondsPerKm: effectivePace,
                intent: intent.intent,
                subjectiveDistress: intent.subjectiveDistress,
                validForDay: intent.validForDay,
                prescribedDrillTitle: intent.prescribedDrillTitle,
                prescribedDrillId: intent.prescribedDrillId,
                targetCadenceSPM: intent.targetCadenceSPM,
                prescribedDurationMinutes: intent.prescribedDurationMinutes,
                readinessHint: intent.readinessHint,
                sessionPlan: intent.sessionPlan
            )
            return WatchResolvedSessionConfig(
                profile: profile,
                intent: preservedIntent,
                requiresTargetPacePicker: false,
                isIndoorPreferred: isIndoorPreferred,
                isPhoneSessionSynced: isPhoneSessionSynced,
                isUserIntentOverride: false,
                isTodayCompleted: isTodayCompleted,
                completedSummaryLabel: completedSummaryLabel
            )
        }

        let resolvedPacingIntent: PacingIntentKind = {
            switch runIntent {
            case .adaptiveBase:
                if isExplicitOverride {
                    return intent.subjectiveDistress ? .recovery : .easyAerobic
                }
                return intent.intent
            case .recovery:
                return .recovery
            case .pushPerformance:
                return intent.subjectiveDistress ? .recovery : .tempo
            }
        }()

        if !hasPrescribedDrill && intent.intent == resolvedPacingIntent && selectedPace == nil && !intent.subjectiveDistress {
            return WatchResolvedSessionConfig(
                profile: profile,
                intent: intent,
                requiresTargetPacePicker: false,
                isIndoorPreferred: isIndoorPreferred,
                isPhoneSessionSynced: isPhoneSessionSynced,
                isUserIntentOverride: false,
                isTodayCompleted: isTodayCompleted,
                completedSummaryLabel: completedSummaryLabel
            )
        }

        let effectivePace = selectedPace ?? (isPhoneSessionSynced || hasPrescribedDrill ? nil : intent.targetPaceSecondsPerKm)
        let updatedIntent = PacingSessionIntent(
            targetPaceSecondsPerKm: effectivePace,
            intent: resolvedPacingIntent,
            subjectiveDistress: intent.subjectiveDistress,
            validForDay: intent.validForDay,
            prescribedDrillTitle: nil,
            prescribedDrillId: nil,
            targetCadenceSPM: nil,
            prescribedDurationMinutes: nil,
            readinessHint: intent.readinessHint,
            sessionPlan: nil
        )

        return WatchResolvedSessionConfig(
            profile: profile,
            intent: updatedIntent,
            requiresTargetPacePicker: false,
            isIndoorPreferred: isIndoorPreferred,
            isPhoneSessionSynced: isPhoneSessionSynced,
            isUserIntentOverride: isPhoneSessionSynced,
            isTodayCompleted: isTodayCompleted,
            completedSummaryLabel: completedSummaryLabel
        )
    }
}

// MARK: - Watch Run Intent

/// High-level zero-friction running intent selected on Apple Watch.
public enum WatchRunIntent: String, Sendable, Codable, CaseIterable, Identifiable, Equatable {
    case adaptiveBase
    case pushPerformance
    case recovery

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .adaptiveBase:
            return "Aerobic Base"
        case .pushPerformance:
            return "Push / Performance"
        case .recovery:
            return "Recovery"
        }
    }

    /// Maps a fine-grained physiological intent kind into the 3 discrete high-level watch intents.
    public static func matching(intentKind: PacingIntentKind) -> WatchRunIntent {
        switch intentKind {
        case .recovery:
            return .recovery
        case .tempo, .progression, .intervals:
            return .pushPerformance
        case .steady, .easyAerobic:
            return .adaptiveBase
        }
    }

    public var subtitle: String {
        switch self {
        case .adaptiveBase:
            return "Balanced aerobic run"
        case .pushPerformance:
            return "Find my ceiling today"
        case .recovery:
            return "Keep me honest and easy"
        }
    }

    public var pacingIntentKind: PacingIntentKind {
        switch self {
        case .adaptiveBase:
            return .steady
        case .pushPerformance:
            return .tempo
        case .recovery:
            return .recovery
        }
    }
}

// MARK: - Watch Voice Delivery Target

/// Destination target for synthesized pacing audio cues initiated on Apple Watch.
public enum WatchVoiceDeliveryTarget: String, Sendable, Equatable {
    case watchLocal
    case companionRelayWithLocalFallback

    /// Resolves whether a voice cue should speak directly through Apple Watch audio hardware
    /// or be routed through the paired iPhone companion session (e.g. runner's AirPods are connected to phone).
    public static func resolve(
        watchHasBluetoothHeadphoneRoute: Bool,
        isCompanionReachable: Bool
    ) -> WatchVoiceDeliveryTarget {
        if watchHasBluetoothHeadphoneRoute {
            return .watchLocal
        } else if isCompanionReachable {
            return .companionRelayWithLocalFallback
        } else {
            return .watchLocal
        }
    }
}
