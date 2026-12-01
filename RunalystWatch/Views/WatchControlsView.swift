import HealthKit
import RunalystCore
import SwiftUI

// MARK: - Watch Controls View

/// Left-swipe companion workout controls for Pause/Resume, End Run, and Voice Cues.
/// Strictly hollow view with accessible >=38-44pt hit targets.
public struct WatchControlsView: View {
    @Environment(WorkoutManager.self) private var workoutManager
    @Environment(PacingViewModel.self) private var pacingViewModel
    @Binding public var voiceCuesEnabled: Bool
    public var onRequestEndWorkout: () -> Void

    public init(
        voiceCuesEnabled: Binding<Bool>,
        onRequestEndWorkout: @escaping () -> Void
    ) {
        self._voiceCuesEnabled = voiceCuesEnabled
        self.onRequestEndWorkout = onRequestEndWorkout
    }

    private var isPaused: Bool {
        workoutManager.sessionState == .paused
    }

    private var nextSegmentLabel: String? {
        guard let label = pacingViewModel.displayState.nextSegmentLabel, !label.isEmpty else {
            return nil
        }
        return label
    }

    public var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                let pauseAccent = isPaused ? WatchColor.cadence : WatchColor.recoverAmber
                // Pause / Resume Control Tile
                Button {
                    if isPaused {
                        workoutManager.resumeWorkout()
                    } else {
                        workoutManager.pauseWorkout()
                    }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: isPaused ? "play.fill" : "pause.fill")
                            .font(.system(size: nextSegmentLabel == nil ? 30 : 24, weight: .bold))
                        Text(isPaused ? "Resume" : "Pause")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(pauseAccent)
                    .frame(maxWidth: .infinity, minHeight: nextSegmentLabel == nil ? 70 : 54, maxHeight: .infinity)
                    .background(
                        LinearGradient(
                            colors: [pauseAccent.opacity(0.24), pauseAccent.opacity(0.11)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isPaused ? "Resume workout" : "Pause workout")

                // End Run Control Tile
                Button {
                    onRequestEndWorkout()
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "xmark")
                            .font(.system(size: nextSegmentLabel == nil ? 30 : 24, weight: .bold))
                        Text("End Run")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(WatchColor.heartRate)
                    .frame(maxWidth: .infinity, minHeight: nextSegmentLabel == nil ? 70 : 54, maxHeight: .infinity)
                    .background(
                        LinearGradient(
                            colors: [WatchColor.heartRate.opacity(0.24), WatchColor.heartRate.opacity(0.11)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("End workout")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let nextLabel = nextSegmentLabel {
                Button {
                    Task {
                        await workoutManager.skipToNextSegment()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "forward.end.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(WatchColor.cadence)

                        Text("Skip to Main Run")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)

                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(
                        LinearGradient(
                            colors: [WatchColor.cadence.opacity(0.24), WatchColor.cadence.opacity(0.12)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Skip to Main Run")
                .accessibilityHint(nextLabel)
            }

            // Voice Cues Toggle
            Button {
                voiceCuesEnabled.toggle()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: voiceCuesEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(voiceCuesEnabled ? WatchColor.cadence : .secondary)

                    Text(voiceCuesEnabled ? "Voice Cues On" : "Voice Cues Off")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)

                    Spacer()
                }
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(voiceCuesEnabled ? WatchColor.cadence.opacity(0.12) : Color.white.opacity(0.07))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Toggle voice cues")
            .accessibilityValue(voiceCuesEnabled ? "On" : "Off")
        }
        .padding(.horizontal, 8)
        .padding(.top, 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea(edges: .horizontal)
    }
}
