import CoreGraphics
import Foundation

public struct WindowInfo: Equatable, Sendable {
    public let pid: Int32
    public let frame: CGRect
    public let layer: Int
    public let alpha: Double

    public init(pid: Int32, frame: CGRect, layer: Int = 0, alpha: Double = 1) {
        self.pid = pid
        self.frame = frame
        self.layer = layer
        self.alpha = alpha
    }
}

public enum WindowSelector {
    // All coordinates are global Quartz points, including on Retina displays.
    public static func needsCorrection(focused: CGRect?, display: CGRect) -> Bool {
        guard let focused, !focused.isEmpty, !display.isEmpty else { return false }
        return focused.intersection(display).isEmpty
    }

    public static func target(pid: Int32, display: CGRect, focused: CGRect?,
                              frontToBack: [WindowInfo]) -> CGRect? {
        guard needsCorrection(focused: focused, display: display) else { return nil }
        return frontToBack.first {
            $0.pid == pid && $0.layer == 0 && $0.alpha > 0 &&
            !$0.frame.intersection(display).isEmpty
        }?.frame
    }

    // AX and WindowServer can round edges differently. Never break ties by AX order.
    public static func matches(_ frame: CGRect, _ target: CGRect) -> Bool {
        abs(frame.minX - target.minX) <= 1 && abs(frame.minY - target.minY) <= 1 &&
        abs(frame.maxX - target.maxX) <= 1 && abs(frame.maxY - target.maxY) <= 1
    }

    // Test the part of the window on the clicked display, even for a spanning window.
    public static func hitPoint(target: CGRect, display: CGRect) -> CGPoint? {
        let visible = target.intersection(display)
        guard !visible.isEmpty else { return nil }
        return CGPoint(x: visible.midX, y: visible.midY)
    }

    public static func acceptsHit(_ hit: WindowInfo, pid: Int32, target: CGRect, display: CGRect) -> Bool {
        guard let point = hitPoint(target: target, display: display) else { return false }
        return hit.pid == pid && hit.frame.contains(point) && matches(hit.frame, target)
    }

    public static func uniqueMatch(_ target: CGRect, frames: [CGRect]) -> Int? {
        let matches = frames.indices.filter { self.matches(frames[$0], target) }
        return matches.count == 1 ? matches.first : nil
    }
}

public struct ClickState: Sendable {
    public struct Press: Sendable {
        public let position: CGPoint
        public let display: CGRect
        public let time: TimeInterval
        public let id: UInt64
    }

    public private(set) var generation: UInt64 = 0
    private var press: Press?
    public init() {}

    public mutating func cancel() {
        generation &+= 1
        press = nil
    }

    public mutating func begin(at point: CGPoint, time: TimeInterval, displays: [CGRect],
                               ordinary: Bool) -> Press? {
        cancel()
        guard ordinary, displays.count > 1, let screen = displays.first(where: { $0.contains(point) })
        else { return nil }
        press = Press(position: point, display: screen, time: time, id: generation)
        return press
    }

    public mutating func finish(at point: CGPoint, time: TimeInterval, ordinary: Bool) -> Press? {
        defer { press = nil }
        guard let press, ordinary, time >= press.time, time - press.time < 0.5,
              press.display.contains(point), hypot(point.x - press.position.x,
                                                   point.y - press.position.y) <= 5 else {
            cancel()
            return nil
        }
        return press
    }
}

public enum MonitorStatus: Equatable, Sendable {
    case waiting, paused, needsAccess, active

    public init(displayCount: Int, paused: Bool, trusted: Bool) {
        if paused { self = .paused }
        else if displayCount < 2 { self = .waiting }
        else if !trusted { self = .needsAccess }
        else { self = .active }
    }
}

public struct FocusRequest: Sendable {
    // Chrome can spend more than 200 ms handling a Dock reopen. This is a
    // deadline for the single operation, never a delay before sending it.
    public static let lifetime: TimeInterval = 0.30
    public let applicationID: String
    public let released: TimeInterval
    public let pid: Int32

    public init?(applicationID: String, frontmostID: String?, pid: Int32,
                 excluded: Set<String>, released: TimeInterval) {
        guard !applicationID.isEmpty, applicationID == frontmostID,
              !excluded.contains(applicationID) else { return nil }
        self.applicationID = applicationID
        self.pid = pid
        self.released = released
    }

    public func isCurrent(frontmostPID: Int32?, now: TimeInterval, cancelled: Bool) -> Bool {
        !cancelled && pid == frontmostPID && (0..<Self.lifetime).contains(now - released)
    }
}

// A Dock activation and a mouse-up can arrive in either order. Consume the
// operation only once, without polling the process or retrying window selection.
public struct ActivationGate: Sendable {
    private let expected: String
    private let previous: String?
    private var done = false

    public enum Decision: Sendable { case wait, evaluate, discard }

    public init(expected: String, previous: String?) {
        self.expected = expected
        self.previous = previous
    }

    public mutating func receive(active: String?, elapsed: TimeInterval) -> Decision {
        guard !done else { return .discard }
        if elapsed >= 0, elapsed < FocusRequest.lifetime {
            if active == expected {
                done = true
                return .evaluate
            }
            if previous != expected && (active == previous || active == nil || active == "com.apple.dock") {
                return .wait
            }
        }
        done = true
        return .discard
    }
}
