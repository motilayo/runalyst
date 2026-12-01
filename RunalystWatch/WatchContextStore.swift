import Foundation
import Observation
import OSLog
import RunalystCore
import WatchConnectivity

private let logger = Logger(subsystem: "com.runalyst.app", category: "WatchContextStore")

// MARK: - Watch Context Store

/// Manages cached athlete calibration context received from iPhone via WatchConnectivity.
@MainActor
@Observable
public final class WatchContextStore: NSObject, WCSessionDelegate {
    public static let shared = WatchContextStore()

    private let userDefaultsKey = "cachedWatchPacingContext"
    private let localCompletedDayKey = "localCompletedDayString"
    private let localCompletedSummaryKey = "localCompletedSummaryLabel"
    public private(set) var cachedContext: WatchPacingContext?
    public private(set) var localCompletedDayString: String?
    public private(set) var localCompletedSummaryLabel: String?
    private var lastBroadcastUptime: TimeInterval = 0
    #if DEBUG
    private var lastCompletedLiveSnapshotData: Data?
    #endif

    /// Synchronized preferred pacing location from iOS app context, defaulting to outdoor if unspecified.
    public var preferredLocation: PacingLocation {
        if cachedContext?.isIndoorPreferred == true {
            return .indoor
        } else {
            return .outdoor
        }
    }

    override private init() {
        super.init()
        reloadPersistedContext()
        activateSession()
    }

    private func activateSession() {
        guard ProcessInfo.processInfo.environment["RUNALYST_PREVIEW_SCREEN"] == nil else { return }
        if WCSession.isSupported() {
            let session = WCSession.default
            session.delegate = self
            session.activate()
        }
    }

    // MARK: - Persistence

    public func reloadPersistedContext() {
        self.localCompletedDayString = UserDefaults.standard.string(forKey: localCompletedDayKey)
        self.localCompletedSummaryLabel = UserDefaults.standard.string(forKey: localCompletedSummaryKey)

        guard let data = UserDefaults.standard.data(forKey: userDefaultsKey) else {
            self.cachedContext = nil
            return
        }
        do {
            let context = try JSONDecoder().decode(WatchPacingContext.self, from: data)
            if context.isSupportedSchema {
                self.cachedContext = context
            }
        } catch {
            // Invalid data format; discard safely
        }
    }

    /// Records local Watch workout completion for the given calendar day string and summary label.
    public func markCompletedToday(dayString: String, summary: String?) {
        UserDefaults.standard.set(dayString, forKey: localCompletedDayKey)
        if let summary, !summary.isEmpty {
            UserDefaults.standard.set(summary, forKey: localCompletedSummaryKey)
            self.localCompletedSummaryLabel = summary
        } else {
            UserDefaults.standard.removeObject(forKey: localCompletedSummaryKey)
            self.localCompletedSummaryLabel = nil
        }
        self.localCompletedDayString = dayString
    }

    private func persistContext(_ context: WatchPacingContext) {
        guard context.isSupportedSchema else { return }
        if let useMetric = context.useMetricSystem {
            UserDefaults.standard.set(useMetric, forKey: "useMetricSystem")
        }
        if let voice = context.watchVoiceCuesEnabled {
            UserDefaults.standard.set(voice, forKey: "watchVoiceCuesEnabled")
        }
        do {
            let data = try JSONEncoder().encode(context)
            UserDefaults.standard.set(data, forKey: userDefaultsKey)
            self.cachedContext = context
        } catch {
            // Encoding failed
        }
    }

    // MARK: - Session Resolution

    /// Resolves the workout session configuration given today's date, running intent, and optional pace override.
    public func resolveSession(
        runIntent: WatchRunIntent? = nil,
        selectedPace: Int? = nil,
        fallbackAge: Int? = nil,
        isExplicitOverride: Bool = false
    ) -> WatchResolvedSessionConfig {
        let currentDay = todayDayString()
        let resolved = AthleteCalibrationCore.resolveWatchSession(
            cachedContext: cachedContext,
            currentDayString: currentDay,
            selectedTargetPaceSecondsPerKm: selectedPace,
            fallbackAge: fallbackAge,
            localCompletedDayString: localCompletedDayString,
            localCompletedSummaryLabel: localCompletedSummaryLabel
        ).applying(
            runIntent: runIntent,
            selectedPace: selectedPace,
            isExplicitOverride: isExplicitOverride
        )
        logger.debug("resolveSession: validForDay=\(resolved.intent.validForDay), targetCadenceSPM=\(resolved.intent.targetCadenceSPM?.description ?? "nil"), targetPaceSecondsPerKm=\(resolved.intent.targetPaceSecondsPerKm?.description ?? "nil"), prescribedDrillTitle=\(resolved.prescribedDrillTitle ?? "nil"), isIndoorPreferred=\(resolved.isIndoorPreferred), isTodayCompleted=\(resolved.isTodayCompleted)")
        return resolved
    }

