import RunalystCore
import SwiftUI

// MARK: - Stadium Track Shape

private struct StadiumTrackShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let steps = 96
        for step in 0...steps {
            let progress = Double(step) / Double(steps)
            let point = WatchTrackView.ovalPoint(progress: progress, in: rect)
            if step == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        path.closeSubpath()
        return path
    }
}

// MARK: - Watch Track View

/// 3D perspective-tilted 400m stadium oval presentation on watchOS.
/// Purely hollow renderer binding directly to `LiveTrackSnapshot` and `PacingDisplayState`.
public struct WatchTrackView: View {
    @Environment(PacingViewModel.self) private var pacingViewModel
    @AppStorage("useMetricSystem") private var useMetricSystem: Bool = Locale.current.measurementSystem == .metric

    public init() {}

    private var displayState: PacingDisplayState {
        pacingViewModel.displayState
    }

    private var trackSnapshot: LiveTrackSnapshot? {
        pacingViewModel.latestTrackSnapshot
    }

    private var activeAuraToken: PacingAccentToken {
        if displayState.isCalibrating {
            return .calibratingBlue
        }
        if displayState.biometricStatusToken != .neutral {
            return displayState.biometricStatusToken
        }
        return displayState.accentToken
    }

    private var runnerColor: Color {
        Color(token: trackSnapshot?.statusToken ?? activeAuraToken)
    }

    nonisolated static func ovalPoint(progress: Double, in rect: CGRect) -> CGPoint {
        let coord = LiveTrackCore.trackOvalPoint(progress: progress)
        // Scale from 0.84 span to 0.94 span (~94% width)
        let scaleX = 0.94 / 0.84
        let scaleY = 0.94 / 0.84
        let nx = 0.5 + (coord.x - 0.5) * scaleX
        let ny = 0.5 + (coord.y - 0.5) * scaleY
        return CGPoint(
            x: rect.minX + rect.width * CGFloat(nx),
            y: rect.minY + rect.height * CGFloat(ny)
        )
    }

