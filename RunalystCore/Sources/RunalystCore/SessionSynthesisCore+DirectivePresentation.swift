import Foundation

// MARK: - Session Directive Presentation & Coherence

/// Pure, deterministic presentation contract for Today's Directive cards.
///
/// Guarantees that on-device LLM headlines/bodies and cached copy cannot contradict
/// the deterministically synthesized `DailySessionIntent` or session prescription.
public struct SessionDirectivePresentation: Sendable, Equatable, Codable {
    public let intent: DailySessionIntent
    public let sessionTitle: String
    public let durationBand: String
    public let paceBand: String
    public let hrCap: String
    public let groundedRationale: String

    public init(
        intent: DailySessionIntent,
        sessionTitle: String,
        durationBand: String = "",
        paceBand: String = "",
        hrCap: String = "",
        groundedRationale: String = ""
    ) {
        self.intent = intent
        self.sessionTitle = sessionTitle
        self.durationBand = durationBand
        self.paceBand = paceBand
        self.hrCap = hrCap
        self.groundedRationale = groundedRationale
    }

    /// Deterministic fallback headline guaranteed to align with `intent`.
    public var canonicalHeadline: String {
        switch intent {
        case .fullRest:
            return "Full Rest Day"
        case .recoveryFlush:
            return "Active Recovery"
        case .train:
            let trimmed = sessionTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "Ready to Train" : trimmed
        }
    }

    /// Deterministic fallback body grounded in `groundedRationale` or `intent`.
    public var fallbackBody: String {
        let trimmed = groundedRationale.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        switch intent {
        case .fullRest:
            return "Take a full rest day with zero running so your legs and aerobic system can absorb recent training."
        case .recoveryFlush:
            return "Keep today light with an easy active recovery flush to promote blood flow without adding strain."
        case .train:
            return "Follow today's prescribed session targets to build steady, controlled fitness."
        }
    }

    /// Deterministic cache key token encoding all prescription dimensions that invalidate cached directive copy.
    public var directiveCacheToken: String {
        let parts = [
            intent.rawValue,
            sessionTitle.trimmingCharacters(in: .whitespacesAndNewlines),
            durationBand.trimmingCharacters(in: .whitespacesAndNewlines),
            paceBand.trimmingCharacters(in: .whitespacesAndNewlines),
            hrCap.trimmingCharacters(in: .whitespacesAndNewlines)
        ]
        return parts.joined(separator: "|")
    }

    /// Reconciles an LLM-generated or cached headline against the deterministic `intent` and `sessionTitle`.
    public func reconcileHeadline(_ llmHeadline: String) -> String {
        let trimmed = llmHeadline.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return canonicalHeadline }
        let lower = trimmed.lowercased()

        switch intent {
        case .fullRest:
            let forbiddenCues = [
                "train", "running", "run", "base", "building", "tempo", "threshold",
                "interval", "surge", "progression", "stride", "speed", "race",
                "workout", "jog", "flush", "active recovery", "pyramid", "fartlek",
                "push", "hill"
            ]
            if containsAny(lower, cues: forbiddenCues) {
                return canonicalHeadline
            }
            let requiredRestCues = [
                "rest", "recovery", "off", "reset", "deload", "recharge", "unload", "absorb"
            ]
            guard containsAny(lower, cues: requiredRestCues) else {
                return canonicalHeadline
            }
            return trimmed

        case .recoveryFlush:
            let fullRestCues = [
                "full rest", "rest day", "complete rest", "zero running", "no running",
                "day off", "off day", "take the day off", "skip running"
            ]
            let hardWorkoutCues = [
                "tempo", "threshold", "interval", "surge", "race", "speed",
                "progression", "stride", "vo2", "hill", "long run", "pyramid",
                "fartlek", "hard effort", "push the pace"
            ]
            if containsAny(lower, cues: fullRestCues) || containsAny(lower, cues: hardWorkoutCues) {
                return canonicalHeadline
            }
            return trimmed

        case .train:
            let restOrEaseCues = [
                "full rest", "rest day", "rest completely", "complete rest", "day off",
                "off day", "take the day off", "zero running", "no running", "skip running",
                "recovery needed", "active recovery", "recovery flush", "recovery day",
                "take it easy", "ease up", "deload", "rest &", "rest and", "back off"
            ]
            if containsAny(lower, cues: restOrEaseCues) {
                return canonicalHeadline
            }

            let titleLower = sessionTitle.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let titleIndicatesBaseOrEasy = containsAny(
                titleLower,
                cues: ["base", "aerobic", "easy", "zone 2"]
            )
            let baseBuildingHeadlineCues = [
                "building aerobic base", "aerobic base", "building base"
            ]
            if !titleIndicatesBaseOrEasy && containsAny(lower, cues: baseBuildingHeadlineCues) {
                return canonicalHeadline
            }
            return trimmed
        }
    }

    /// Reconciles an LLM-generated or cached body against the deterministic `intent`.
    public func reconcileBody(_ llmBody: String) -> String {
        let trimmed = llmBody.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return fallbackBody }
        let lower = trimmed.lowercased()

        switch intent {
        case .train:
            let fullRestDirectives = [
                "rest completely", "full rest", "complete rest", "zero running",
                "no running", "take a rest day", "take the day off", "take a day off",
                "skip running", "skip today's run", "don't run today", "do not run today",
                "stay off your feet"
            ]
            if containsAny(lower, cues: fullRestDirectives) {
                return fallbackBody
            }
            return trimmed

        case .fullRest:
            let activeWorkoutTodayCues = [
                "run for ", "jog for ", "hit your pace", "hold your pace", "push the pace",
                "lace up", "lacing up", "easy jog today", "recovery jog today",
                "recovery flush today", "tempo today", "tempo run today", "intervals today",
                "strides today", "surges today", "threshold surges today",
                "complete today's run", "start today's run", "head out for a",
                "go for a run", "go for an easy", "log easy miles", "log some miles",
                "keep your cadence above", "run at zone", "stay in zone 2", "stay in zone 1"
            ]
            if containsAny(lower, cues: activeWorkoutTodayCues) {
                return fallbackBody
            }
            return trimmed

        case .recoveryFlush:
            let fullRestDirectives = [
                "rest completely", "complete rest", "zero running", "no running",
                "full rest", "take a rest day", "take the day off", "take a day off",
                "skip running", "skip today's run", "don't run today", "do not run today"
            ]
            let hardWorkoutTodayCues = [
                "tempo today", "tempo run today", "intervals today",
                "threshold surges today", "push the pace", "race pace today"
            ]
            if containsAny(lower, cues: fullRestDirectives) || containsAny(lower, cues: hardWorkoutTodayCues) {
                return fallbackBody
            }
            return trimmed
        }
    }

    private func containsAny(_ text: String, cues: [String]) -> Bool {
        cues.contains { text.contains($0) }
    }
}

// MARK: - SessionSynthesisCore Namespace Alias

extension SessionSynthesisCore {
    public typealias DirectivePresentation = SessionDirectivePresentation
}
