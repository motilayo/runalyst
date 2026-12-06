import Foundation

// MARK: - Session Plan Cursor

/// Pause-aware execution cursor tracking active segment and step progress within a `SessionPlan`.
public struct SessionPlanCursor: Sendable, Equatable, Codable {
    public var segmentIndex: Int
    public var stepIndex: Int
    public var segmentActiveElapsedSeconds: Int
    public var stepActiveElapsedSeconds: Int
    public var isComplete: Bool

    public init(
        segmentIndex: Int = 0,
        stepIndex: Int = 0,
        segmentActiveElapsedSeconds: Int = 0,
        stepActiveElapsedSeconds: Int = 0,
        isComplete: Bool = false
    ) {
        self.segmentIndex = segmentIndex
        self.stepIndex = stepIndex
        self.segmentActiveElapsedSeconds = segmentActiveElapsedSeconds
        self.stepActiveElapsedSeconds = stepActiveElapsedSeconds
        self.isComplete = isComplete
    }
}

// MARK: - Prescribed Display Projection

internal struct PrescribedSegmentDisplayFields: Sendable {
    let segmentTitle: String?
    let segmentRemainingFormatted: String?
    let segmentRemainingSeconds: Int?
    let segmentIndexLabel: String?
    let nextSegmentLabel: String?
    let hrZoneSubtitle: String?
    let bannerText: String?
    let activeStepLabel: String?
    let activeStepRemainingSeconds: Int?
    let activeStepRemainingFormatted: String?
    let activeTargetCadenceSPM: Int?

    static let empty = PrescribedSegmentDisplayFields(
        segmentTitle: nil,
        segmentRemainingFormatted: nil,
        segmentRemainingSeconds: nil,
        segmentIndexLabel: nil,
        nextSegmentLabel: nil,
        hrZoneSubtitle: nil,
        bannerText: nil,
        activeStepLabel: nil,
        activeStepRemainingSeconds: nil,
        activeStepRemainingFormatted: nil,
        activeTargetCadenceSPM: nil
    )
}

// MARK: - Prescribed Segments Engine Extension

extension AdaptivePacingCore {
    internal static let segmentCadenceSettleSeconds: Int = 15
    internal static let segmentHRCeilingGraceSeconds: Int = 90
    internal static let defaultBannerTTLSeconds: Int = 4

    // MARK: - Public Segment Control APIs

    /// Immediately advances from the current segment to the next prescribed segment, if one exists.
    ///
    /// - Returns: Emitted transition events (empty if no plan is active, plan is complete, or on final segment).
    @discardableResult
    public mutating func skipToNextSegment() -> [PacingEvent] {
        guard var cursor = sessionPlanCursor,
              !cursor.isComplete,
              let plan = activeSessionPlan,
              cursor.segmentIndex < plan.segments.count,
              cursor.segmentIndex + 1 < plan.segments.count else {
            return []
        }

        let fromSegment = plan.segments[cursor.segmentIndex]
        let nextIndex = cursor.segmentIndex + 1
        let toSegment = plan.segments[nextIndex]

        cursor.segmentIndex = nextIndex
        cursor.stepIndex = 0
        cursor.segmentActiveElapsedSeconds = 0
        cursor.stepActiveElapsedSeconds = 0

        var events: [PacingEvent] = []
        transitionIntoSegment(from: fromSegment, to: toSegment, cursor: cursor, emittedEvents: &events)
        return events
    }

