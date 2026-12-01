import RunalystCore
import SwiftUI

// MARK: - Start Run View

/// Hollow configuration view for starting a watch workout session.
/// Binds exclusively to `WatchRunIntent` and `WatchResolvedSessionConfig`. Zero inline domain math.
public struct StartRunView: View {
    @Environment(WorkoutManager.self) private var workoutManager
    @Environment(PacingViewModel.self) private var pacingViewModel

    @AppStorage("useMetricSystem") private var useMetricSystem: Bool = Locale.current.measurementSystem == .metric

    @State private var selectedLocation: PacingLocation = WatchContextStore.shared.preferredLocation
    @State private var hasUserManuallySelectedLocation = false
    @State private var selectedIntentOverride: WatchRunIntent?

    public init() {}

    private var baseConfig: WatchResolvedSessionConfig {
        WatchContextStore.shared.resolveSession(
            runIntent: nil
        )
    }

    private var resolvedConfig: WatchResolvedSessionConfig {
        WatchContextStore.shared.resolveSession(
            runIntent: selectedIntentOverride,
            isExplicitOverride: selectedIntentOverride != nil
        )
    }

    private var heroAccentColor: Color {
        let config = resolvedConfig
        if config.isTodayCompleted || config.hasPrescribedDrill {
            return WatchColor.cadence
        }
        return WatchColor.companionAccent
    }

