import AVFoundation
import Foundation
import OSLog

private let logger = Logger(subsystem: "com.runalyst.app", category: "CompanionVoiceRelay")

struct AudioRoutePortInfo: Sendable, Equatable {
    let portType: AVAudioSession.Port
    let portName: String
}

protocol AudioSessionControlling {
    var outputPorts: [AudioRoutePortInfo] { get }
    func setCategory(
        _ category: AVAudioSession.Category,
        mode: AVAudioSession.Mode,
        options: AVAudioSession.CategoryOptions
    ) throws
    func setActive(_ active: Bool, options: AVAudioSession.SetActiveOptions) throws
}

extension AVAudioSession: AudioSessionControlling {
    var outputPorts: [AudioRoutePortInfo] {
        currentRoute.outputs.map {
            AudioRoutePortInfo(portType: $0.portType, portName: $0.portName)
        }
    }
}

protocol SpeechSynthesizing: AnyObject {
    var isSpeaking: Bool { get }
    var usesApplicationAudioSession: Bool { get set }
    var delegate: AVSpeechSynthesizerDelegate? { get set }
    func speak(_ utterance: AVSpeechUtterance)
    @discardableResult
    func stopSpeaking(at boundary: AVSpeechBoundary) -> Bool
}

extension AVSpeechSynthesizer: SpeechSynthesizing {}

/// Companion AirPods Voice Relay service for synthesizing speech on iOS when headphones are connected.
///
/// Designed to receive real-time coaching cues relayed from Apple Watch and speak them into
/// connected headphones (e.g. AirPods) without blasting audio out of the phone speaker.
@MainActor
public final class CompanionVoiceRelay: NSObject, AVSpeechSynthesizerDelegate {
    public static let shared = CompanionVoiceRelay()

    private static let headphonePorts: Set<AVAudioSession.Port> = [
        .bluetoothA2DP,
        .bluetoothHFP,
        .bluetoothLE,
        .headphones
    ]

    private let speechSynthesizer: any SpeechSynthesizing
    private let audioSession: any AudioSessionControlling
    private let maxDeactivationRetries: Int
    private let retryBackoffNanoseconds: UInt64
    private let sleepHandler: @Sendable (UInt64) async throws -> Void

    private var pendingUtterances: [UUID: AVSpeechUtterance] = [:]
    private var utteranceIDsByObjectID: [ObjectIdentifier: UUID] = [:]
    private var deactivationTask: Task<Void, Never>?

    var pendingUtteranceCount: Int {
        pendingUtterances.count
    }

    override private convenience init() {
        self.init(
            audioSession: AVAudioSession.sharedInstance(),
            speechSynthesizer: AVSpeechSynthesizer()
        )
    }

    init(
        audioSession: any AudioSessionControlling,
        speechSynthesizer: any SpeechSynthesizing,
        maxDeactivationRetries: Int = 3,
        retryBackoffNanoseconds: UInt64 = 150_000_000,
        sleepHandler: @escaping @Sendable (UInt64) async throws -> Void = { nanoseconds in
            try await Task.sleep(nanoseconds: nanoseconds)
        }
    ) {
        self.audioSession = audioSession
        self.speechSynthesizer = speechSynthesizer
        self.maxDeactivationRetries = maxDeactivationRetries
        self.retryBackoffNanoseconds = retryBackoffNanoseconds
        self.sleepHandler = sleepHandler
        super.init()
        self.speechSynthesizer.delegate = self
        self.speechSynthesizer.usesApplicationAudioSession = true
    }

    /// Speaks the given text if headphones are connected to the iOS device.
    ///
    /// - Parameters:
    ///   - text: The voice cue text to speak.
    ///   - language: The BCP 47 language code for speech synthesis (defaults to system language or "en-US").
    /// - Returns: `true` if headphones were connected and speech was initiated, `false` otherwise.
    @discardableResult
    public func speakIfHeadphonesConnected(text: String, language: String? = nil) -> Bool {
        let ports = audioSession.outputPorts
        let hasHeadphones = ports.contains { Self.headphonePorts.contains($0.portType) }
        logger.debug(
            "hasHeadphones check: result=\(hasHeadphones), outputPorts=\(ports.map(\.portName).joined(separator: ", "))"
        )

        guard hasHeadphones else {
            logger.debug("speakIfHeadphonesConnected decision: cancelled because no headphones connected")
            return false
        }

        deactivationTask?.cancel()
        deactivationTask = nil

        do {
            try audioSession.setCategory(
                .playback,
                mode: .spokenAudio,
                options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers]
            )
            logger.debug("AVAudioSession setCategory succeeded: .playback, mode: .spokenAudio")
        } catch {
            logger.error("AVAudioSession setCategory failed: \(error.localizedDescription)")
            return false
        }

