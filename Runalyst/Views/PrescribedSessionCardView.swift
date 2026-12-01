import SwiftUI

enum WatchSessionLaunchState: Equatable {
    case idle
    case sending
    case started
    case failed(String)
}

/// Unified canonical prescribed session card shared across WorkoutsView and detail surfaces.
/// Renders Pre-Run Primer + Main Run, or Rest & Structural Recovery with optional override.
struct PrescribedSessionCardView: View {
    let session: PrescribedDailySession
    var isToday: Bool?
    var dayLabel: String?
    @Binding var preferredWorkoutIsIndoor: Bool
    var onPreviewPrimer: (() -> Void)?
    var onPreviewMainRun: (() -> Void)?
    var onScheduleFlushOverride: (() -> Void)?
    var onStartTodaySession: (() async -> LaunchWatchResult)?

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var showingRationaleExplainer = false
    @State private var launchState: WatchSessionLaunchState = .idle

    private var effectiveIsToday: Bool {
        if let isToday {
            return isToday
        }
        if session.isToday {
            return true
        }
        if let label = dayLabel ?? session.dayLabel {
            return label.caseInsensitiveCompare("Today") == .orderedSame
        }
        return false
    }

    private var headerDayText: String {
        if effectiveIsToday {
            return "Today"
        } else if let label = dayLabel ?? session.dayLabel, !label.isEmpty {
            return label
        } else {
            let calendar = Calendar.current
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: Date()) ?? Date()
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "EEEE"
            return formatter.string(from: tomorrow)
        }
    }

    private var timingBadgeIcon: String {
        effectiveIsToday ? "sparkles" : "calendar.badge.clock"
    }

    private var timingBadgeColor: Color {
        effectiveIsToday ? Color(red: 0.0, green: 0.75, blue: 0.65) : .blue
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerBar

            if session.isRestDay {
                restDayContent
            } else {
                activeSessionHeader
                activeSessionContent
                if shouldShowStartSessionCTA {
                    startTodaySessionCTA
                }
            }
        }
        .liquidGlass(cornerRadius: 16, padding: 16, accentColor: .purple)
        .onChange(of: session) { _, _ in
            if launchState != .sending {
                launchState = .idle
            }
        }
        .onChange(of: preferredWorkoutIsIndoor) { _, _ in
            if launchState != .sending {
                launchState = .idle
            }
        }
        .sheet(isPresented: $showingRationaleExplainer) {
            let parsed = parseRationale(session.groundedRationale)
            GlassBoxExplainerSheet(
                title: session.sessionTitle,
                categoryBadge: session.isRestDay ? "Rest & Recovery" : session.targetGoal,
                whatSummary: parsed.headline ?? (session.isRestDay ? "Rest & Connective Tissue Remodeling" : "Prescribed Aerobic Training"),
                whyItMatters: parsed.body,
                howItWorks: session.isRestDay
                    ? "Rest days allow deep tendon remodeling, rebuild depleted muscle glycogen stores, and restore neuromuscular readiness without joint impact."
                    : "Runalyst balances your 48-hour volume, acute-to-chronic workload ratio (ACWR), and rolling 30-day baseline to lock in your safe training envelope.",
                formula: session.isRestDay ? "Target HR: < 135 BPM (Recovery Jog)" : "Cadence Floor: ≥ \(session.cadenceFloor) SPM • HR Cap: \(session.hrCap)",
                targetRange: session.isRestDay ? "Recovery: Full Rest or \(session.mainRunDurationMinutes) min Zone 1" : "Duration: \(session.mainRunDurationMinutes) min • Pace: \(session.paceBand)"
            )
        }
    }

    // MARK: - Header Bar

    private var headerBar: some View {
        HStack(alignment: .center, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: timingBadgeIcon)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(timingBadgeColor)

                Text(headerDayText)
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(.primary)

                // Indoor / Outdoor Quick Toggle
                Button {
                    preferredWorkoutIsIndoor.toggle()
                    UISelectionFeedbackGenerator().selectionChanged()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: preferredWorkoutIsIndoor ? RunalystIcon.indoor : RunalystIcon.outdoor)
                            .font(.system(size: 9, weight: .bold))
                        Text(preferredWorkoutIsIndoor ? "Indoor" : "Outdoor")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .foregroundColor(preferredWorkoutIsIndoor ? RunalystColor.indoor : RunalystColor.outdoor)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background((preferredWorkoutIsIndoor ? RunalystColor.indoor : RunalystColor.outdoor).opacity(0.12))
                    .clipShape(Capsule())
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("Workout Environment: \(preferredWorkoutIsIndoor ? "Indoor" : "Outdoor")")
                .accessibilityHint("Double tap to toggle between indoor and outdoor workout mode")

                Text(session.targetGoal)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color(UIColor.tertiarySystemGroupedBackground))
                    .clipShape(Capsule())
            }

            Spacer(minLength: 4)
        }
    }

    // MARK: - Active Session Header

    private var activeSessionHeader: some View {
        let parsed = parseRationale(session.groundedRationale)
        return VStack(alignment: .leading, spacing: 6) {
            if !effectiveIsToday {
                HStack(spacing: 4) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: 10, weight: .bold))
                    Text("UPCOMING • \(headerDayText.uppercased())")
                        .font(.system(size: 10, weight: .bold))
                }
                .foregroundColor(.purple)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.purple.opacity(0.12))
                .clipShape(Capsule())
            }

            HStack(alignment: .center) {
                Text(session.sessionTitle)
                    .font(.title3.weight(.bold))
                    .foregroundColor(.primary)

                Spacer()

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    showingRationaleExplainer = true
                } label: {
                    Image(systemName: "info.circle")
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Learn more about today's prescribed workout")
            }

            if session.intent != .fullRest && (session.totalDurationMinutes > 0 || !session.durationBand.isEmpty) {
                HStack(spacing: 6) {
                    HStack(spacing: 4) {
                        Image(systemName: "stopwatch.fill")
                            .font(.system(size: 10, weight: .bold))
                        Text(totalDurationPillText)
                            .font(.system(size: 11, weight: .bold))
                    }
                    .foregroundColor(.purple)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.purple.opacity(0.12))
                    .clipShape(Capsule())

                    if session.primerDurationMinutes > 0 || !session.primerPhasesDuration.isEmpty {
                        Text(breakdownPillText)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.top, 2)
            }

            if let headline = parsed.headline {
                Text(headline)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.purple)
            }
        }
    }

    // MARK: - Rest Day Content (Streamlined & Glanceable with Zero Card-in-Card Nesting)

    private var restDayContent: some View {
        let parsedRationale = parseRationale(session.groundedRationale)

        return VStack(alignment: .leading, spacing: 12) {
            // Title & Adaptation Focus with Info Icon
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(session.sessionTitle)
                        .font(.title3.weight(.bold))
                        .foregroundColor(.primary)

                    HStack(spacing: 5) {
                        Image(systemName: "heart.text.square.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(Color(red: 0.0, green: 0.75, blue: 0.65))

                        Text("Tendon Remodeling & Glycogen Restoration")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(Color(red: 0.0, green: 0.72, blue: 0.62))
                    }
                }

                Spacer()

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    showingRationaleExplainer = true
                } label: {
                    Image(systemName: "info.circle")
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Learn more about rest day physiology")
            }

            // Glanceable Micro-Stat Grid (Transforms Text-Heavy Rationale into Quick Metrics)
            if let metrics = parsedRationale.statMetrics, !metrics.isEmpty {
                HStack(spacing: 8) {
                    ForEach(metrics, id: \.title) { metric in
                        MiniStatTile(
                            title: metric.title,
                            value: metric.value,
                            unit: nil,
                            icon: nil,
                            accentColor: metric.title.contains("Recovery") ? Color(red: 0.0, green: 0.75, blue: 0.65) : nil
                        )
                    }
                }
                .padding(.top, 2)
            } else if let headline = parsedRationale.headline {
                Text(headline)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.purple)
            }

            // Clean Divider
            Divider()
                .opacity(0.4)
                .padding(.vertical, 2)

            // Structural Rest & Unweighting Guidance
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: "bed.double.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(Color(red: 0.0, green: 0.75, blue: 0.65))
                    Text("Zero Running Scheduled")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(.primary)
                }
                Text("Complete rest day to allow structural tendon remodeling, glycogen replenishment, and joint unweighting. Light walking (15–20 min) or dynamic mobility is welcome, but running impact is restricted.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineSpacing(2)
            }
            .padding(.top, 2)
        }
    }

    // MARK: - Active Session Content (Primer + Main Run)

    @ViewBuilder
    private var primerCard: some View {
        let primerDuration: DrillDuration = {
            if session.isTrimmed {
                return session.primerDrillId.defaultDuration
            }
            return DrillDuration.canonical(forRawMinutes: session.primerDurationMinutes)
        }()

        DrillPrimerCardView(
            drillId: session.primerDrillId,
            config: DrillCardConfig(
                customTitle: session.primerDrillTitle,
                customPurpose: "Target \(cleanPrimerTarget(session: session))",
                customTarget: cleanPrimerTarget(session: session),
                categoryLabel: effectiveIsToday ? "PRE-RUN PRIMER" : "\(headerDayText.uppercased()) PRIMER",
                canChangeDuration: false,
                lockedDuration: primerDuration,
                lockedDurationMinutes: session.primerDurationMinutes,
                readinessState: session.resolvedReadinessState
            ),
            baselineCadence: session.athleteBaselineCadence ?? session.cadenceFloor,
            onPreview: onPreviewPrimer
        )
    }

    @ViewBuilder
    private var mainRunCard: some View {
        let mainDuration = DrillDuration.canonical(forRawMinutes: session.mainRunDurationMinutes)
        let paceTitle = preferredWorkoutIsIndoor ? "Belt Pace" : "Pace"
        let paceIcon = preferredWorkoutIsIndoor ? RunalystIcon.indoor : RunalystIcon.pace
        let maxHrValue = session.hrCap.replacingOccurrences(of: "HR: ", with: "")
        let cadenceValue: String = {
            if session.mainSessionTemplateId.isHeartRateTargeted {
                return "≥ \(session.cadenceFloor) SPM"
            } else {
                return "\(session.cadenceFloor)–\(session.cadenceFloor + 6) SPM"
            }
        }()

        DrillPrimerCardView(
            drillId: session.mainSessionTemplateId,
            config: DrillCardConfig(
                customTitle: session.sessionTitle,
                customPurpose: dynamicMainRunSubtitle(session: session),
                customTarget: session.mainSessionTemplateId.isHeartRateTargeted ? nil : "\(session.cadenceFloor)–\(session.cadenceFloor + 6) SPM",
                categoryLabel: effectiveIsToday ? "MAIN RUN" : "\(headerDayText.uppercased()) MAIN RUN",
                canChangeDuration: false,
                lockedDuration: mainDuration,
                lockedDurationMinutes: session.mainRunDurationMinutes,
                customMetrics: [
                    DrillCardMetric(icon: "stopwatch.fill", title: "Duration", value: cleanMainRunDurationFormatted(session: session), color: .secondary),
                    DrillCardMetric(icon: paceIcon, title: paceTitle, value: session.paceBand, color: RunalystColor.pace),
                    DrillCardMetric(icon: RunalystIcon.heartRate, title: "Max HR", value: maxHrValue, color: RunalystColor.heartRate),
                    DrillCardMetric(icon: RunalystIcon.cadence, title: "Cadence", value: cadenceValue, color: RunalystColor.cadence)
                ]
            ),
            baselineCadence: session.athleteBaselineCadence ?? session.cadenceFloor,
            onPreview: onPreviewMainRun
        )
    }

    @ViewBuilder
    private var activeSessionContent: some View {
        if horizontalSizeClass == .regular {
            HStack(alignment: .top, spacing: 14) {
                primerCard
                mainRunCard
            }
        } else {
            VStack(spacing: 12) {
                primerCard
                mainRunCard
            }
        }
    }

    private var shouldShowStartSessionCTA: Bool {
        effectiveIsToday && !session.isRestDay && session.intent != .fullRest && onStartTodaySession != nil
    }

    @ViewBuilder
    private var startTodaySessionCTA: some View {
        VStack(spacing: 6) {
            Button {
                triggerStartTodaySession()
            } label: {
                HStack(spacing: 8) {
                    switch launchState {
                    case .idle:
                        Image(systemName: "applewatch")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                        Text("Start Today's Session")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                    case .sending:
                        ProgressView()
                            .tint(.white)
                        Text("Sending…")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                    case .started:
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                        Text("Started on Watch")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                    case .failed:
                        Image(systemName: "applewatch")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                        Text("Open Runalyst on your Watch")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                    }
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity, minHeight: 48)
                .padding(.horizontal, 14)
                .background(ctaBackgroundColor)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(launchState == .sending)
            .accessibilityLabel(ctaAccessibilityLabel)
            .accessibilityHint("Publishes today's session plan and launches Runalyst on your Apple Watch")

            if case .failed = launchState {
                Text("Your session plan is ready — open Runalyst on your Watch, or tap to retry.")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.top, 2)
    }

    private var ctaBackgroundColor: Color {
        switch launchState {
        case .idle:
            return .green
        case .sending:
            return Color.green.opacity(0.8)
        case .started:
            return .blue
        case .failed:
            return .orange
        }
    }

    private var ctaAccessibilityLabel: String {
        switch launchState {
        case .idle:
            return "Start Today's Session"
        case .sending:
            return "Sending session to Apple Watch"
        case .started:
            return "Started on Watch"
        case .failed:
            return "Open Runalyst on your Watch"
        }
    }

    private func triggerStartTodaySession() {
        guard launchState != .sending, let onStartTodaySession else { return }
        launchState = .sending
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()

        Task { @MainActor in
            let result = await onStartTodaySession()
            switch result {
            case .launched:
                launchState = .started
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            case .failed(let message):
                launchState = .failed(message)
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
            }
        }
    }

    // MARK: - Helpers

    private var totalDurationPillText: String {
        if !session.durationBand.isEmpty && (session.durationBand.contains("m") || session.durationBand.contains("Min")) {
            return "Total: \(session.durationBand)"
        }
        return "Total: \(session.totalDurationMinutes) Min"
    }

    private var breakdownPillText: String {
        let primerText = cleanPrimerDurationLabel(session: session)
        return "\(primerText) Primer + \(session.mainRunDurationMinutes)m Main Run"
    }

    private func cleanPrimerDurationLabel(session: PrescribedDailySession) -> String {
        let raw = session.primerPhasesDuration
            .replacingOccurrences(of: " drill", with: "")
            .trimmingCharacters(in: .whitespaces)
        if !raw.isEmpty {
            if raw.contains("m") || raw.contains("s") {
                return raw.replacingOccurrences(of: " min", with: "m")
            } else if let mins = Int(raw) {
                return "\(mins)m"
            }
        }
        return "\(session.primerDurationMinutes)m"
    }

    private func dynamicMainRunSubtitle(session: PrescribedDailySession) -> String {
        let title = session.sessionTitle
        if title.contains("Surges") || title.contains("Threshold") || session.mainSessionTemplateId == .tempoSurges {
            return "Lactate threshold surges & mechanical turnover"
        } else if title.contains("Recovery") || title.contains("Flush") || session.isTrimmed {
            return "Low-strain movement & tissue repair"
        } else if title.contains("Intervals") || session.mainSessionTemplateId == .rhythmIntervals {
            return "Speed endurance & crisp aerobic turnover"
        } else {
            return "Aerobic consistency & conversational pacing"
        }
    }

    private func cleanPrimerTarget(session: PrescribedDailySession) -> String {
        let target = session.primerTargetCadence
            .replacingOccurrences(of: " (Adapted)", with: "")
            .trimmingCharacters(in: .whitespaces)
        return target.contains("SPM") ? target : "\(target) SPM"
    }

    private func cleanMainRunDurationFormatted(session: PrescribedDailySession) -> String {
        let mins = session.mainRunDurationMinutes
        if mins >= 60 {
            let hours = mins / 60
            let remainder = mins % 60
            return remainder > 0 ? "\(hours)h \(remainder)m" : "\(hours) hr"
        } else {
            return "\(mins) MIN"
        }
    }

    struct ParsedRationale {
        let headline: String?
        let body: String
        let statMetrics: [(title: String, value: String)]?
    }

    private func parseRationale(_ text: String) -> ParsedRationale {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        // 1. Check for 48-Hour Volume Compression
        if trimmed.contains("48-Hour Volume Compression") {
            var metrics: [(title: String, value: String)] = []

            let minRegex = try? NSRegularExpression(
                pattern: #"(\d+)\s*min in the last 48 hours"#,
                options: .caseInsensitive
            )
            if let match = minRegex?.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
               let range = Range(match.range(at: 1), in: trimmed) {
                metrics.append((title: "48h Volume", value: "\(trimmed[range]) min"))
            }

            let pctRegex = try? NSRegularExpression(
                pattern: #"\((\d+)%\s*of"#,
                options: .caseInsensitive
            )
            if let match = pctRegex?.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
               let range = Range(match.range(at: 1), in: trimmed) {
                metrics.append((title: "Weekly Share", value: "\(trimmed[range])%"))
            }

            metrics.append((title: "Recovery", value: "Rest Day"))

            let bodyText: String
            if let dotIndex = trimmed.range(of: "). ") {
                bodyText = String(trimmed[dotIndex.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            } else if let colonIndex = trimmed.firstIndex(of: ":") {
                bodyText = String(trimmed[trimmed.index(after: colonIndex)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                bodyText = trimmed
            }

            let finalBody = bodyText.isEmpty
                ? "A rest day allows deep recovery, glycogen replenishment, and joint remodeling to prevent cumulative overload."
                : bodyText

            return ParsedRationale(
                headline: "48-Hour Volume Compression",
                body: finalBody,
                statMetrics: metrics.isEmpty ? nil : metrics
            )
        }

        // 2. Generic "Headline: Body" form
        if let colonIndex = trimmed.firstIndex(of: ":") {
            let prefix = String(trimmed[..<colonIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
            if prefix.count < 35 {
                let bodyText = String(trimmed[trimmed.index(after: colonIndex)...]).trimmingCharacters(in: .whitespacesAndNewlines)
                return ParsedRationale(headline: prefix, body: bodyText, statMetrics: nil)
            }
        }

        return ParsedRationale(headline: nil, body: trimmed, statMetrics: nil)
    }
}