    public var body: some View {
        ZStack {
            WatchAmbientAuraBackground(color: heroAccentColor, intensity: 0.24)
                .animation(.easeInOut(duration: 0.35), value: heroAccentColor)

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 14) {
                        if let startError = workoutManager.lastStartError {
                            Text(startError)
                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                .foregroundStyle(.red)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 4)
                                .frame(maxWidth: .infinity)
                                .background(Color.red.opacity(0.12))
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }

                        heroCard
                            .id("heroCard")

                        runIntentSelector(scrollProxy: proxy)
                    }
                    .padding(.horizontal, 6)
                    .padding(.top, 2)
                    .padding(.bottom, 12)
                }
                .onChange(of: WatchContextStore.shared.cachedContext) { _, _ in
                    selectedIntentOverride = nil
                    hasUserManuallySelectedLocation = false
                    selectedLocation = WatchContextStore.shared.preferredLocation
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        proxy.scrollTo("heroCard", anchor: .top)
                    }
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            if workoutManager.sessionState == .running || workoutManager.sessionState == .paused {
                workoutManager.isNavigatingToGauge = true
            }
            if !hasUserManuallySelectedLocation { selectedLocation = WatchContextStore.shared.preferredLocation }
            if ProcessInfo.processInfo.environment["RUNALYST_PREVIEW_SCREEN"] == "START_CUSTOM_OVERRIDE",
               selectedIntentOverride == nil {
                selectedIntentOverride = .pushPerformance
            }
            if ProcessInfo.processInfo.environment["RUNALYST_PREVIEW_SCREEN"] == nil {
                WatchContextStore.shared.requestLatestContextIfNeeded()
            }
        }
        .onChange(of: WatchContextStore.shared.preferredLocation) { _, newLoc in
            if !hasUserManuallySelectedLocation { selectedLocation = newLoc }
        }
        .task {
            #if DEBUG
            if WindTunnelWatchDriver.isActive {
                return
            }
            #endif
            if ProcessInfo.processInfo.environment["RUNALYST_PREVIEW_SCREEN"] == nil {
                _ = await workoutManager.requestAuthorizationIfNeeded()
            }
        }
        .fullScreenCover(isPresented: Binding(
            get: { workoutManager.isNavigatingToGauge },
            set: { workoutManager.isNavigatingToGauge = $0 }
        )) {
            PacingGaugeView()
        }
    }

    // MARK: - Subviews

    private var heroCard: some View {
        let config = resolvedConfig
        let presentation = config.companionPresentation
        let sessionPlan = config.intent.sessionPlan
        let showSubtitle = presentation.isTodayCompleted || (sessionPlan?.segments.isEmpty ?? true)

        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                if presentation.isTodayCompleted {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(WatchColor.cadence)
                } else {
                    ZStack {
                        Circle().fill(heroAccentColor.opacity(0.15)).frame(width: 20, height: 20)
                        Image(systemName: config.hasPrescribedDrill ? WatchIcon.drill : WatchIcon.companion)
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(heroAccentColor)
                    }
                }

                Text(presentation.eyebrowLabel)
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundStyle(heroAccentColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                Spacer(minLength: 4)

                if !presentation.isTodayCompleted, let duration = config.durationFormatted {
                    Text(duration.uppercased())
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(Color.white.opacity(0.09))
                        .clipShape(Capsule())
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(presentation.headlineTitle)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .fixedSize(horizontal: false, vertical: true)

                if showSubtitle {
                    Text(presentation.subtitle)
                        .font(.system(size: 11.5, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if !presentation.isTodayCompleted, let sessionPlan {
                if sessionPlan.segments.count > 1 {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(sessionPlan.segments) { segment in
                            let isDrill = segment.role == .primer
                            HStack(spacing: 6) {
                                Text("\(Int((Double(segment.durationSeconds) / 60.0).rounded()))m")
                                    .font(.system(size: 10, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(isDrill ? heroAccentColor : .white.opacity(0.88))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(isDrill ? heroAccentColor.opacity(0.22) : Color.white.opacity(0.12))
                                    .clipShape(Capsule())

                                Text(segment.title)
                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }
                        }
                    }
                    .padding(7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(heroAccentColor.opacity(0.11))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                } else if !sessionPlan.orderedSummaryText.isEmpty {
                    HStack(spacing: 4) {
                        Image(systemName: "list.bullet.rectangle")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(heroAccentColor)
                        Text(sessionPlan.orderedSummaryText)
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white.opacity(0.92))
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                    }
                    .padding(7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(heroAccentColor.opacity(0.11))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }

            startWorkoutCtaButton(presentation: presentation, config: config)

            if presentation.showsTargetStrip {
                HStack(spacing: 0) {
                    heroStatColumn(
                        icon: WatchIcon.pace,
                        label: "PACE",
                        value: config.targetPaceFormatted(useMetric: useMetricSystem),
                        iconColor: WatchColor.pace
                    )
                    Divider().frame(height: 20).opacity(0.25)
                    heroStatColumn(
                        icon: WatchIcon.cadence,
                        label: "CADENCE",
                        value: config.targetCadencePillText,
                        iconColor: WatchColor.cadence
                    )
                    Divider().frame(height: 20).opacity(0.25)
                    heroStatColumn(
                        icon: WatchIcon.heartRate,
                        label: "MAX HR",
                        value: config.aerobicCeilingPillText,
                        iconColor: WatchColor.heartRate
                    )
                }
                .padding(.vertical, 8)
                .padding(.horizontal, 4)
                .background(Color.white.opacity(0.07))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            locationSelector
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .watchLiquidGlass(accent: heroAccentColor, cornerRadius: 16, isProminent: true)
    }

    private func startWorkoutCtaButton(
        presentation: WatchCompanionPresentation,
        config: WatchResolvedSessionConfig
    ) -> some View {
        let ctaTint = config.hasPrescribedDrill ? heroAccentColor : WatchColor.cadence
        return Button {
            Task {
                await workoutManager.startWorkout(
                    location: selectedLocation,
                    intent: selectedIntentOverride,
                    targetPaceSecondsPerKm: config.intent.targetPaceSecondsPerKm,
                    viewModel: pacingViewModel
                )
                workoutManager.isNavigatingToGauge = true
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "play.fill")
                    .font(.system(size: presentation.isTodayCompleted ? 12 : 13, weight: .bold))
                Text(presentation.primaryButtonTitle)
                    .font(.system(
                        size: presentation.isTodayCompleted ? 13 : 14,
                        weight: presentation.isTodayCompleted ? .semibold : .bold,
                        design: .rounded
                    ))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .foregroundStyle(presentation.isTodayCompleted ? .white : .black)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background {
                if presentation.isTodayCompleted {
                    Capsule().fill(Color.white.opacity(0.12))
                } else {
                    Capsule().fill(
                        LinearGradient(
                            colors: [ctaTint, ctaTint.opacity(0.84)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
            }
            .clipShape(Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(presentation.primaryButtonTitle)
    }

    private func heroStatColumn(icon: String, label: String, value: String, iconColor: Color) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 2.5) {
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .bold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(iconColor)
                Text(label)
                    .font(.system(size: 8.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            Text(value)
                .font(.system(size: 12.0, weight: .bold, design: .rounded))
                .monospacedDigit().foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.65)
        }
        .padding(.horizontal, 3)
        .frame(maxWidth: .infinity)
    }

    private var locationSelector: some View {
        HStack(spacing: 6) {
            locationButton(title: "Outdoor", icon: WatchIcon.outdoor, location: .outdoor)
            locationButton(title: "Indoor", icon: WatchIcon.indoor, location: .indoor)
        }
    }

    private func locationButton(title: String, icon: String, location: PacingLocation) -> some View {
        let isSelected = selectedLocation == location
        return Button {
            selectedLocation = location
            hasUserManuallySelectedLocation = true
        } label: {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.caption2).foregroundStyle(isSelected ? WatchColor.pace : .secondary)
                Text(title)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(isSelected ? .white : .secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(isSelected ? WatchColor.pace.opacity(0.20) : Color.white.opacity(0.07))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func runIntentSelector(scrollProxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("RUN INTENT")
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .foregroundStyle(.secondary)
                .padding(.leading, 2)

            VStack(spacing: 5) {
                if !baseConfig.isTodayCompleted && baseConfig.isPhoneSessionSynced && baseConfig.defaultRunIntentSelection == nil {
                    intentOptionRow(
                        title: baseConfig.sessionTitle,
                        subtitle: "Scheduled for today",
                        isSelected: selectedIntentOverride == nil
                    ) {
                        selectedIntentOverride = nil
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            scrollProxy.scrollTo("heroCard", anchor: .top)
                        }
                    }
                }

                ForEach(WatchRunIntent.allCases) { intent in
                    let isSelected = (selectedIntentOverride ?? baseConfig.defaultRunIntentSelection) == intent
                    intentOptionRow(
                        title: intent.title,
                        subtitle: intent.subtitle,
                        isSelected: isSelected
                    ) {
                        selectedIntentOverride = (baseConfig.isPhoneSessionSynced && !baseConfig.hasPrescribedDrill && baseConfig.defaultRunIntentSelection == intent) ? nil : intent
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            scrollProxy.scrollTo("heroCard", anchor: .top)
                        }
                    }
                }
            }
        }
    }

    private func intentOptionRow(
        title: String,
        subtitle: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                    Text(subtitle)
                        .font(.system(size: 10.5, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(WatchColor.cadence).font(.body)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, minHeight: 46)
            .neutralWatchSurface(isSelected: isSelected)
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - View Extension

private extension View {
    func neutralWatchSurface(isSelected: Bool, cornerRadius: CGFloat = 12) -> some View {
        self
            .background(isSelected ? WatchColor.cadence.opacity(0.16) : Color.white.opacity(0.07))
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}
