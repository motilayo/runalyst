import SwiftUI
import RunalystCore

/// An interstitial UX sheet bridging the static dashboard and an active Runalyst session on Apple Watch.
/// Presented as a half-sheet modal (.presentationDetents([.medium, .large])) to mentally prepare
/// the runner before RunalystWatch takes over their wrist with haptics and timers.
struct DrillInterstitialReadoutView: View {
    let readout: DrillReadout
    let prescriptionDTO: DrillPrescriptionDTO
    var onCommitToWatch: ((DrillPrescriptionDTO) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @AppStorage("preferredWorkoutIsIndoor") private var preferredWorkoutIsIndoor: Bool = false
    @State private var showingReadinessInfo = false
    @State private var isScheduling = false
    @State private var scheduleSuccess = false
    @State private var scheduleError: String?
    @State private var metronomeEngine = LiveCoachEngine()
    @State private var isMetronomePlaying = false

    private var effectiveReadout: DrillReadout {
        readout.updatingLocation(isIndoor: preferredWorkoutIsIndoor)
    }

    private var midpointTargetSPM: Int? {
        LiveMetronomeCore.midpointSPM(fromTargetString: effectiveReadout.targetCadence)
    }

    var body: some View {
        let activeReadout = effectiveReadout
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Header Card
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12)
                                .fill(activeReadout.drillId.iconColor.opacity(0.15))
                                .frame(width: 44, height: 44)
                            Image(systemName: activeReadout.drillId.iconName)
                                .foregroundColor(activeReadout.drillId.iconColor)
                                .font(.title3.bold())
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(activeReadout.title)
                                .font(.headline)
                                .foregroundColor(.primary)

                            Text(activeReadout.subtitle)
                                .font(.caption.bold())
                                .foregroundColor(.secondary)
                        }

                        Spacer()