    public var body: some View {
        ZStack {
            WatchAmbientAuraBackground(
                color: Color(token: activeAuraToken),
                intensity: 0.22,
                anchor: .center
            )
            .animation(.easeInOut(duration: 0.45), value: activeAuraToken)

            VStack(spacing: 4) {
                headerRow

                track3DArea
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .top) {
                        if let banner = displayState.bannerText, !banner.isEmpty {
                            WatchTransitionBanner(text: banner)
                                .padding(.top, 2)
                                .transition(.move(edge: .top).combined(with: .opacity))
                        }
                    }
                    .animation(.easeInOut(duration: 0.25), value: displayState.bannerText)

                bottomMetricsStrip
            }
            .padding(.horizontal, 6)
            .padding(.top, 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(trackSnapshot?.accessibilitySummary ?? displayState.stateTitle)
    }

    // MARK: - Header Row

    private var hasPrescribedSegment: Bool {
        let hasTitle = !(displayState.segmentTitle ?? "").isEmpty
        let hasRemaining = !(displayState.segmentRemainingFormatted ?? "").isEmpty
        return hasTitle || hasRemaining
    }

    private var segmentSublineText: String? {
        let parts = [displayState.segmentIndexLabel, displayState.nextSegmentLabel]
            .compactMap { value -> String? in
                guard let value, !value.isEmpty else { return nil }
                return value
            }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var headerRow: some View {
        VStack(spacing: 3) {
            if hasPrescribedSegment {
                HStack(spacing: 4) {
                    if let title = displayState.segmentTitle, !title.isEmpty {
                        Text(title)
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }

                    Spacer(minLength: 4)

                    if let remaining = displayState.segmentRemainingFormatted, !remaining.isEmpty {
                        Text(remaining)
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Color(token: activeAuraToken == .neutral ? .electricBlue : activeAuraToken))
                    }
                }

                if segmentSublineText != nil || !(displayState.activeBlockBadge ?? "").isEmpty {
                    HStack(spacing: 4) {
                        if let subline = segmentSublineText {
                            Text(subline)
                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }

                        Spacer(minLength: 2)

                        if let badge = displayState.activeBlockBadge, !badge.isEmpty {
                            HStack(spacing: 2) {
                                Text(badge.uppercased())
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                                if let blockRem = displayState.activeBlockRemainingFormatted, !blockRem.isEmpty {
                                    Text(blockRem)
                                        .monospacedDigit()
                                }
                            }
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .foregroundStyle(Color(token: activeAuraToken))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Color.white.opacity(0.12))
                            .clipShape(Capsule())
                        }
                    }
                }
            } else if displayState.isCalibrating {
                HStack {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(WatchColor.calibratingBlue)
                            .frame(width: 7, height: 7)
                        Text("BASELINE")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(WatchColor.calibratingBlue)
                    }
                    Spacer()
                    Text(displayState.calibrationProgressFormatted)
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                GeometryReader { barGeo in
                    let progress = min(max(displayState.calibrationProgress ?? 0.0, 0.0), 1.0)
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.white.opacity(0.12))
                            .frame(height: 3.5)
                        Capsule()
                            .fill(WatchColor.calibratingBlue)
                            .frame(width: barGeo.size.width * CGFloat(progress), height: 3.5)
                    }
                }
                .frame(height: 3.5)
            } else {
                HStack(spacing: 6) {
                    if let badge = displayState.activeBlockBadge, !badge.isEmpty {
                        HStack(spacing: 3) {
                            Text(badge.uppercased())
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .foregroundStyle(Color(token: activeAuraToken))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                            if let remaining = displayState.activeBlockRemainingFormatted, !remaining.isEmpty {
                                Text(remaining)
                                    .font(.system(size: 12, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background(Color.white.opacity(0.12))
                                    .clipShape(Capsule())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .layoutPriority(1)
                    } else {
                        Text(trackSnapshot?.lapHeaderLabel ?? "Lap 1 • 0/400m")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .layoutPriority(1)
                    }

                    Spacer(minLength: 4)

                    Text(trackSnapshot?.totalDistanceFormatted ?? displayState.elapsedTimeFormatted)
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .layoutPriority(2)
                }
            }
        }
        .padding(.trailing, 8)
    }

    // MARK: - 3D Perspective Track Area

    private var track3DArea: some View {
        ZStack {
            GeometryReader { geo in
                let width = geo.size.width
                let height = geo.size.height
                let rect = CGRect(x: 0, y: 0, width: width, height: height)

                ZStack {
                    // Stadium track baseline oval (~94% width)
                    StadiumTrackShape()
                        .stroke(Color.white.opacity(0.18), style: StrokeStyle(lineWidth: 4.5, lineCap: .round))

                    // Start / Finish line at top-center (progress 0.0)
                    let finishPos = Self.ovalPoint(progress: 0.0, in: rect)
                    Rectangle()
                        .fill(Color.white.opacity(0.40))
                        .frame(width: 2.5, height: 8)
                        .position(finishPos)

                    // Ghost pacer dot (outdoors when calibrated and available)
                    if !displayState.isCalibrating,
                       let snapshot = trackSnapshot,
                       snapshot.isGhostVisible,
                       let ghostProgress = snapshot.ghostProgress {
                        let ghostPos = Self.ovalPoint(progress: ghostProgress, in: rect)

                        ZStack {
                            Circle()
                                .fill(Color.white.opacity(0.20))
                                .frame(width: 12, height: 12)
                            Circle()
                                .stroke(Color.white.opacity(0.70), lineWidth: 1.5)
                                .frame(width: 10, height: 10)
                        }
                        .position(ghostPos)
                    }

                    // Glowing biometric runner dot
                    let runnerProgress = trackSnapshot?.lapProgress ?? 0.0
                    let runnerPos = Self.ovalPoint(progress: runnerProgress, in: rect)

                    ZStack {
                        Circle()
                            .fill(runnerColor.opacity(0.40))
                            .frame(width: 22, height: 22)
                            .blur(radius: 3)

                        Circle()
                            .fill(runnerColor)
                            .frame(width: 12, height: 12)

                        Circle()
                            .fill(.white)
                            .frame(width: 4.5, height: 4.5)
                    }
                    .position(runnerPos)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .rotation3DEffect(.degrees(34), axis: (x: 1, y: 0, z: 0))
            }

            if let snapshot = trackSnapshot, let primary = snapshot.centerPrimaryLabel {
                let hudColor = Color(token: snapshot.centerAccentToken ?? activeAuraToken)
                VStack(spacing: 1) {
                    if let secondary = snapshot.centerSecondaryLabel, !secondary.isEmpty {
                        Text(secondary.uppercased())
                            .font(.system(size: 8.5, weight: .bold, design: .rounded))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    Text(primary)
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(hudColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .padding(.horizontal, 12)
                .allowsHitTesting(false)
            }
        }
    }

    // MARK: - Compact Metrics Strip

    private var bottomMetricsStrip: some View {
        HStack(spacing: 0) {
            compactStatColumn(
                label: "PACE",
                value: displayState.filteredPaceFormatted(useMetric: useMetricSystem),
                color: WatchColor.pace
            )
            Divider().frame(height: 18).opacity(0.20)
            compactStatColumn(
                label: "CADENCE",
                value: displayState.filteredCadenceFormatted,
                color: WatchColor.cadence
            )
            Divider().frame(height: 18).opacity(0.20)
            compactStatColumn(
                label: "HR",
                value: displayState.filteredHeartRateFormatted,
                color: WatchColor.heartRate
            )
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 4)
        .background(Color.white.opacity(0.07))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func compactStatColumn(label: String, value: String, color: Color) -> some View {
        VStack(spacing: 1) {
            Text(label)
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .tracking(0.5)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }
}