    /// Attaches or replaces the active `SessionPlan` mid-session while preserving baseline calibration and elapsed time.
    ///
    /// Accepted ONLY if no plan is active yet OR segment 0 is still within its 15-second settle window.
    @discardableResult
    public mutating func attachSessionPlan(_ plan: SessionPlan) -> [PacingEvent] {
        guard !plan.segments.isEmpty else { return [] }

        if let existing = sessionPlanCursor {
            let withinSegment0Settle = !existing.isComplete
                && existing.segmentIndex == 0
                && existing.segmentActiveElapsedSeconds < Self.segmentCadenceSettleSeconds
            guard withinSegment0Settle else {
                return []
            }
        } else if prePlanCalibratedTargetPaceSecondsPerKm == nil {
            prePlanCalibratedTargetPaceSecondsPerKm = originalTargetPaceSecondsPerKm
        }

        var events: [PacingEvent] = []
        if activeBlock.kind == .cadenceReset || activeBlock.kind == .thresholdSurge || (plan.segments[0].role == .primer && activeBlock.kind != .none) {
            activeBlock = .none
            blockRuntime.badgeTitle = nil
            blockRuntime.nonAdoptionSeconds = 0.0
            events.append(.adaptiveBlockChanged(.none))
        }

        activeSessionPlan = plan
        sessionPlanCursor = SessionPlanCursor()
        if isCalibrating {
            state = .tracking
            adjustmentsEnabled = (intent.intent != .intervals)
        }
        applyTargetsForCurrentCursor()
        resetPerSegmentTriggerTimers()

        if let targetCadence = currentTargetCadenceSPM {
            _ = preArmEntrainerForPhaseTransition(
                targetCadenceSPM: targetCadence,
                cueMode: .cadenceMetronome
            )
        } else {
            metronomeRamp.silenceBurst(startCooldown: false)
        }

        setBanner(forSegment: plan.segments[0])
        return events
    }

    // MARK: - Cursor Inspection Helpers

    internal var currentPrescribedSegment: PrescribedSegment? {
        guard let cursor = sessionPlanCursor,
              !cursor.isComplete,
              let plan = activeSessionPlan,
              cursor.segmentIndex >= 0,
              cursor.segmentIndex < plan.segments.count else {
            return nil
        }
        return plan.segments[cursor.segmentIndex]
    }

    internal var currentPrescribedStep: PrescribedStep? {
        guard let cursor = sessionPlanCursor,
              !cursor.isComplete,
              let segment = currentPrescribedSegment,
              cursor.stepIndex >= 0,
              cursor.stepIndex < segment.steps.count else {
            return nil
        }
        return segment.steps[cursor.stepIndex]
    }

    internal var isInPrimerSegment: Bool {
        currentPrescribedSegment?.role == .primer
    }

    internal var isInMainRunSegment: Bool {
        currentPrescribedSegment?.role == .mainRun
    }

    internal var isInEasyOrRecoveryPrescribedStep: Bool {
        if intent.intent == .recovery || intent.subjectiveDistress {
            return true
        }
        let recoveryKeywords = ["warm", "recover", "cool", "walk", "ramp", "flush", "easy"]
        if let label = currentPrescribedStep?.label.lowercased(),
           recoveryKeywords.contains(where: { label.contains($0) }) {
            return true
        }
        if let segmentTitle = currentPrescribedSegment?.title.lowercased(),
           recoveryKeywords.contains(where: { segmentTitle.contains($0) }) {
            return true
        }
        return false
    }

    internal var isMainRunOrPostMainRunSession: Bool {
        if let segment = currentPrescribedSegment {
            return segment.role == .mainRun
        }
        if let cursor = sessionPlanCursor, cursor.isComplete {
            return activeSessionPlan?.segments.last?.role == .mainRun
        }
        return false
    }

    internal var isCadenceDriftGatedBySegmentSettle: Bool {
        guard let cursor = sessionPlanCursor, !cursor.isComplete else { return false }
        return cursor.segmentActiveElapsedSeconds < Self.segmentCadenceSettleSeconds
    }

    internal var isHRCeilingGatedBySegmentGrace: Bool {
        guard let cursor = sessionPlanCursor, !cursor.isComplete else { return false }
        return cursor.segmentActiveElapsedSeconds < Self.segmentHRCeilingGraceSeconds
    }

    internal var activePhaseElapsedSecondsForWindow: Int? {
        guard let cursor = sessionPlanCursor, !cursor.isComplete else { return nil }
        if let segment = currentPrescribedSegment, !segment.steps.isEmpty {
            return cursor.stepActiveElapsedSeconds
        }
        return cursor.segmentActiveElapsedSeconds
    }

