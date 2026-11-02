import SwiftUI
import ServiceManagement

struct SettingsView: View {
    let appearance: AppAppearance
    @State private var launchAtLogin = false
    @State private var needsApproval = false
    @State private var error: String?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Form {
            Section {
                Toggle("Show in menu bar", isOn: Binding(
                    get: { appearance.showInMenuBar }, set: appearance.setMenuBarVisible))
                Toggle("Show in Dock", isOn: Binding(
                    get: { appearance.showInDock }, set: appearance.setDockVisible))
            } footer: {
                if !appearance.showInMenuBar && !appearance.showInDock {
                    Text("Open the app from Applications to return to the mixer.")
                }
            }
            Section {
                Toggle("Launch at login", isOn: Binding(get: { launchAtLogin }, set: setLaunchAtLogin))
                if needsApproval {
                    Button("Allow in System Settings…") { SMAppService.openSystemSettingsLoginItems() }
                }
                if let error { Text(error).foregroundStyle(.red).font(.caption) }
            } footer: {
                Text("App volumes, EQ and balance are saved automatically.")
            }
        }
        .formStyle(.grouped).frame(width: 420, height: 290)
        .onAppear(perform: refresh)
        .onChange(of: scenePhase) { _, phase in if phase == .active { refresh() } }
    }

    private func refresh() {
        let status = SMAppService.mainApp.status
        launchAtLogin = status == .enabled || status == .requiresApproval
        needsApproval = status == .requiresApproval
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            error = nil
        } catch { self.error = error.localizedDescription }
        refresh()
    }
}
