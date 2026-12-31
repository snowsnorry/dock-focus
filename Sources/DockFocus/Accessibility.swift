import AppKit
import FocusCore

enum Accessibility {
    static func application(_ pid: pid_t, timeout: Float = 0.08) -> AXUIElement {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, timeout)
        return app
    }

    static func value(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &result) == .success
        else { return nil }
        return result
    }

    static func element(_ parent: AXUIElement, _ key: String) -> AXUIElement? {
        guard let result = value(parent, key), CFGetTypeID(result) == AXUIElementGetTypeID()
        else { return nil }
        return (result as! AXUIElement)
    }

    static func frame(_ window: AXUIElement) -> CGRect? {
        guard let position = value(window, kAXPositionAttribute),
              let size = value(window, kAXSizeAttribute),
              CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID()
        else { return nil }
        var rect = CGRect.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &rect.origin),
              AXValueGetValue(size as! AXValue, .cgSize, &rect.size), !rect.isEmpty
        else { return nil }
        return rect
    }

    static func dockItem(at point: CGPoint, dockPID: pid_t) -> String? {
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(application(dockPID), Float(point.x),
                                                Float(point.y), &hit) == .success,
              let hit, value(hit, kAXSubroleAttribute) as? String == kAXApplicationDockItemSubrole,
              let url = value(hit, kAXURLAttribute) as? URL, url.isFileURL
        else { return nil }
        return Bundle(url: url)?.bundleIdentifier
    }

    static func onScreenWindows(pid: pid_t) -> [WindowInfo] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let records = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]]
        return (records ?? []).compactMap { item in
            guard item[kCGWindowOwnerPID as String] as? pid_t == pid,
                  let layer = item[kCGWindowLayer as String] as? Int,
                  let bounds = item[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return WindowInfo(pid: pid, frame: frame, layer: layer,
                              alpha: item[kCGWindowAlpha as String] as? Double ?? 1)
        }
    }

    // A hit on the topmost window identifies it even when multiple maximized
    // windows have identical frames. Chrome typically returns a child AXWebArea.
    private static func windowAtPoint(in app: AXUIElement, point: CGPoint) -> AXUIElement? {
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &hit) == .success,
              let hit else { return nil }
        if value(hit, kAXRoleAttribute) as? String == kAXWindowRole { return hit }
        return element(hit, kAXWindowAttribute)
    }

    // Apps without usable AX hit testing still need a unique geometry match.
    private static func uniqueWindow(in app: AXUIElement, target: CGRect,
                                     current: () -> Bool) -> AXUIElement? {
        guard current(), let windows = value(app, kAXWindowsAttribute) as? [AXUIElement]
        else { return nil }
        var candidates: [(AXUIElement, CGRect)] = []
        for window in windows {
            guard current() else { return nil }
            guard let bounds = frame(window),
                  WindowSelector.matches(bounds, target),
                  value(window, kAXMinimizedAttribute) as? Bool == false else { continue }
            candidates.append((window, bounds))
        }
        guard let index = WindowSelector.uniqueMatch(target, frames: candidates.map { $0.1 })
        else { return nil }
        return candidates[index].0
    }

    static func focus(pid: pid_t, display: CGRect, current: () -> Bool) -> String {
        // The focused-window query can block while Chrome handles the Dock click.
        // Let that one query finish, subject to the overall request deadline.
        let app = application(pid, timeout: 0.25)
        guard current() else { return "cancelled before window query" }
        guard let active = element(app, kAXFocusedWindowAttribute),
              let original = frame(active) else { return "no focused window" }
        guard WindowSelector.needsCorrection(focused: original, display: display)
        else { return "already local" }
        guard current() else { return "cancelled before window list" }
        guard let target = WindowSelector.target(pid: pid, display: display, focused: original,
                                                 frontToBack: onScreenWindows(pid: pid)),
              let point = WindowSelector.hitPoint(target: target, display: display)
        else { return "no target" }
        guard current() else { return "cancelled before hit test" }
        let hit = windowAtPoint(in: app, point: point)
        guard let window = hit ?? uniqueWindow(in: app, target: target, current: current)
        else { return "ambiguous or missing AX match" }
        var owner: pid_t = 0
        guard !CFEqual(window, active), AXUIElementGetPid(window, &owner) == .success,
              let bounds = frame(window),
              WindowSelector.acceptsHit(WindowInfo(pid: owner, frame: bounds), pid: pid,
                                        target: target, display: display),
              value(window, kAXMinimizedAttribute) as? Bool == false
        else { return "inconsistent AX target" }
        var writable: DarwinBoolean = false
        let canSetMain = AXUIElementIsAttributeSettable(window, kAXMainAttribute as CFString,
                                                         &writable) == .success && writable.boolValue
        guard let stillFocused = element(app, kAXFocusedWindowAttribute),
              CFEqual(stillFocused, active), frame(active) == original,
              frame(window) == bounds, current() else { return "cancelled" }
        // One operation only. Chromium exposes AXMain, but AXFocusedWindow is read-only.
        let result = canSetMain
            ? AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
            : AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        return "request \(canSetMain ? "main" : "raise") via \(hit == nil ? "frame" : "hit") result \(result.rawValue)"
    }
}