    internal func phaseScopedSpeedAndCadenceMeans() -> (speedMean: Double?, cadenceMean: Double?) {
        let baseMeans = ringBuffer.shortWindowSpeedAndCadenceMeans()
        guard let cursor = sessionPlanCursor, !cursor.isComplete else {
            return baseMeans
        }
        let scopedCadence: Double? = {
            guard let phaseElapsed = activePhaseElapsedSecondsForWindow, phaseElapsed < 30 else {
                return baseMeans.cadenceMean
            }
            guard phaseElapsed > 0 else { return nil }
            return ringBuffer.stats(
                for: .cadence,
                windowSeconds: TimeInterval(phaseElapsed),
                minCoverage: 0.80
            )?.mean
        }()
        let scopedSpeed: Double? = {
            guard cursor.segmentActiveElapsedSeconds < 30 else {
                return baseMeans.speedMean
            }
            guard cursor.segmentActiveElapsedSeconds > 0 else { return nil }
            return ringBuffer.stats(
                for: .filteredSpeed,
                windowSeconds: TimeInterval(cursor.segmentActiveElapsedSeconds),
                minCoverage: 0.80
            )?.mean
        }()
        return (scopedSpeed, scopedCadence)
    }

    // MARK: - Initialization & Per-Tick Advancement

    internal mutating func initializeSessionPlan(_ plan: SessionPlan) {
        guard !plan.segments.isEmpty else {
            activeSessionPlan = nil
            sessionPlanCursor = nil
            targetHRZoneCeilingBPM = nil
            return
        }
        activeSessionPlan = plan
        sessionPlanCursor = SessionPlanCursor()
        state = .tracking
        adjustmentsEnabled = (intent.intent != .intervals)
        applyTargetsForCurrentCursor()
    }

    /// Advances active segment and step timers by 1 second when not paused.
    ///
    /// - Returns: `true` when a step, segment, or plan-complete transition occurred on this tick.
    @discardableResult
    internal mutating func tickSessionPlanCursor(emittedEvents: inout [PacingEvent]) -> Bool {
        guard var cursor = sessionPlanCursor,
              !cursor.isComplete,
              let plan = activeSessionPlan,
              cursor.segmentIndex >= 0,
              cursor.segmentIndex < plan.segments.count else {
            return false
        }

        let currentSegment = plan.segments[cursor.segmentIndex]
        cursor.segmentActiveElapsedSeconds += 1
        cursor.stepActiveElapsedSeconds += 1

        // 1. Check segment completion first
        if cursor.segmentActiveElapsedSeconds >= currentSegment.durationSeconds {
            if cursor.segmentIndex + 1 < plan.segments.count {
                let nextIndex = cursor.segmentIndex + 1
                let nextSegment = plan.segments[nextIndex]
                cursor.segmentIndex = nextIndex
                cursor.stepIndex = 0
                cursor.segmentActiveElapsedSeconds = 0
                cursor.stepActiveElapsedSeconds = 0
                transitionIntoSegment(from: currentSegment, to: nextSegment, cursor: cursor, emittedEvents: &emittedEvents)
                return true
            } else {
                cursor.isComplete = true
                sessionPlanCursor = cursor
                metronomeRamp.silenceBurst(startCooldown: false)
                let completeEvent = PacingEvent.sessionPlanComplete(title: currentSegment.title)
                emittedEvents.append(completeEvent)
                setBanner(text: "\(currentSegment.title) Complete")
                return true
            }
        }

        // 2. Otherwise check step completion within the active segment
        if !currentSegment.steps.isEmpty,
           cursor.stepIndex >= 0,
           cursor.stepIndex < currentSegment.steps.count {
            let currentStep = currentSegment.steps[cursor.stepIndex]
            if cursor.stepActiveElapsedSeconds >= currentStep.durationSeconds,
               cursor.stepIndex + 1 < currentSegment.steps.count {
                let nextStepIndex = cursor.stepIndex + 1
                let nextStep = currentSegment.steps[nextStepIndex]
                cursor.stepIndex = nextStepIndex
                cursor.stepActiveElapsedSeconds = 0
                sessionPlanCursor = cursor

                let resolvedCadence = nextStep.targetCadenceSPM
                currentTargetCadenceSPM = resolvedCadence
                cadenceDriftContinuousSeconds = 0.0
                cadenceNilGapSeconds = 0.0
                cadenceDriftCooldownRemainingSeconds = 0

                if let targetCadence = resolvedCadence {
                    _ = preArmEntrainerForPhaseTransition(
                        targetCadenceSPM: targetCadence,
                        cueMode: .cadenceMetronome
                    )
                } else {
                    metronomeRamp.silenceBurst(startCooldown: false)
                }

                let stepEvent = PacingEvent.stepTransition(
                    title: nextStep.label,
                    targetCadenceSPM: resolvedCadence
                )
                emittedEvents.append(stepEvent)
                setBanner(forStepTitle: nextStep.label, targetCadenceSPM: resolvedCadence)
                return true
            }
        }

        // 3. Emit 5s pre-transition warnings (indoor belt spin-down or outdoor pre-work heads-up)
        if !currentSegment.steps.isEmpty,
           cursor.stepIndex >= 0,
           cursor.stepIndex + 1 < currentSegment.steps.count {
            let currentStep = currentSegment.steps[cursor.stepIndex]
            let nextStep = currentSegment.steps[cursor.stepIndex + 1]
            let remaining = currentStep.durationSeconds - cursor.stepActiveElapsedSeconds
            if remaining == 5, currentStep.durationSeconds >= 15 {
                if location == .indoor,
                   currentStep.targetCadenceSPM != nil,
                   nextStep.targetCadenceSPM == nil {
                    sessionPlanCursor = cursor
                    emittedEvents.append(.stepSlowDownWarning(secondsRemaining: 5))
                    setBanner(text: "Slow Belt in 5s")
                    return true
                }
                if location == .outdoor,
                   currentStep.targetCadenceSPM == nil,
                   nextStep.targetCadenceSPM != nil {
                    sessionPlanCursor = cursor
                    emittedEvents.append(.stepReadyWarning(nextTitle: nextStep.label, secondsRemaining: 5))
                    setBanner(text: "\(nextStep.label) in 5s")
                    return true
                }
            }
        }

        sessionPlanCursor = cursor
        return false
    }