    /// Returns today's ISO-8601 calendar day string (`yyyy-MM-dd`, `en_US_POSIX`) using `AthleteCalibrationCore`.
    public func currentDayString() -> String {
        todayDayString()
    }

    private func todayDayString() -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return AthleteCalibrationCore.formatDayString(date: Date(), calendar: calendar)
    }

    // MARK: - Remote Context & Live Snapshot Streaming

    /// Proactively requests the freshest pacing context and calibration profile from iPhone if reachable.
    public func requestLatestContextIfNeeded() {
        guard ProcessInfo.processInfo.environment["RUNALYST_PREVIEW_SCREEN"] == nil else { return }
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated && session.isReachable else { return }

        Self.sendContextSyncMessage(to: session) { data in
            Task { @MainActor in
                self.processContextData(data)
            }
        }
    }

    nonisolated private static func sendContextSyncMessage(
        to session: WCSession,
        onData: @escaping @Sendable (Data) -> Void
    ) {
        session.sendMessage(
            ["remoteCommand": WatchRemoteCommand.requestContextSync.rawValue],
            replyHandler: { reply in
                guard let data = reply["pacingContext"] as? Data else { return }
                onData(data)
            },
            errorHandler: nil
        )
    }

    /// Publishes a live run snapshot to the paired iPhone via WatchConnectivity.
    public func publishLiveSnapshot(_ snapshot: WatchLiveRunSnapshot, forceImmediate: Bool = false) {
        let now = ProcessInfo.processInfo.systemUptime
        if !forceImmediate && (now - lastBroadcastUptime) < 2.0 {
            return
        }
        lastBroadcastUptime = now

        do {
            let data = try JSONEncoder().encode(snapshot)
            #if DEBUG
            if snapshot.phase == .completed {
                lastCompletedLiveSnapshotData = data
            }
            #endif
            guard WCSession.isSupported() else { return }
            let session = WCSession.default
            guard session.activationState == .activated else { return }

            try? session.updateApplicationContext(["watchLiveSnapshot": data])

            if session.isReachable {
                session.sendMessage(["watchLiveSnapshot": data], replyHandler: nil, errorHandler: nil)
            }

            if snapshot.phase == .completed {
                _ = session.transferUserInfo(["watchLiveSnapshot": data])
            }
        } catch {
            // Encoding failed safely
        }
    }

    #if DEBUG
    private var windTunnelTransferAcked: Bool = false

    /// Clears persisted Watch context and completion markers before a Wind Tunnel scenario starts.
    public func clearCachedContextForWindTunnel() {
        cachedContext = nil
        localCompletedDayString = nil
        localCompletedSummaryLabel = nil
        lastCompletedLiveSnapshotData = nil
        windTunnelTransferAcked = false
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: userDefaultsKey)
        defaults.removeObject(forKey: localCompletedDayKey)
        defaults.removeObject(forKey: localCompletedSummaryKey)
        if WCSession.isSupported(), WCSession.default.activationState == .activated {
            try? WCSession.default.updateApplicationContext([:])
        }
    }

    /// Transfers a completed Wind Tunnel workout DTO to iPhone over `WCSession` for real ingestion testing.
    public func transferWindTunnelCompletedWorkout(_ dto: WindTunnelCompletedWorkoutDTO) {
        guard let data = try? JSONEncoder().encode(dto) else { return }
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }

        windTunnelTransferAcked = false
        var contextPayload: [String: Any] = ["windTunnelCompletedWorkout": data]
        if let lastCompleted = lastCompletedLiveSnapshotData,
           lastCompleted.count + data.count < 60_000 {
            contextPayload["watchLiveSnapshot"] = lastCompleted
        }
        try? session.updateApplicationContext(contextPayload)
        _ = session.transferUserInfo(["windTunnelCompletedWorkout": data])
        logger.info("WatchContextStore: queued Wind Tunnel DTO (\(data.count) bytes, reachable=\(session.isReachable))")

        Task { @MainActor [weak self] in
            for attempt in 0..<30 {
                if self?.windTunnelTransferAcked == true { return }
                let liveSession = WCSession.default
                if liveSession.isReachable {
                    Self.sendWindTunnelWorkoutMessage(
                        to: liveSession,
                        data: data
                    ) { [weak self] ack in
                        Task { @MainActor in
                            if ack {
                                self?.windTunnelTransferAcked = true
                            }
                        }
                    }
                }
                if attempt < 29 {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                }
            }
        }
    }

    nonisolated private static func sendWindTunnelWorkoutMessage(
        to session: WCSession,
        data: Data,
        onAck: @escaping @Sendable (Bool) -> Void
    ) {
        session.sendMessage(
            ["windTunnelCompletedWorkout": data],
            replyHandler: { reply in
                let ok = (reply["windTunnelAck"] as? Bool) ?? true
                onAck(ok)
            },
            errorHandler: { _ in
                onAck(false)
            }
        )
    }
    #endif

    private func processContextData(_ data: Data) {
        // Explicitly reject unsupported schemaVersion > current, preserving existing cached context
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let version = json["schemaVersion"] as? Int,
           version > WatchPacingContext.currentSchemaVersion {
            return
        }

        do {
            let context = try JSONDecoder().decode(WatchPacingContext.self, from: data)
            guard context.isSupportedSchema else { return }

            let sessionState = WorkoutManager.shared.sessionState
            let isWorkoutActive = sessionState == .running
                || sessionState == .paused
                || WorkoutManager.shared.hasActiveSession

            if isWorkoutActive {
                let activeDay = WorkoutManager.shared.activeSessionDay ?? todayDayString()
                guard context.intent.validForDay == activeDay else {
                    logger.debug("processContextData: ignoring context for different validForDay=\(context.intent.validForDay) while workout is active on \(activeDay)")
                    return
                }

                self.persistContext(context)
                if let sessionPlan = context.intent.sessionPlan, !sessionPlan.segments.isEmpty {
                    let incomingIntent = context.intent
                    Task { @MainActor in
                        await WorkoutManager.shared.attachSessionPlan(sessionPlan, intent: incomingIntent)
                    }
                }
            } else {
                self.persistContext(context)
            }
        } catch {
            // Ignore malformed or unsupported payload
        }
    }
}

