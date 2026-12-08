import Foundation
import Testing
@testable import RunalystCore

@Suite("SessionDirectivePresentation Coherence Tests")
struct SessionDirectivePresentationTests {

    // MARK: - Canonical Headline & Fallback Body

    @Test("Canonical headlines map deterministically across all intents")
    func canonicalHeadlinesByIntent() {
        let rest = SessionDirectivePresentation(intent: .fullRest, sessionTitle: "Rest & Mobility")
        let flush = SessionDirectivePresentation(intent: .recoveryFlush, sessionTitle: "Recovery Jog")
        let train = SessionDirectivePresentation(intent: .train, sessionTitle: "  Threshold Surges  ")
        let emptyTrain = SessionDirectivePresentation(intent: .train, sessionTitle: "   ")

        #expect(rest.canonicalHeadline == "Full Rest Day")
        #expect(flush.canonicalHeadline == "Active Recovery")
        #expect(train.canonicalHeadline == "Threshold Surges")
        #expect(emptyTrain.canonicalHeadline == "Ready to Train")
    }

    @Test("Fallback body uses trimmed groundedRationale when present and intent fallback when empty")
    func fallbackBodyBehavior() {
        let withRationale = SessionDirectivePresentation(
            intent: .train,
            sessionTitle: "Threshold Surges",
            groundedRationale: "  Your aerobic efficiency is stable; push controlled threshold reps today.  "
        )
        #expect(withRationale.fallbackBody == "Your aerobic efficiency is stable; push controlled threshold reps today.")

        let emptyRest = SessionDirectivePresentation(intent: .fullRest, sessionTitle: "Rest")
        let emptyFlush = SessionDirectivePresentation(intent: .recoveryFlush, sessionTitle: "Flush")
        let emptyTrain = SessionDirectivePresentation(intent: .train, sessionTitle: "Tempo Run")

        #expect(emptyRest.fallbackBody.lowercased().contains("rest"))
        #expect(emptyFlush.fallbackBody.lowercased().contains("recovery"))
        #expect(emptyTrain.fallbackBody.lowercased().contains("session"))
    }

    // MARK: - Cache Token Invalidation

    @Test("directiveCacheToken mutates whenever intent, title, duration, pace, or HR cap changes")
    func directiveCacheTokenSensitivity() {
        let base = SessionDirectivePresentation(
            intent: .train,
            sessionTitle: "Threshold Surges",
            durationBand: "35–45 Min",
            paceBand: "4:35–4:50/km",
            hrCap: "168 BPM"
        )
        let sameWithWhitespace = SessionDirectivePresentation(
            intent: .train,
            sessionTitle: " Threshold Surges ",
            durationBand: "35–45 Min ",
            paceBand: " 4:35–4:50/km",
            hrCap: "168 BPM"
        )
        #expect(base.directiveCacheToken == sameWithWhitespace.directiveCacheToken)

        let changedIntent = SessionDirectivePresentation(
            intent: .fullRest,
            sessionTitle: "Threshold Surges",
            durationBand: "35–45 Min",
            paceBand: "4:35–4:50/km",
            hrCap: "168 BPM"
        )
        let changedTitle = SessionDirectivePresentation(
            intent: .train,
            sessionTitle: "Easy Aerobic Run",
            durationBand: "35–45 Min",
            paceBand: "4:35–4:50/km",
            hrCap: "168 BPM"
        )
        let changedDuration = SessionDirectivePresentation(
            intent: .train,
            sessionTitle: "Threshold Surges",
            durationBand: "25–35 Min",
            paceBand: "4:35–4:50/km",
            hrCap: "168 BPM"
        )
        let changedPace = SessionDirectivePresentation(
            intent: .train,
            sessionTitle: "Threshold Surges",
            durationBand: "35–45 Min",
            paceBand: "7:22–7:46/mi",
            hrCap: "168 BPM"
        )
        let changedHR = SessionDirectivePresentation(
            intent: .train,
            sessionTitle: "Threshold Surges",
            durationBand: "35–45 Min",
            paceBand: "4:35–4:50/km",
            hrCap: "162 BPM"
        )

        #expect(base.directiveCacheToken != changedIntent.directiveCacheToken)
        #expect(base.directiveCacheToken != changedTitle.directiveCacheToken)
        #expect(base.directiveCacheToken != changedDuration.directiveCacheToken)
        #expect(base.directiveCacheToken != changedPace.directiveCacheToken)
        #expect(base.directiveCacheToken != changedHR.directiveCacheToken)
    }

    // MARK: - Screenshot Regression

    @Test("Exact screenshot contradiction reconciles Threshold Surges cleanly")
    func screenshotContradictionRegression() {
        let presentation = SessionDirectivePresentation(
            intent: .train,
            sessionTitle: "Threshold Surges",
            durationBand: "35–45 Min",
            paceBand: "4:40–4:55/km",
            hrCap: "168 BPM",
            groundedRationale: "Your readiness is productive. Execute controlled threshold surges inside your pace band."
        )

        let staleHeadline = "Building Aerobic Base"
        let staleBody = "Rest completely to clear fatigue and prepare for threshold surges. Focus on steady breathing and hydration today."

        #expect(presentation.reconcileHeadline(staleHeadline) == "Threshold Surges")
        #expect(presentation.reconcileBody(staleBody) == presentation.fallbackBody)
    }