    private mutating func transitionIntoSegment(
        from fromSegment: PrescribedSegment,
        to toSegment: PrescribedSegment,
        cursor: SessionPlanCursor,
        emittedEvents: inout [PacingEvent]
    ) {
        sessionPlanCursor = cursor
        applyTargetsForCurrentCursor()
        resetPerSegmentTriggerTimers()

        if activeBlock.kind != .none {
            activeBlock = .none
            blockRuntime.badgeTitle = nil
            blockRuntime.nonAdoptionSeconds = 0.0
            emittedEvents.append(.adaptiveBlockChanged(.none))
        }

        if state == .recover || state == .surge || isCalibrating {
            state = .tracking
        }
        refractorySecondsRemaining = 0
        refractoryState = nil
        pendingBackOnTarget = false
        awaitingSurgeLockInTargetSecondsPerKm = nil

        if let targetCadence = currentTargetCadenceSPM {
            _ = preArmEntrainerForPhaseTransition(
                targetCadenceSPM: targetCadence,
                cueMode: .cadenceMetronome
            )
        } else {
            metronomeRamp.silenceBurst(startCooldown: false)
        }

        let durationMinutes = max(0, Int((Double(toSegment.durationSeconds) / 60.0).rounded()))
        let event = PacingEvent.segmentTransition(
            fromTitle: fromSegment.title,
            toTitle: toSegment.title,
            toDurationMinutes: durationMinutes,
            hrCeilingBPM: toSegment.hrCeilingBPM
        )
        emittedEvents.append(event)
        setBanner(forSegment: toSegment)
    }

    internal mutating func applyTargetsForCurrentCursor() {
        guard let segment = currentPrescribedSegment else { return }

        if !segment.steps.isEmpty, let step = currentPrescribedStep {
            currentTargetCadenceSPM = step.targetCadenceSPM
        } else if segment.role == .mainRun {
            currentTargetCadenceSPM = segment.targetCadenceSPM ?? configuration.cadenceFloorSPM
        } else {
            currentTargetCadenceSPM = segment.targetCadenceSPM
        }

        let resolvedPace = Self.resolvePaceTargetSecondsPerKm(
            for: segment,
            fallbackPace: prePlanCalibratedTargetPaceSecondsPerKm ?? intent.targetPaceSecondsPerKm
        )
        currentTargetPaceSecondsPerKm = resolvedPace
        originalTargetPaceSecondsPerKm = resolvedPace
        targetHRZoneCeilingBPM = segment.hrCeilingBPM
    }

