import HealthKit
import RunalystCore
import SwiftUI
import WatchKit

// MARK: - Workout Watch Pages

/// Available horizontal pages in the workout companion pager.
public enum WorkoutHorizontalPage: Hashable, Sendable {
    case controls
    case main
    case nowPlaying
}

/// Available vertical metric pages inside the main workout dashboard.
public enum WorkoutMetricPage: Hashable, Sendable {
    case track
    case metrics
    case chart
}

// MARK: - Pacing Gauge View

/// Hollow workout companion gauge hosting a 3-page horizontal tab view:
/// Controls (left swipe), Main Metrics (vertical pager), Now Playing (right swipe).
public struct PacingGaugeView: View {
    @Environment(WorkoutManager.self) private var workoutManager
    @Environment(PacingViewModel.self) private var pacingViewModel

    @AppStorage("watchVoiceCuesEnabled") private var voiceCuesEnabled = true

    @State private var selectedHorizontalPage: WorkoutHorizontalPage = .main
    @State private var selectedMetricPage: WorkoutMetricPage = .track
    @State private var debriefPresentation: DebriefPresentation?
    @State private var endState: EndWorkoutUIState = .idle

    public init() {}

    public var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let item = debriefPresentation {
                RunSummaryView(debrief: item.debrief) {
                    debriefPresentation = nil
                    pacingViewModel.completedDebrief = nil
                    endState = .idle
                    workoutManager.isNavigatingToGauge = false
                }
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else if endState == .confirming {
                endWorkoutConfirmationOverlay
                    .transition(.opacity.combined(with: .scale(scale: 0.95)))
            } else if endState == .saving {
                savingWorkoutOverlay
                    .transition(.opacity)
            } else {
                TabView(selection: $selectedHorizontalPage) {
                    WatchControlsView(
                        voiceCuesEnabled: $voiceCuesEnabled,
                        onRequestEndWorkout: {
                            guard endState == .idle, debriefPresentation == nil else { return }
                            endState = .confirming
                        }
                    )
                    .tag(WorkoutHorizontalPage.controls)

                    TabView(selection: $selectedMetricPage) {
                        WatchTrackView()
                            .tag(WorkoutMetricPage.track)

                        WatchMetricsView()
                            .tag(WorkoutMetricPage.metrics)

                        WatchTrajectoryChartView()
                            .tag(WorkoutMetricPage.chart)
                    }
                    .tabViewStyle(.verticalPage)
                    .tag(WorkoutHorizontalPage.main)

                    NowPlayingView()
                        .tag(WorkoutHorizontalPage.nowPlaying)
                }
                .tabViewStyle(.page(indexDisplayMode: .automatic))
                .navigationBarBackButtonHidden(true)
                .toolbar(.hidden, for: .navigationBar)
                .ignoresSafeArea(edges: [.horizontal, .bottom])
                .transition(.opacity)
            }
        }
        .animation(.snappy(duration: 0.24, extraBounce: 0.0), value: endState)
        .animation(.easeInOut(duration: 0.26), value: debriefPresentation?.id)
        .onChange(of: pacingViewModel.completedDebrief) { _, newDebrief in
            if let newDebrief, debriefPresentation == nil {
                debriefPresentation = DebriefPresentation(debrief: newDebrief)
            }
        }
    }

    private var endWorkoutConfirmationOverlay: some View {
        ZStack {
            WatchAmbientAuraBackground(color: WatchColor.heartRate, intensity: 0.18, anchor: .center)

            VStack(spacing: 12) {
                Text("End Run?")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)

                Button {
                    guard endState == .confirming else { return }
                    endState = .saving
                    Task {
                        if let debrief = await workoutManager.endWorkout() ?? pacingViewModel.completedDebrief {
                            debriefPresentation = DebriefPresentation(debrief: debrief)
                        } else {
                            endState = .idle
                            workoutManager.isNavigatingToGauge = false
                        }
                    }
                } label: {
                    Text("End Run")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(WatchColor.heartRate)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(WatchColor.heartRate.opacity(0.24))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    endState = .idle
                } label: {
                    Text("Cancel")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Color.white.opacity(0.12))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
        }
    }

    private var savingWorkoutOverlay: some View {
        ZStack {
            WatchAmbientAuraBackground(color: WatchColor.pace, intensity: 0.14, anchor: .center)

            VStack(spacing: 10) {
                ProgressView()
                    .tint(.white)
                Text("Saving Run...")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private enum EndWorkoutUIState: Equatable {
    case idle
    case confirming
    case saving
}

// MARK: - Debrief Presentation Wrapper

private struct DebriefPresentation: Identifiable {
    let id = UUID()
    let debrief: WatchRunDebrief
}
