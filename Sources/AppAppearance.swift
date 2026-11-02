import AppKit
import Observation

@MainActor @Observable final class AppAppearance {
    private(set) var showInMenuBar: Bool
    private(set) var showInDock: Bool
    private let defaults: UserDefaults
    private let applyDockVisibility: @MainActor (Bool) -> Void

    init(defaults: UserDefaults = .standard,
         applyDockVisibility: @escaping @MainActor (Bool) -> Void = {
             NSApp.setActivationPolicy($0 ? .regular : .accessory)
         }) {
        self.defaults = defaults
        self.applyDockVisibility = applyDockVisibility
        showInMenuBar = defaults.object(forKey: "showInMenuBar") as? Bool ?? true
        showInDock = defaults.object(forKey: "showInDock") as? Bool ?? false
    }

    func apply() { applyDockVisibility(showInDock) }

    func setMenuBarVisible(_ visible: Bool) {
        showInMenuBar = visible
        defaults.set(visible, forKey: "showInMenuBar")
    }

    func setDockVisible(_ visible: Bool) {
        showInDock = visible
        defaults.set(visible, forKey: "showInDock")
        apply()
    }
}
