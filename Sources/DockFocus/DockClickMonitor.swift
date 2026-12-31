import AppKit
import FocusCore
import OSLog

@MainActor
final class DockClickMonitor: NSObject {
    private struct Pending {
        let id: String
        let released: TimeInterval
        let display: CGRect
        var gate: ActivationGate
    }

    private var previousApp: String?
    private var pending: Pending?
    private var processingPID: pid_t?
    private var localToken: Any?
    private var token: Any?
    private var clicks = ClickState()
    private var lookup: Task<String?, Never>?
    private var operation: Task<Void, Never>?
    private var displays = [CGRect]()
    private var exclusions = Set<String>()
    private let logger = Logger(subsystem: "com.ofilippov.DockFocus", category: "Focus")
    private let buttons: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseDragged, .leftMouseUp,
                                                  .rightMouseDown, .otherMouseDown]
    private let modifiers: NSEvent.ModifierFlags = [.shift, .control, .option, .command, .function]

    var running: Bool { token != nil }

    func configure(displays: [CGRect], exclusions: Set<String>, enabled: Bool) {
        let needed = enabled && displays.count > 1
        guard self.displays != displays || self.exclusions != exclusions || running != needed else { return }
        cancel()
        self.displays = displays
        self.exclusions = exclusions
        if let token {
            NSEvent.removeMonitor(token)
            self.token = nil
        }
        if let localToken {
            NSEvent.removeMonitor(localToken)
            self.localToken = nil
        }
        let center = NSWorkspace.shared.notificationCenter
        center.removeObserver(self, name: NSWorkspace.didActivateApplicationNotification, object: nil)
        guard needed else { return }
        center.addObserver(self, selector: #selector(activationChanged),
                           name: NSWorkspace.didActivateApplicationNotification, object: nil)
        localToken = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            MainActor.assumeIsolated { self?.cancel() }
            return event
        }
        token = NSEvent.addGlobalMonitorForEvents(matching: buttons) { [weak self] event in
            MainActor.assumeIsolated { self?.receive(event) }
        }
    }

    func cancel() {
        pending = nil
        processingPID = nil
        clicks.cancel()
        lookup?.cancel()
        lookup = nil
        operation?.cancel()
        operation = nil
    }

    private func receive(_ event: NSEvent) {
        guard let point = event.cgEvent?.location else { cancel(); return }
        let plain = event.modifierFlags.intersection(modifiers).isEmpty
        switch event.type {
        case .leftMouseDown:
            cancel()
            guard let press = clicks.begin(at: point, time: event.timestamp, displays: displays,
                                           ordinary: plain),
                  let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first
            else { return }
            let pid = dock.processIdentifier
            previousApp = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            let ignored = exclusions
            lookup = Task.detached(priority: .userInitiated) {
                guard !Task.isCancelled, let id = Accessibility.dockItem(at: press.position, dockPID: pid),
                      !ignored.contains(id) else { return nil }
                // Establish the AX connection while the button is down. Window state
                // and z-order are read only after release.
                if let target = NSRunningApplication.runningApplications(withBundleIdentifier: id).first {
                    _ = Accessibility.value(Accessibility.application(target.processIdentifier), kAXRoleAttribute)
                }
                return id
            }
        case .leftMouseUp:
            guard let press = clicks.finish(at: point, time: event.timestamp, ordinary: plain),
                  let lookup else { cancel(); return }
            self.lookup = nil
            let released = event.timestamp
            operation = Task { [weak self] in
                guard let bundleID = await lookup.value, !Task.isCancelled,
                      let self, self.clicks.generation == press.id
                else { return }
                // Yield to Dock once, even when the app was already frontmost.
                let elapsed = ProcessInfo.processInfo.systemUptime - released
                if elapsed < 0.012 {
                    try? await Task.sleep(for: .milliseconds(12 - elapsed * 1000))
                }
                guard !Task.isCancelled, self.clicks.generation == press.id else { return }
                self.pending = Pending(id: bundleID, released: released, display: press.display,
                                       gate: ActivationGate(expected: bundleID, previous: self.previousApp))
                self.activationChanged()
            }
        default:
            cancel()
        }
    }

    @objc private func activationChanged() {
        let app = NSWorkspace.shared.frontmostApplication
        if let processingPID, app?.processIdentifier != processingPID {
            cancel()
            return
        }
        guard var click = pending else { return }
        pending = nil
        switch click.gate.receive(active: app?.bundleIdentifier,
                                  elapsed: ProcessInfo.processInfo.systemUptime - click.released) {
        case .wait:
            pending = click
        case .discard:
            break
        case .evaluate:
            guard let app, let request = FocusRequest(applicationID: click.id, frontmostID: app.bundleIdentifier,
                                                       pid: app.processIdentifier, excluded: exclusions,
                                                       released: click.released) else { return }
            processingPID = request.pid
            operation = Task { [weak self] in
                guard !Task.isCancelled else { return }
                await self?.apply(request, display: click.display)
            }
        }
    }

    private func apply(_ request: FocusRequest, display: CGRect) async {
        let worker = Task.detached(priority: .userInitiated) {
            Accessibility.focus(pid: request.pid, display: display) {
                request.isCurrent(frontmostPID: NSWorkspace.shared.frontmostApplication?.processIdentifier,
                                  now: ProcessInfo.processInfo.systemUptime, cancelled: Task.isCancelled)
            }
        }
        let result = await withTaskCancellationHandler(operation: { await worker.value },
                                                       onCancel: { worker.cancel() })
        let ms = Int((ProcessInfo.processInfo.systemUptime - request.released) * 1000)
        logger.info("\(result, privacy: .public) after \(ms) ms")
    }
}