        do {
            try audioSession.setActive(true, options: [])
            logger.debug("AVAudioSession setActive(true) succeeded")
        } catch {
            logger.error("AVAudioSession setActive(true) failed: \(error.localizedDescription)")
            return false
        }

        let utterance = AVSpeechUtterance(string: text)
        let resolvedLanguage = language ?? Locale.current.language.languageCode?.identifier ?? "en-US"
        utterance.voice = AVSpeechSynthesisVoice(language: resolvedLanguage)

        let utteranceID = UUID()
        let objectID = ObjectIdentifier(utterance)
        pendingUtterances[utteranceID] = utterance
        utteranceIDsByObjectID[objectID] = utteranceID

        if speechSynthesizer.isSpeaking {
            speechSynthesizer.stopSpeaking(at: .immediate)
        }

        speechSynthesizer.speak(utterance)
        logger.debug(
            "speakIfHeadphonesConnected decision: speaking utterance '\(text)' with language=\(resolvedLanguage), id=\(utteranceID.uuidString), pending=\(self.pendingUtterances.count)"
        )
        return true
    }

    // MARK: - AVSpeechSynthesizerDelegate

    nonisolated public func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didFinish utterance: AVSpeechUtterance
    ) {
        let objectID = ObjectIdentifier(utterance)
        logger.debug("speechSynthesizer didFinish utterance -> handleUtteranceCompleted")
        Task { @MainActor [weak self] in
            self?.handleUtteranceCompleted(for: objectID)
        }
    }

    nonisolated public func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didCancel utterance: AVSpeechUtterance
    ) {
        let objectID = ObjectIdentifier(utterance)
        logger.debug("speechSynthesizer didCancel utterance -> handleUtteranceCompleted")
        Task { @MainActor [weak self] in
            self?.handleUtteranceCompleted(for: objectID)
        }
    }

    private func handleUtteranceCompleted(for objectID: ObjectIdentifier) {
        guard let utteranceID = utteranceIDsByObjectID.removeValue(forKey: objectID) else {
            logger.debug("handleUtteranceCompleted: ignoring unknown or already-completed utterance")
            return
        }
        pendingUtterances.removeValue(forKey: utteranceID)
        logger.debug(
            "handleUtteranceCompleted: completed id=\(utteranceID.uuidString), remainingPending=\(self.pendingUtterances.count)"
        )

        guard pendingUtterances.isEmpty else {
            return
        }
        scheduleDeactivation()
    }

    private func scheduleDeactivation() {
        deactivationTask?.cancel()
        deactivationTask = Task { @MainActor [weak self] in
            await self?.deactivateAudioSession()
        }
    }

    private func deactivateAudioSession() async {
        for attempt in 0...maxDeactivationRetries {
            guard !Task.isCancelled, pendingUtterances.isEmpty else {
                return
            }

            do {
                try audioSession.setActive(false, options: .notifyOthersOnDeactivation)
                guard !Task.isCancelled else { return }
                logger.debug("AVAudioSession setActive(false) succeeded on attempt \(attempt)")
                deactivationTask = nil
                return
            } catch {
                guard !Task.isCancelled else { return }
                let isBusy = Self.isAudioSessionBusyError(error)
                if attempt < maxDeactivationRetries {
                    logger.warning(
                        "AVAudioSession setActive(false) failed on attempt \(attempt) (isBusy=\(isBusy)); retrying in 150ms: \(error.localizedDescription)"
                    )
                    do {
                        try await sleepHandler(retryBackoffNanoseconds)
                    } catch {
                        return
                    }
                } else {
                    logger.error(
                        "AVAudioSession setActive(false) failed permanently after \(attempt + 1) attempts (isBusy=\(isBusy)): \(error.localizedDescription)"
                    )
                    deactivationTask = nil
                    return
                }
            }
        }
    }

    nonisolated private static func isAudioSessionBusyError(_ error: Error) -> Bool {
        let nsError = error as NSError
        return nsError.code == AVAudioSession.ErrorCode.isBusy.rawValue
    }
}
