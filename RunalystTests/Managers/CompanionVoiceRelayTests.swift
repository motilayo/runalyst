import AVFoundation
@testable import Runalyst
import XCTest

private final class MockAudioSession: AudioSessionControlling {
    struct SetCategoryCall: Equatable {
        let category: AVAudioSession.Category
        let mode: AVAudioSession.Mode
        let options: AVAudioSession.CategoryOptions
    }

    struct SetActiveCall: Equatable {
        let active: Bool
        let options: AVAudioSession.SetActiveOptions
    }

    var stubbedOutputPorts: [AudioRoutePortInfo] = []
    var setCategoryError: Error?
    var setActiveTrueError: Error?
    var deactivationErrors: [Error] = []

    private(set) var operationOrder: [String] = []
    private(set) var setCategoryCalls: [SetCategoryCall] = []
    private(set) var setActiveCalls: [SetActiveCall] = []
    private(set) var deactivationAttemptCount = 0

    var outputPorts: [AudioRoutePortInfo] {
        operationOrder.append("outputPorts")
        return stubbedOutputPorts
    }

    func setCategory(
        _ category: AVAudioSession.Category,
        mode: AVAudioSession.Mode,
        options: AVAudioSession.CategoryOptions
    ) throws {
        operationOrder.append("setCategory")
        setCategoryCalls.append(SetCategoryCall(category: category, mode: mode, options: options))
        if let setCategoryError {
            throw setCategoryError
        }
    }

    func setActive(_ active: Bool, options: AVAudioSession.SetActiveOptions) throws {
        operationOrder.append("setActive(\(active))")
        setActiveCalls.append(SetActiveCall(active: active, options: options))

        if active {
            if let setActiveTrueError {
                throw setActiveTrueError
            }
        } else {
            deactivationAttemptCount += 1
            if !deactivationErrors.isEmpty {
                throw deactivationErrors.removeFirst()
            }
        }
    }
}

private final class MockSpeechSynthesizer: SpeechSynthesizing {
    var isSpeaking = false
    var usesApplicationAudioSession = false
    weak var delegate: AVSpeechSynthesizerDelegate?

    var emitDidCancelOnStop = false
    private(set) var spokenUtterances: [AVSpeechUtterance] = []
    private(set) var stopSpeakingCallCount = 0
    private let dummySynthesizer = AVSpeechSynthesizer()

    func speak(_ utterance: AVSpeechUtterance) {
        spokenUtterances.append(utterance)
        isSpeaking = true
    }

    @discardableResult
    func stopSpeaking(at boundary: AVSpeechBoundary) -> Bool {
        stopSpeakingCallCount += 1
        let previousUtterance = spokenUtterances.last
        isSpeaking = false
        if emitDidCancelOnStop, let previousUtterance {
            delegate?.speechSynthesizer?(dummySynthesizer, didCancel: previousUtterance)
        }
        return true
    }

    func simulateFinish(_ utterance: AVSpeechUtterance, keepIsSpeakingFlag: Bool = false) {
        isSpeaking = keepIsSpeakingFlag
        delegate?.speechSynthesizer?(dummySynthesizer, didFinish: utterance)
    }

    func simulateCancel(_ utterance: AVSpeechUtterance, keepIsSpeakingFlag: Bool = false) {
        isSpeaking = keepIsSpeakingFlag
        delegate?.speechSynthesizer?(dummySynthesizer, didCancel: utterance)
    }
}

private actor SleepRecorder {
    private(set) var recordedNanoseconds: [UInt64] = []

    func record(_ nanoseconds: UInt64) {
        recordedNanoseconds.append(nanoseconds)
    }
}

@MainActor
final class CompanionVoiceRelayTests: XCTestCase {
    private func makeBusyError() -> NSError {
        NSError(
            domain: NSOSStatusErrorDomain,
            code: AVAudioSession.ErrorCode.isBusy.rawValue,
            userInfo: [NSLocalizedDescriptionKey: "Audio session is busy"]
        )
    }