// MARK: - WCSessionDelegate

extension WatchContextStore {
    nonisolated public func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: (any Error)?
    ) {
        let contextData = session.receivedApplicationContext["pacingContext"] as? Data
        let isReachable = session.isReachable
        let isActivated = (activationState == .activated)
        Task { @MainActor in
            if let contextData {
                self.processContextData(contextData)
            }
            if isActivated && isReachable {
                self.requestLatestContextIfNeeded()
            }
        }
    }

    nonisolated public func session(
        _ session: WCSession,
        didReceiveApplicationContext applicationContext: [String: Any]
    ) {
        let contextData = applicationContext["pacingContext"] as? Data
        if let contextData {
            Task { @MainActor in
                self.processContextData(contextData)
            }
        }
    }

    nonisolated public func session(
        _ session: WCSession,
        didReceiveUserInfo userInfo: [String: Any] = [:]
    ) {
        let contextData = userInfo["pacingContext"] as? Data
        if let contextData {
            Task { @MainActor in
                self.processContextData(contextData)
            }
        }
    }

    nonisolated public func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any]
    ) {
        let contextData = message["pacingContext"] as? Data
        let remoteCommand = message["remoteCommand"] as? String
        Task { @MainActor in
            if let contextData {
                self.processContextData(contextData)
            }
            if let remoteCommand {
                WorkoutManager.shared.handleRemoteCommand(remoteCommand)
            }
        }
    }

    nonisolated public func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        let contextData = message["pacingContext"] as? Data
        let remoteCommand = message["remoteCommand"] as? String
        replyHandler(["status": "acknowledged"])
        Task { @MainActor in
            if let contextData {
                self.processContextData(contextData)
            }
            if let remoteCommand {
                WorkoutManager.shared.handleRemoteCommand(remoteCommand)
            }
        }
    }

    nonisolated public func sessionReachabilityDidChange(_ session: WCSession) {
        let isReachable = session.isReachable
        let isActivated = (session.activationState == .activated)
        Task { @MainActor in
            if isActivated && isReachable {
                self.requestLatestContextIfNeeded()
            }
        }
    }
}

// MARK: - WatchResolvedSessionConfig Extension

extension WatchResolvedSessionConfig {
    /// Convenience property mirroring `isIndoorPreferred`.
    public var isIndoor: Bool {
        isIndoorPreferred
    }
}
