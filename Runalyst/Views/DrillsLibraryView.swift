import SwiftUI
import SwiftData

struct DrillsLibraryView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Query(sort: \RunRecord.date, order: .reverse) private var runRecords: [RunRecord]
    @State private var selectedCategory: String = "All"

    @AppStorage("dashboardTimeRange") private var dashboardTimeRange: String = "30 Days"
    @AppStorage("minimumRunDistance") private var minimumRunDistance: Double = 1.0
    @AppStorage("useMetricSystem") private var useMetricSystem: Bool = Locale.current.measurementSystem == .metric
    @AppStorage("preferredWorkoutIsIndoor") private var preferredWorkoutIsIndoor: Bool = false
    @AppStorage("trainingGoal") private var trainingGoal: String = "Base Building"

    @State private var activeReadoutItem: ActiveDrillReadoutItem?

    let categories = ["All", "Foundation", "Threshold", "Speed"]

    private var filteredRunRecords: [RunRecord] {
        let minDistanceInMeters = useMetricSystem ? (minimumRunDistance * 1000.0) : (minimumRunDistance * 1609.344)
        var filtered = runRecords.filter { $0.totalDistanceMeters >= (minDistanceInMeters - 0.01) }
        let now = Date()
        if dashboardTimeRange == "7 Days", let limit = Calendar.current.date(byAdding: .day, value: -7, to: now) {
            filtered = filtered.filter { $0.date >= limit }
        } else if dashboardTimeRange == "30 Days", let limit = Calendar.current.date(byAdding: .day, value: -30, to: now) {
            filtered = filtered.filter { $0.date >= limit }
        }
        return filtered
    }

    private var dailyState: DailyTrainingState {
        let profile = RunnerProfile.compute(from: runRecords, trainingGoal: trainingGoal)
        return DailyTrainingStateStore.shared.resolveState(
            runRecords: runRecords,
            activeGoal: trainingGoal,
            experienceLevel: profile.experienceLevel,
            useMetric: useMetricSystem,
            userHeightCm: profile.userHeightCm
        )
    }

    private var baselineCadence: Int? {
        dailyState.activeSession.athleteBaselineCadence
    }

    @ViewBuilder
    private func drillCard(for drillId: PreRunDrillId, title: String? = nil, target: String? = nil) -> some View {
        DrillPrimerCardView(
            drillId: drillId,
            customTitle: title,
            customTarget: target,
            readinessState: .productive,
            baselineCadence: baselineCadence,
            onStart: handleStartDrill
        )
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {

                // Run Environment Selector (Outdoor vs Indoor Treadmill)
                HStack(spacing: 10) {
                    Label(
                        preferredWorkoutIsIndoor ? "Indoor (Treadmill)" : "Outdoor (GPS)",
                        systemImage: preferredWorkoutIsIndoor ? "figure.run.square.stack" : "sun.max.fill"
                    )
                    .font(.caption.bold())
                    .foregroundColor(preferredWorkoutIsIndoor ? .purple : .blue)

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
                .liquidGlass(cornerRadius: 14, padding: 12)
                .padding(.horizontal)

                // Category Picker Strip
                PillFilterStrip(categories: categories, selectedCategory: $selectedCategory)
                    .padding(.top, 2)

                // Section 1: Foundation & Recovery Primers
                if selectedCategory == "All" || selectedCategory == "Foundation" {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Foundation & Recovery Primers")
                            .font(.headline)
                            .foregroundColor(.primary)
                            .padding(.horizontal)

                        if horizontalSizeClass == .regular {
                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)], spacing: 16) {
                                drillCard(for: .recoveryJog, title: "Recovery Jog", target: "Zone 1 HR")
                                drillCard(for: .zone2Run, title: "Zone 2 Run", target: "Zone 2 HR")
                            }
                            .padding(.horizontal)
                        } else {
                            drillCard(for: .recoveryJog, title: "Recovery Jog", target: "Zone 1 HR")
                                .padding(.horizontal)

                            drillCard(for: .zone2Run, title: "Zone 2 Run", target: "Zone 2 HR")
                                .padding(.horizontal)
                        }
                    }
                }

                // Section 2: Speed & Efficiency Primers
                if selectedCategory == "All" || selectedCategory == "Speed" {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Speed & Efficiency Primers")
                            .font(.headline)
                            .foregroundColor(.primary)
                            .padding(.horizontal)

                        if horizontalSizeClass == .regular {
                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)], spacing: 16) {
                                drillCard(for: .cadencePyramids)
                                drillCard(for: .strides)
                                drillCard(for: .neuromuscularPrimer)
                                drillCard(for: .hillBounds)
                            }
                            .padding(.horizontal)
                        } else {
                            drillCard(for: .cadencePyramids)
                                .padding(.horizontal)

                            drillCard(for: .strides)
                                .padding(.horizontal)

                            drillCard(for: .neuromuscularPrimer)
                                .padding(.horizontal)

                            drillCard(for: .hillBounds)
                                .padding(.horizontal)
                        }
                    }
                }

                // Section 3: Threshold & Form Primers
                if selectedCategory == "All" || selectedCategory == "Threshold" {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Threshold & Form Primers")
                            .font(.headline)
                            .foregroundColor(.primary)
                            .padding(.horizontal)

                        if horizontalSizeClass == .regular {
                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)], spacing: 16) {
                                drillCard(for: .rhythmIntervals)
                                drillCard(for: .tempoSurges)
                                drillCard(for: .fartlekPrimer)
                            }
                            .padding(.horizontal)
                        } else {
                            drillCard(for: .rhythmIntervals)
                                .padding(.horizontal)

                            drillCard(for: .tempoSurges)
                                .padding(.horizontal)

                            drillCard(for: .fartlekPrimer)
                                .padding(.horizontal)
                        }
                    }
                }
            }
            .frame(maxWidth: horizontalSizeClass == .regular ? 1040 : .infinity)
            .frame(maxWidth: .infinity)
            .padding(.vertical)
        }
        .sheet(item: $activeReadoutItem) { item in
            DrillInterstitialReadoutView(
                readout: item.readout,
                prescriptionDTO: item.dto
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .background(Color(UIColor.systemGroupedBackground).ignoresSafeArea())
        .navigationTitle("🏃 Runs & Drills")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func handleStartDrill(dto: DrillPrescriptionDTO) {
        activeReadoutItem = ActiveDrillReadoutItem.fromPrescription(dto: dto)
    }
}