    private func waitUntil(
        timeoutSeconds: TimeInterval = 2.0,
        condition: @MainActor () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while !condition() && Date() < deadline {
            await Task.yield()
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    func testNoHeadphoneRouteDoesNotTouchAudioSession() {
        let mockAudio = MockAudioSession()
        mockAudio.stubbedOutputPorts = [
            AudioRoutePortInfo(portType: .builtInSpeaker, portName: "Speaker")
        ]
        let mockSynth = MockSpeechSynthesizer()
        let relay = CompanionVoiceRelay(audioSession: mockAudio, speechSynthesizer: mockSynth)

        let spoken = relay.speakIfHeadphonesConnected(text: "Kilometer 1, 5:00.", language: "en-US")

        XCTAssertFalse(spoken)
        XCTAssertEqual(mockAudio.operationOrder, ["outputPorts"])
        XCTAssertTrue(mockAudio.setCategoryCalls.isEmpty)
        XCTAssertTrue(mockAudio.setActiveCalls.isEmpty)
        XCTAssertTrue(mockSynth.spokenUtterances.isEmpty)
        XCTAssertEqual(relay.pendingUtteranceCount, 0)
    }

    func testEmptyOutputPortsDoesNotTouchAudioSession() {
        let mockAudio = MockAudioSession()
        mockAudio.stubbedOutputPorts = []
        let mockSynth = MockSpeechSynthesizer()
        let relay = CompanionVoiceRelay(audioSession: mockAudio, speechSynthesizer: mockSynth)

        let spoken = relay.speakIfHeadphonesConnected(text: "Target 5:15.")

        XCTAssertFalse(spoken)
        XCTAssertEqual(mockAudio.operationOrder, ["outputPorts"])
        XCTAssertTrue(mockAudio.setCategoryCalls.isEmpty)
        XCTAssertTrue(mockAudio.setActiveCalls.isEmpty)
    }

    func testRouteCheckOccursBeforeSetCategoryAndSetActive() {
        let mockAudio = MockAudioSession()
        mockAudio.stubbedOutputPorts = [
            AudioRoutePortInfo(portType: .bluetoothA2DP, portName: "AirPods Pro")
        ]
        let mockSynth = MockSpeechSynthesizer()
        let relay = CompanionVoiceRelay(audioSession: mockAudio, speechSynthesizer: mockSynth)

        let spoken = relay.speakIfHeadphonesConnected(text: "Kilometer 1, 4:55.", language: "en-US")

        XCTAssertTrue(spoken)
        XCTAssertEqual(mockAudio.operationOrder, ["outputPorts", "setCategory", "setActive(true)"])
        XCTAssertEqual(
            mockAudio.setCategoryCalls,
            [
                MockAudioSession.SetCategoryCall(
                    category: .playback,
                    mode: .spokenAudio,
                    options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers]
                )
            ]
        )
        XCTAssertEqual(
            mockAudio.setActiveCalls,
            [MockAudioSession.SetActiveCall(active: true, options: [])]
        )
        XCTAssertEqual(relay.pendingUtteranceCount, 1)
    }

    func testNormalUnduckingOnCompletionIgnoresTransientIsSpeakingFlag() async {
        let mockAudio = MockAudioSession()
        mockAudio.stubbedOutputPorts = [
            AudioRoutePortInfo(portType: .bluetoothHFP, portName: "AirPods")
        ]
        let mockSynth = MockSpeechSynthesizer()
        let relay = CompanionVoiceRelay(audioSession: mockAudio, speechSynthesizer: mockSynth)

        XCTAssertTrue(relay.speakIfHeadphonesConnected(text: "Kilometer 2, 5:02.", language: "en-US"))
        guard let firstUtterance = mockSynth.spokenUtterances.first else {
            XCTFail("Expected spoken utterance")
            return
        }

        // Simulate AVSpeechSynthesizer.isSpeaking still transiently returning true during didFinish
        mockSynth.simulateFinish(firstUtterance, keepIsSpeakingFlag: true)

        await waitUntil { mockAudio.deactivationAttemptCount == 1 }

        XCTAssertEqual(relay.pendingUtteranceCount, 0)
        XCTAssertEqual(
            mockAudio.setActiveCalls,
            [
                MockAudioSession.SetActiveCall(active: true, options: []),
                MockAudioSession.SetActiveCall(active: false, options: .notifyOthersOnDeactivation)
            ]
        )
    }

    func testOverlappingUtterancesDoNotUnduckUntilFinalUtteranceCompletes() async {
        let mockAudio = MockAudioSession()
        mockAudio.stubbedOutputPorts = [
            AudioRoutePortInfo(portType: .bluetoothA2DP, portName: "AirPods")
        ]
        let mockSynth = MockSpeechSynthesizer()
        mockSynth.emitDidCancelOnStop = true
        let relay = CompanionVoiceRelay(audioSession: mockAudio, speechSynthesizer: mockSynth)

        XCTAssertTrue(relay.speakIfHeadphonesConnected(text: "Kilometer 1, 5:00.", language: "en-US"))
        XCTAssertEqual(relay.pendingUtteranceCount, 1)

        // Second cue arrives while first is still active
        XCTAssertTrue(relay.speakIfHeadphonesConnected(text: "Zone 1 Recovery.", language: "en-US"))
        XCTAssertEqual(mockSynth.stopSpeakingCallCount, 1)

        // Wait for async didCancel(first) task to execute
        await waitUntil { relay.pendingUtteranceCount == 1 }

        // Second utterance is still active, so audio session MUST NOT deactivate yet
        XCTAssertEqual(mockAudio.deactivationAttemptCount, 0)
        XCTAssertEqual(mockSynth.spokenUtterances.count, 2)

        guard let secondUtterance = mockSynth.spokenUtterances.last else {
            XCTFail("Expected second spoken utterance")
            return
        }
        mockSynth.simulateFinish(secondUtterance)

        await waitUntil { mockAudio.deactivationAttemptCount == 1 }

        XCTAssertEqual(relay.pendingUtteranceCount, 0)
        XCTAssertEqual(mockAudio.deactivationAttemptCount, 1)
        XCTAssertEqual(
            mockAudio.setActiveCalls.last,
            MockAudioSession.SetActiveCall(active: false, options: .notifyOthersOnDeactivation)
        )
    }

    func testBusyErrorRetriesUpToThreeTimesWith150msBackoffAndSucceeds() async {
        let mockAudio = MockAudioSession()
        mockAudio.stubbedOutputPorts = [
            AudioRoutePortInfo(portType: .headphones, portName: "Wired Headphones")
        ]
        mockAudio.deactivationErrors = [
            makeBusyError(),
            makeBusyError(),
            makeBusyError()
        ]
        let mockSynth = MockSpeechSynthesizer()
        let sleepRecorder = SleepRecorder()

        let relay = CompanionVoiceRelay(
            audioSession: mockAudio,
            speechSynthesizer: mockSynth,
            sleepHandler: { nanoseconds in
                await sleepRecorder.record(nanoseconds)
                try Task.checkCancellation()
            }
        )

        XCTAssertTrue(relay.speakIfHeadphonesConnected(text: "Kilometer 3, 4:58.", language: "en-US"))
        guard let utterance = mockSynth.spokenUtterances.first else {
            XCTFail("Expected spoken utterance")
            return
        }
        mockSynth.simulateFinish(utterance)

        await waitUntil { mockAudio.deactivationAttemptCount == 4 }

        let recordedSleeps = await sleepRecorder.recordedNanoseconds
        XCTAssertEqual(mockAudio.deactivationAttemptCount, 4)
        XCTAssertEqual(recordedSleeps, [150_000_000, 150_000_000, 150_000_000])
        XCTAssertEqual(relay.pendingUtteranceCount, 0)
    }

    func testBusyErrorStopsAfterThreeRetriesWhenAllAttemptsFail() async {
        let mockAudio = MockAudioSession()
        mockAudio.stubbedOutputPorts = [
            AudioRoutePortInfo(portType: .bluetoothLE, portName: "AirPods")
        ]
        mockAudio.deactivationErrors = [
            makeBusyError(),
            makeBusyError(),
            makeBusyError(),
            makeBusyError(),
            makeBusyError()
        ]
        let mockSynth = MockSpeechSynthesizer()
        let sleepRecorder = SleepRecorder()

        let relay = CompanionVoiceRelay(
            audioSession: mockAudio,
            speechSynthesizer: mockSynth,
            sleepHandler: { nanoseconds in
                await sleepRecorder.record(nanoseconds)
                try Task.checkCancellation()
            }
        )

        XCTAssertTrue(relay.speakIfHeadphonesConnected(text: "Kilometer 4, 5:01.", language: "en-US"))
        guard let utterance = mockSynth.spokenUtterances.first else {
            XCTFail("Expected spoken utterance")
            return
        }
        mockSynth.simulateCancel(utterance)

        await waitUntil { mockAudio.deactivationAttemptCount == 4 }
        // Give any extra erroneous retry a chance to run if the loop weren't bounded
        try? await Task.sleep(nanoseconds: 20_000_000)

        let recordedSleeps = await sleepRecorder.recordedNanoseconds
        XCTAssertEqual(mockAudio.deactivationAttemptCount, 4)
        XCTAssertEqual(recordedSleeps, [150_000_000, 150_000_000, 150_000_000])
    }

    func testNewUtteranceCancelsPendingDeactivationRetry() async {
        let mockAudio = MockAudioSession()
        mockAudio.stubbedOutputPorts = [
            AudioRoutePortInfo(portType: .bluetoothA2DP, portName: "AirPods")
        ]
        mockAudio.deactivationErrors = [makeBusyError()]
        let mockSynth = MockSpeechSynthesizer()

        let relay = CompanionVoiceRelay(
            audioSession: mockAudio,
            speechSynthesizer: mockSynth,
            sleepHandler: { _ in
                try await Task.sleep(nanoseconds: 100_000_000)
            }
        )

        XCTAssertTrue(relay.speakIfHeadphonesConnected(text: "First cue.", language: "en-US"))
        guard let first = mockSynth.spokenUtterances.first else {
            XCTFail("Expected first utterance")
            return
        }
        mockSynth.simulateFinish(first)

        // Wait for the initial deactivation attempt to throw busy and enter backoff sleep
        await waitUntil { mockAudio.deactivationAttemptCount == 1 }

        // Start a new cue while backoff sleep is pending; retry must be cancelled
        XCTAssertTrue(relay.speakIfHeadphonesConnected(text: "Second cue.", language: "en-US"))

        try? await Task.sleep(nanoseconds: 130_000_000)
        // Stale retry MUST NOT have run during the second cue
        XCTAssertEqual(mockAudio.deactivationAttemptCount, 1)
        XCTAssertEqual(relay.pendingUtteranceCount, 1)

        guard let second = mockSynth.spokenUtterances.last else {
            XCTFail("Expected second utterance")
            return
        }
        mockSynth.simulateFinish(second)
        await waitUntil { mockAudio.deactivationAttemptCount == 2 }

        XCTAssertEqual(mockAudio.deactivationAttemptCount, 2)
        XCTAssertEqual(relay.pendingUtteranceCount, 0)
    }
}
