import SwiftUI
import HealthKit

struct PermissionsSyncSectionView: View {
    let runRecords: [RunRecord]
    var onForceSync: ((Bool) async -> Void)?

    @State private var healthAuthStatus: String = "Checking..."
    @State private var canRequestHealth: Bool = false
    @State private var showHealthSettingsAlert = false

    var body: some View {
        Section(
            header: Text("Permissions & Sync"),
            footer: VStack(alignment: .leading, spacing: 6) {
                Text("Tap a permission to request access directly in the app.")
                HStack(spacing: 6) {
                    Image(systemName: "heart.fill")
                        .foregroundColor(.pink)
                    Text("Works with Apple Health")
                    Text("•")
                    Image(systemName: "lock.shield.fill")
                        .foregroundColor(Color(red: 0.0, green: 0.8, blue: 0.65))
                    Text("Analyzed on-device with Apple Intelligence")
                }
                .font(.caption2)
                .foregroundColor(.secondary)
                .padding(.top, 2)
            }
        ) {
            Button(action: {
                Task {
                    let prevStatus = try? await HealthKitManager.shared.getRequestStatusForAuthorization()
                    do {
                        try await HealthKitManager.shared.requestAuthorization()
                        await updateHealthKitStatus()
                        if let onForceSync = onForceSync {
                            await onForceSync(false)
                        }
                    } catch {
                        print("Health authorization error: \(error.localizedDescription)")
                    }

                    if prevStatus == .unnecessary {
                        showHealthSettingsAlert = true
                    }
                }
            }) {
                HStack(spacing: 12) {
                    Image(systemName: "heart.fill")
                        .foregroundColor(.red)
                        .font(.title3)
                    Text("Apple Health Data")
                        .foregroundColor(.primary)
                    Spacer()
                    Text(healthAuthStatus)
                        .font(.subheadline.bold())
                        .foregroundColor(healthAuthStatus == "Connected" ? Color(red: 0.1, green: 0.6, blue: 0.6) : (healthAuthStatus == "Not Connected" ? .orange : .secondary))
                }
            }
            .alert("Apple Health Permissions", isPresented: $showHealthSettingsAlert) {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("You have already been prompted for Apple Health permissions. If you are missing data, please go to the iOS Settings app to review your Runalyst Health permissions.")
            }
        }
        .task {
            await refreshPermissions()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            Task {
                await refreshPermissions()
            }
        }
    }

    private func refreshPermissions() async {
        await updateHealthKitStatus()
    }

    private func updateHealthKitStatus() async {
        guard HealthKitManager.shared.isHealthDataAvailable() else {
            await MainActor.run {
                self.healthAuthStatus = "Unavailable"
                self.canRequestHealth = false
            }
            return
        }

        do {
            let status = try await HealthKitManager.shared.getRequestStatusForAuthorization()
            await MainActor.run {
                switch status {
                case .shouldRequest:
                    self.healthAuthStatus = "Not Connected"
                    self.canRequestHealth = true
                case .unnecessary:
                    self.healthAuthStatus = runRecords.isEmpty ? "Manage" : "Connected"
                    self.canRequestHealth = false
                case .unknown:
                    self.healthAuthStatus = "Manage"
                    self.canRequestHealth = false
                @unknown default:
                    self.healthAuthStatus = "Manage"
                    self.canRequestHealth = false
                }
            }
        } catch {
            await MainActor.run {
                self.healthAuthStatus = runRecords.isEmpty ? "Manage" : "Connected"
                self.canRequestHealth = false
            }
        }
    }
}
