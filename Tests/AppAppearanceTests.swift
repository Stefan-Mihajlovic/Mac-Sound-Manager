import Foundation

@main struct AppAppearanceTests {
    @MainActor static func main() {
        let suite = "MacSoundManager.AppearanceTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var dockChanges: [Bool] = []
        let appearance = AppAppearance(defaults: defaults) { dockChanges.append($0) }
        precondition(appearance.showInMenuBar && !appearance.showInDock)
        appearance.apply()
        precondition(dockChanges == [false])
        appearance.setDockVisible(true)
        appearance.setMenuBarVisible(false)
        let restored = AppAppearance(defaults: defaults) { dockChanges.append($0) }
        precondition(restored.showInDock && !restored.showInMenuBar)
        restored.apply()
        precondition(dockChanges == [false, true, true])
        restored.setDockVisible(false)
        precondition(!restored.showInMenuBar && !restored.showInDock)
        restored.setMenuBarVisible(true)
        let final = AppAppearance(defaults: defaults) { _ in }
        precondition(final.showInMenuBar && !final.showInDock)
        print("Appearance checks passed: defaults, immediate Dock policy, independent toggles and persistence.")
    }
}