                        if let target = activeReadout.targetCadence {
                            if let spm = midpointTargetSPM {
                                Button {
                                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                    isMetronomePlaying = metronomeEngine.toggleMetronome(targetSPM: spm)
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: isMetronomePlaying ? "speaker.wave.2.fill" : "metronome.fill")
                                            .font(.caption2.bold())
                                        Text(isMetronomePlaying ? "Playing \(spm) SPM" : target)
                                            .font(.caption2.bold())
                                            .monospacedDigit()
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .frame(minHeight: 44)
                                    .background(isMetronomePlaying ? Color.orange : Color.orange.opacity(0.15))
                                    .foregroundColor(isMetronomePlaying ? .white : .orange)
                                    .cornerRadius(8)
                                }
                                .buttonStyle(.plain)
                            } else {
                                HStack(spacing: 4) {
                                    Image(systemName: "target")
                                        .font(.caption2.bold())
                                    Text(target)
                                        .font(.caption2.bold())
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.orange.opacity(0.15))
                                .foregroundColor(.orange)
                                .cornerRadius(8)
                            }
                        } else if let zone = activeReadout.targetZone {
                            HStack(spacing: 4) {
                                Image(systemName: "heart.fill")
                                    .font(.caption2.bold())
                                Text(zone)
                                    .font(.caption2.bold())
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.red.opacity(0.15))
                            .foregroundColor(.red)
                            .cornerRadius(8)
                        }
                    }
                    .padding(.bottom, 2)

                    // Run Environment Selector (Outdoor vs Indoor Treadmill)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Label("Run Environment", systemImage: preferredWorkoutIsIndoor ? "figure.run.square.stack" : "sun.max.fill")
                                .font(.caption.bold())
                                .foregroundColor(.secondary)
                            Spacer()
                            Picker("Run Environment", selection: $preferredWorkoutIsIndoor) {
                                Text("Outdoor").tag(false)
                                Text("Indoor").tag(true)
                            }
                            .pickerStyle(.segmented)
                            .frame(maxWidth: 220)
                            .onChange(of: preferredWorkoutIsIndoor) { _, _ in
                                UISelectionFeedbackGenerator().selectionChanged()
                            }
                        }

                        if preferredWorkoutIsIndoor {
                            HStack(spacing: 6) {
                                Image(systemName: "info.circle.fill")
                                    .font(.caption2)
                                    .foregroundColor(.purple)
                                Text(
                                    activeReadout.drillId == .hillBounds
                                    ? "Starts as an Indoor Run in Runalyst on Apple Watch. Set treadmill incline to 4–6% for hill bounds."
                                    : "Starts as an Indoor Run in Runalyst on Apple Watch (GPS off, wrist cadence & treadmill calibration active). Set 0.5–1.0% incline to match outdoor road effort."
                                )
                                .font(.caption2)
                                .foregroundColor(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color(UIColor.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    // Cadence Beat Preview Bar
                    if let spm = midpointTargetSPM {
                        HStack(spacing: 12) {
                            Button {
                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                isMetronomePlaying = metronomeEngine.toggleMetronome(targetSPM: spm)
                            } label: {
                                Image(systemName: isMetronomePlaying ? "pause.circle.fill" : "play.circle.fill")
                                    .font(.title2)
                                    .foregroundColor(.orange)
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Cadence Beat Preview")
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                    .foregroundColor(.primary)
                                Text(isMetronomePlaying ? "Audio tick + haptic pulse active at \(spm) SPM" : "Entrain your cadence rhythm before stepping out")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }

                            Spacer()

                            Text("\(spm) SPM")
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.orange.opacity(0.15))
                                .foregroundColor(.orange)
                                .clipShape(Capsule())
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color(UIColor.secondarySystemGroupedBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    // 1. Overview
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 5) {
                            Image(systemName: "doc.text.fill")
                                .font(.caption.bold())
                                .foregroundColor(.secondary)
                            Text("Overview")
                                .font(.caption.bold())
                                .foregroundColor(.secondary)
                                .textCase(.uppercase)
                        }

                        Text(activeReadout.overview)
                            .font(.subheadline)
                            .foregroundColor(.primary)
                            .lineSpacing(3)
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(UIColor.secondarySystemGroupedBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    // 2. Workout Structure with Timeline
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 5) {
                            Image(systemName: "chart.bar.fill")
                                .font(.caption.bold())
                                .foregroundColor(.secondary)
                            Text("Workout Structure")
                                .font(.caption.bold())
                                .foregroundColor(.secondary)
                                .textCase(.uppercase)
                        }

                        Text(activeReadout.breakdown)
                            .font(.subheadline)
                            .foregroundColor(.primary)
                            .lineSpacing(3)
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(UIColor.secondarySystemGroupedBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                        WorkoutPhaseTimelineView(phases: activeReadout.phases, showHeader: false)
                    }

                    // 3. Coaching Cue
                    DrillCoachingCueBox(cue: activeReadout.coachingTip)
                }
                .frame(maxWidth: 860)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 16)
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    if let err = scheduleError {
                        Text(err)
                            .font(.caption)
                            .foregroundColor(.orange)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                    }

                    Button(action: {
                        commitAndStart()
                    }) {
                        HStack(spacing: 8) {
                            if isScheduling {
                                ProgressView()
                                    .tint(.white)
                                Text("Starting on Apple Watch...")
                                    .font(.subheadline.bold())
                            } else if scheduleSuccess {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.headline)
                                Text("Started on Apple Watch!")
                                    .font(.subheadline.bold())
                            } else {
                                Image(systemName: "applewatch")
                                    .font(.headline)
                                Text("Start on Apple Watch")
                                    .font(.subheadline.bold())
                            }
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(scheduleSuccess ? Color.blue : Color.green)
                        .cornerRadius(12)
                        .shadow(color: (scheduleSuccess ? Color.blue : Color.green).opacity(0.25), radius: 6, x: 0, y: 3)
                    }
                    .disabled(isScheduling || scheduleSuccess)
                }
                .frame(maxWidth: 860)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity)
                .background(.ultraThinMaterial)
            }
            .background(Color(UIColor.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle(activeReadout.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                            .font(.title3)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .onDisappear {
            metronomeEngine.stopMetronome()
            isMetronomePlaying = false
        }
    }

    // MARK: - Readiness Card

    private var readinessTint: Color {
        readout.readinessState == .deload ? .teal : .orange
    }

    private var readinessIcon: String {
        readout.readinessState == .deload ? "leaf.fill" : "gauge.with.needle"
    }

    @ViewBuilder
    private var readinessCard: some View {
        let activeReadout = effectiveReadout
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: readinessIcon)
                    .font(.caption.bold())
                    .foregroundColor(readinessTint)
                Text("Readiness Adjusted")
                    .font(.caption.bold())
                    .foregroundColor(.secondary)
                    .textCase(.uppercase)
                Spacer()
                Text(activeReadout.readinessState.displayName)
                    .font(.caption2.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(readinessTint.opacity(0.15))
                    .foregroundColor(readinessTint)
                    .clipShape(Capsule())
                Image(systemName: "info.circle")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .contentShape(Rectangle())
            .onTapGesture { showingReadinessInfo = true }

            VStack(alignment: .leading, spacing: 8) {
                if let target = activeReadout.targetCadence {
                    readinessRow(
                        icon: "target",
                        label: "Target",
                        value: target,
                        detail: targetDetailText
                    )
                }
                if let adapted = activeReadout.adaptedWork, let standard = activeReadout.standardWork, adapted != standard {
                    readinessRow(icon: "repeat", label: "Volume", value: adapted, detail: "Reduced from \(standard)")
                }
                if let adapted = activeReadout.adaptedRecovery, let standard = activeReadout.standardRecovery, adapted != standard {
                    readinessRow(icon: "moon.zzz", label: "Recovery", value: adapted, detail: "Extended from \(standard)")
                }
                if activeReadout.totalDurationSeconds != (activeReadout.durationMinutes * 60) {
                    readinessRow(
                        icon: "clock",
                        label: "Duration",
                        value: activeReadout.formattedDuration,
                        detail: "Trimmed from \(activeReadout.durationMinutes) min"
                    )
                }
            }

            if let context = readout.readinessContext {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 4) {
                        Image(systemName: "quote.opening")
                            .font(.caption2.bold())
                            .foregroundColor(readinessTint)
                        Text("Coach Context")
                            .font(.caption.bold())
                            .foregroundColor(readinessTint)
                    }
                    Text("“\(context)”")
                        .font(.footnote)
                        .italic()
                        .foregroundColor(.primary.opacity(0.9))
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(readinessTint.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(UIColor.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(readinessTint.opacity(0.22), lineWidth: 1)
        )
        .alert("Readiness Modifier", isPresented: $showingReadinessInfo) {
            Button("Got it", role: .cancel) {}
        } message: {
            Text("Your drill targets come from your 30-day baseline (chronic load). Runalyst compares your last 7 days (acute load) against your 4-week average. A spike above 1.5×, back-to-back hard days, late-run cadence fade, or heart-rate drift relaxes turnover and trims reps. A 25%+ mileage drop at easy intensity is treated as a deload: intensity is held while reps are halved and recovery extended.")
        }
    }

    private var targetDetailText: String? {
        guard let standard = readout.standardTargetCadence else { return nil }
        if let current = readout.targetCadence, current != standard {
            return "Adjusted from your standard \(standard) target"
        }
        return readout.readinessState == .deload ? "Intensity held to keep your legs sharp" : nil
    }

    private func readinessRow(icon: String, label: String, value: String, detail: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: icon)
                .font(.caption.bold())
                .foregroundColor(readinessTint)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text("\(label):")
                        .font(.subheadline.bold())
                        .foregroundColor(.primary)
                    Text(value)
                        .font(.subheadline.bold())
                        .foregroundColor(.primary)
                }
                if let detail {
                    Text("(\(detail))")
                        .font(.caption)
                        .italic()
                        .foregroundColor(.secondary)
                }
            }
        }
    }

    private func commitAndStart() {
        guard !isScheduling else { return }
        isScheduling = true
        scheduleError = nil

        Task {
            var dtoToSchedule = prescriptionDTO
            dtoToSchedule.isIndoor = preferredWorkoutIsIndoor
            WorkoutBridge.recordDrillIntent(for: dtoToSchedule)
            await MainActor.run {
                WatchCalibrationBridge.shared.publishDrillIntent(dto: dtoToSchedule)
            }
            let result = await WatchCalibrationBridge.shared.launchWatchWorkout(isIndoor: preferredWorkoutIsIndoor)
            await MainActor.run {
                self.isScheduling = false
                switch result {
                case .launched:
                    self.scheduleSuccess = true
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    self.onCommitToWatch?(dtoToSchedule)
                case .failed:
                    self.scheduleError = "Plan sent — open Runalyst on your Apple Watch to start."
                    UINotificationFeedbackGenerator().notificationOccurred(.warning)
                }
            }
            if case .launched = result {
                try? await Task.sleep(nanoseconds: 750_000_000)
                await MainActor.run {
                    self.dismiss()
                }
            }
        }
    }
}