    // MARK: - Adversarial Matrix: .train

    @Test("Train intent rejects rest and mismatched base headlines while allowing aligned copy")
    func trainIntentMatrix() {
        let surges = SessionDirectivePresentation(
            intent: .train,
            sessionTitle: "Threshold Surges",
            groundedRationale: "Controlled threshold reps today."
        )

        let rejectedHeadlines = [
            "",
            "   ",
            "Full Rest Day",
            "Active Recovery Needed",
            "Take It Easy Today",
            "Building Aerobic Base",
            "Aerobic Base Focus",
            "Scheduled Deload"
        ]
        for candidate in rejectedHeadlines {
            #expect(surges.reconcileHeadline(candidate) == "Threshold Surges")
        }

        #expect(surges.reconcileHeadline("Controlled Threshold Surges") == "Controlled Threshold Surges")

        let easyBase = SessionDirectivePresentation(
            intent: .train,
            sessionTitle: "Easy Aerobic Base",
            groundedRationale: "Relaxed Zone 2 volume."
        )
        #expect(easyBase.reconcileHeadline("Building Aerobic Base") == "Building Aerobic Base")

        let rejectedBodies = [
            "",
            "   ",
            "Take a rest day and stay off your feet.",
            "Zero running today so your legs absorb recent work.",
            "Skip running today and focus on sleep."
        ]
        for candidate in rejectedBodies {
            #expect(surges.reconcileBody(candidate) == surges.fallbackBody)
        }

        let validBody = "Hold smooth cadence during each threshold surge and take easy jog rest between reps."
        #expect(surges.reconcileBody(validBody) == validBody)
    }

    // MARK: - Adversarial Matrix: .fullRest

    @Test("Full rest intent rejects active workout copy while preserving future-prep rest rationale")
    func fullRestIntentMatrix() {
        let rest = SessionDirectivePresentation(
            intent: .fullRest,
            sessionTitle: "Rest & Mobility",
            groundedRationale: "Complete rest today clears acute strain."
        )

        let rejectedHeadlines = [
            "",
            "   ",
            "Building Aerobic Base",
            "Threshold Surges",
            "Tempo Run",
            "Active Recovery Flush",
            "Easy Run",
            "Steady Momentum"
        ]
        for candidate in rejectedHeadlines {
            #expect(rest.reconcileHeadline(candidate) == "Full Rest Day")
        }

        #expect(rest.reconcileHeadline("Rest & Reset") == "Rest & Reset")
        #expect(rest.reconcileHeadline("Scheduled Day Off") == "Scheduled Day Off")
        #expect(rest.reconcileHeadline("Recovery Deload") == "Recovery Deload")

        let rejectedBodies = [
            "",
            "Lacing up for a 30-minute tempo run today will build strength.",
            "Run for 20 minutes at an easy effort to keep momentum.",
            "Hit your pace band and stay in Zone 2 today.",
            "Tackle intervals today while legs feel fresh."
        ]
        for candidate in rejectedBodies {
            #expect(rest.reconcileBody(candidate) == rest.fallbackBody)
        }

        let futurePrepRestBody = "Rest completely to clear fatigue and prepare for threshold surges later this week."
        #expect(rest.reconcileBody(futurePrepRestBody) == futurePrepRestBody)
    }

    // MARK: - Adversarial Matrix: .recoveryFlush

    @Test("Recovery flush intent rejects full rest and hard workouts while allowing light recovery copy")
    func recoveryFlushIntentMatrix() {
        let flush = SessionDirectivePresentation(
            intent: .recoveryFlush,
            sessionTitle: "Recovery Jog",
            groundedRationale: "Easy 15-minute Zone 1 flush to clear fatigue."
        )

        let rejectedHeadlines = [
            "",
            "Full Rest Day",
            "Take the Day Off",
            "Zero Running Today",
            "Threshold Surges",
            "Tempo Run",
            "Speed Intervals"
        ]
        for candidate in rejectedHeadlines {
            #expect(flush.reconcileHeadline(candidate) == "Active Recovery")
        }

        #expect(flush.reconcileHeadline("Easy Recovery Flush") == "Easy Recovery Flush")
        #expect(flush.reconcileHeadline("Light Zone 1 Shakeout") == "Light Zone 1 Shakeout")

        let rejectedBodies = [
            "",
            "Rest completely with zero running today.",
            "Take the day off and skip today's run.",
            "Push the pace with tempo today to test your fitness."
        ]
        for candidate in rejectedBodies {
            #expect(flush.reconcileBody(candidate) == flush.fallbackBody)
        }

        let validFlushBody = "Keep effort relaxed in Zone 1 for 15 minutes to flush fatigue and prepare for threshold surges later this week."
        #expect(flush.reconcileBody(validFlushBody) == validFlushBody)
    }
}
