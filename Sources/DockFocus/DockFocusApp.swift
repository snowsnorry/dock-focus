import SwiftUI
import ServiceManagement
import UniformTypeIdentifiers
import FocusCore

func localized(_ key: String) -> String {
    Bundle.main.localizedString(forKey: key, value: nil, table: nil)
}

@main
struct DockFocusApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            Text("DockFocus · " + model.statusTitle)
            Text(String(format: localized("Displays: %d"), model.displayCount))
            Divider()
            Button(model.paused ? localized("Resume") : localized("Pause")) { model.togglePause() }
            Button(localized("Settings…")) { model.showSettings() }
                .keyboardShortcut(",")
            Divider()
            Button(localized("Quit DockFocus")) { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        } label: {
            Image(nsImage: model.trusted ? MenuBarIcon.normal : MenuBarIcon.needsAccess)
                .renderingMode(.template)
                .accessibilityLabel("DockFocus")
        }
    }
}

@MainActor
final class AppModel: NSObject, ObservableObject {
    @Published private(set) var paused = false
    @Published private(set) var trusted = false
    @Published private(set) var displayCount = 0
    @Published private(set) var login = SMAppService.mainApp.status
    @Published private(set) var exclusions = UserDefaults.standard.dictionary(forKey: "exclusions") as? [String:String] ?? [:]
    @Published var errorMessage: String?
    @Published private(set) var monitoring = false

    private let monitor = DockClickMonitor()
    private var settingsWindow: NSWindow?

    var status: MonitorStatus {
        MonitorStatus(displayCount: displayCount, paused: paused, trusted: trusted)
    }

    var statusTitle: String {
        switch status {
        case .active: localized(monitoring ? "Active" : "Monitor unavailable")
        case .paused: localized("Paused")
        case .waiting: localized("Waiting for another display")
        case .needsAccess: localized("Accessibility required")
        }
    }

    override init() {
        super.init()
        let center = NotificationCenter.default
        for notification in [NSApplication.didChangeScreenParametersNotification,
                             NSApplication.didBecomeActiveNotification] {
            center.addObserver(self, selector: #selector(refresh), name: notification, object: nil)
        }
        let workspace = NSWorkspace.shared.notificationCenter
        for notification in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            workspace.addObserver(self, selector: #selector(refresh), name: notification, object: nil)
        }
        refresh()
        // Accessibility can be granted or revoked while the accessory app stays inactive.
        let timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.trusted != AXIsProcessTrusted() || self.settingsWindow?.isVisible == true {
                    self.refresh()
                }
            }
        }
        timer.tolerance = 0.5
        if !trusted && !UserDefaults.standard.bool(forKey: "shownSetup") {
            DispatchQueue.main.async { [weak self] in self?.showSettings() }
        }
    }

    @objc func refresh() {
        let screens = NSScreen.screens.compactMap { screen -> CGRect? in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            else { return nil }
            return CGDisplayBounds(number.uint32Value)
        }
        if displayCount != screens.count { displayCount = screens.count }
        let permission = AXIsProcessTrusted()
        if trusted != permission { trusted = permission }
        let state = SMAppService.mainApp.status
        if login != state { login = state }
        monitor.configure(displays: screens, exclusions: Set(exclusions.keys), enabled: status == .active)
        if monitoring != monitor.running { monitoring = monitor.running }
    }

    func togglePause() {
        paused.toggle()
        refresh()
    }

    func showSettings() {
        refresh()
        if settingsWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: self)))
            window.title = localized("DockFocus Settings")
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
        UserDefaults.standard.set(true, forKey: "shownSetup")
    }

    func requestAccess() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func setLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch { errorMessage = error.localizedDescription }
        refresh()
    }

    func addExclusions() {
        guard let settingsWindow else { return }
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        panel.prompt = localized("Exclude")
        panel.beginSheetModal(for: settingsWindow) { [weak self] result in
            guard result == .OK, let self else { return }
            for url in panel.urls {
                guard let id = Bundle(url: url)?.bundleIdentifier else {
                    self.errorMessage = localized("The selected application has no bundle identifier.")
                    continue
                }
                self.exclusions[id] = FileManager.default.displayName(atPath: url.path)
            }
            self.saveExclusions()
        }
    }

    func removeExclusion(_ id: String) {
        exclusions.removeValue(forKey: id)
        saveExclusions()
    }

    private func saveExclusions() {
        UserDefaults.standard.set(exclusions, forKey: "exclusions")
        refresh()
    }
}