    internal static func resolvePaceTargetSecondsPerKm(
        for segment: PrescribedSegment,
        fallbackPace: Int?
    ) -> Int? {
        if let lower = segment.paceBandLowerSecPerKm, let upper = segment.paceBandUpperSecPerKm {
            return Int(((lower + upper) / 2.0).rounded())
        }
        if let lower = segment.paceBandLowerSecPerKm {
            return Int(lower.rounded())
        }
        if let upper = segment.paceBandUpperSecPerKm {
            return Int(upper.rounded())
        }
        return (segment.role == .mainRun) ? fallbackPace : nil
    }

    internal mutating func resetPerSegmentTriggerTimers() {
        hrCeilingExceededContinuousSeconds = 0.0
        blockRuntime.recoveryCeilingExceededSeconds = 0.0
        cadenceDriftContinuousSeconds = 0.0
        cadenceNilGapSeconds = 0.0
        cadenceDriftCooldownRemainingSeconds = 0
        paceDriftContinuousSeconds = 0.0
        paceDriftCooldownRemainingSeconds = 0
        consecutiveFormBreakdowns = 0
    }

    // MARK: - Banner TTL & Display Projection

    internal mutating func tickBannerTTL() {
        if bannerTTLRemainingTicks > 0 {
            bannerTTLRemainingTicks -= 1
            if bannerTTLRemainingTicks == 0 {
                activeBannerText = nil
            }
        }
    }

    internal mutating func updateBanner(from events: [PacingEvent]) {
        guard !events.isEmpty else { return }

        let hasLifecycleTransition = events.contains { event in
            switch event {
            case .sessionPlanComplete, .segmentTransition, .stepTransition, .stepSlowDownWarning, .stepReadyWarning:
                return true
            default:
                return false
            }
        }
        guard !hasLifecycleTransition else { return }

        var hasRecover = false
        for event in events {
            if case .recover(_, _, let reason) = event {
                hasRecover = true
                switch reason {
                case .heartRateCeiling:
                    if let ceiling = targetHRZoneCeilingBPM {
                        setBanner(text: "Ease Effort · HR > \(ceiling)")
                    } else {
                        setBanner(text: "Ease Effort · HR High")
                    }
                case .efficiencyDrift:
                    setBanner(text: "Ease Effort · Drift")
                case .formBreakdown:
                    setBanner(text: "Ease Effort · Form")
                case .compound, .reservesAvailable:
                    setBanner(text: "Ease Effort")
                }
            }
        }

        for event in events {
            switch event {
            case .adaptiveBlockChanged(let block):
                if block.kind == .effortEase && !hasRecover {
                    if let ceiling = targetHRZoneCeilingBPM {
                        setBanner(text: "Ease Effort · HR <= \(ceiling)")
                    } else {
                        setBanner(text: "Ease Effort")
                    }
                }
            case .cadenceDrift(let currentSPM, let targetSPM, _):
                if !hasRecover {
                    setBanner(text: "Cadence \(currentSPM) → \(targetSPM) SPM")
                }
            case .paceDrift(let deviation, _):
                if !hasRecover {
                    if deviation == .tooFast {
                        setBanner(text: "Ease Pace")
                    } else if deviation == .tooSlow {
                        setBanner(text: "Lift Pace")
                    }
                }
            case .formCheck(_, let targetCadenceSPM):
                if !hasRecover {
                    if let target = targetCadenceSPM {
                        setBanner(text: "Form Check · \(target) SPM")
                    } else {
                        setBanner(text: "Form Check")
                    }
                }
            default:
                break
            }
        }
    }

    private mutating func setBanner(forSegment segment: PrescribedSegment) {
        var parts: [String] = [
            segment.title,
            AdaptivePacingCore.formatMinutesSeconds(segment.durationSeconds)
        ]
        if let ceiling = segment.hrCeilingBPM, ceiling > 0 {
            parts.append("HR <= \(ceiling)")
        } else if let targetCadence = segment.targetCadenceSPM, targetCadence > 0 {
            parts.append("\(targetCadence) SPM")
        }
        setBanner(text: parts.joined(separator: " · "))
    }

    private mutating func setBanner(forStepTitle title: String, targetCadenceSPM: Int?) {
        if let spm = targetCadenceSPM, spm > 0 {
            setBanner(text: "\(title) · \(spm) SPM")
        } else {
            setBanner(text: title)
        }
    }

    private mutating func setBanner(text: String) {
        activeBannerText = text
        bannerTTLRemainingTicks = Self.defaultBannerTTLSeconds
    }

    internal func makePrescribedDisplayFields() -> PrescribedSegmentDisplayFields {
        let currentBanner = bannerTTLRemainingTicks > 0 ? activeBannerText : nil

        guard let cursor = sessionPlanCursor,
              !cursor.isComplete,
              let plan = activeSessionPlan,
              let segment = currentPrescribedSegment else {
            let fallbackCadence = currentTargetCadenceSPM
                ?? ((sessionPlanCursor == nil || isMainRunOrPostMainRunSession) ? configuration.cadenceFloorSPM : nil)
            return PrescribedSegmentDisplayFields(
                segmentTitle: nil,
                segmentRemainingFormatted: nil,
                segmentRemainingSeconds: nil,
                segmentIndexLabel: nil,
                nextSegmentLabel: nil,
                hrZoneSubtitle: nil,
                bannerText: currentBanner,
                activeStepLabel: nil,
                activeStepRemainingSeconds: nil,
                activeStepRemainingFormatted: nil,
                activeTargetCadenceSPM: fallbackCadence
            )
        }

        let remainingSeconds = max(0, segment.durationSeconds - cursor.segmentActiveElapsedSeconds)
        let remainingFormatted = AdaptivePacingCore.formatMinutesSeconds(remainingSeconds)
        let indexLabel = "\(cursor.segmentIndex + 1)/\(plan.segments.count)"

        let nextLabel: String? = {
            let nextIndex = cursor.segmentIndex + 1
            guard nextIndex < plan.segments.count else { return nil }
            let nextSegment = plan.segments[nextIndex]
            let durationText = SessionPlanCore.formatCompactDuration(seconds: nextSegment.durationSeconds)
            if durationText.isEmpty {
                return "Next: \(nextSegment.title)"
            }
            return "Next: \(nextSegment.title) · \(durationText)"
        }()

        let hrSubtitle = Self.formatHRZoneSubtitle(
            for: segment,
            overrideCeilingBPM: targetHRZoneCeilingBPM
        )

        let activeStepLabel: String?
        let activeStepRemainingSeconds: Int?
        let activeStepRemainingFormatted: String?
        let activeTargetCadenceSPM: Int?

        if let step = currentPrescribedStep, step.durationSeconds > 0 {
            let stepRemaining = max(0, step.durationSeconds - cursor.stepActiveElapsedSeconds)
            activeStepLabel = step.label
            activeStepRemainingSeconds = stepRemaining
            activeStepRemainingFormatted = AdaptivePacingCore.formatMinutesSeconds(stepRemaining)
            activeTargetCadenceSPM = step.targetCadenceSPM
        } else {
            activeStepLabel = nil
            activeStepRemainingSeconds = nil
            activeStepRemainingFormatted = nil
            activeTargetCadenceSPM = currentTargetCadenceSPM
                ?? (segment.role == .mainRun ? configuration.cadenceFloorSPM : nil)
        }

        return PrescribedSegmentDisplayFields(
            segmentTitle: segment.title,
            segmentRemainingFormatted: remainingFormatted,
            segmentRemainingSeconds: remainingSeconds,
            segmentIndexLabel: indexLabel,
            nextSegmentLabel: nextLabel,
            hrZoneSubtitle: hrSubtitle,
            bannerText: currentBanner,
            activeStepLabel: activeStepLabel,
            activeStepRemainingSeconds: activeStepRemainingSeconds,
            activeStepRemainingFormatted: activeStepRemainingFormatted,
            activeTargetCadenceSPM: activeTargetCadenceSPM
        )
    }

    internal static func formatHRZoneSubtitle(
        for segment: PrescribedSegment,
        overrideCeilingBPM: Int? = nil
    ) -> String? {
        if let zoneLabel = segment.zoneLabel, !zoneLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return zoneLabel
        }
        let ceiling = overrideCeilingBPM ?? segment.hrCeilingBPM
        if let ceiling, ceiling > 0 {
            return "HR <= \(ceiling)"
        }
        return nil
    }
}
