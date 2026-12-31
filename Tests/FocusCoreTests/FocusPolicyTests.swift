import CoreGraphics
import Testing
import FocusCore

private let left = CGRect(x: -1600, y: -300, width: 1600, height: 1000)
private let right = CGRect(x: 0, y: 0, width: 1728, height: 1117)
private let a = CGRect(x: -1200, y: -50, width: 900, height: 700)
private let b = CGRect(x: 90, y: 90, width: 850, height: 710)
private let c = b.offsetBy(dx: 100, dy: 80)
private func choose(_ windows: [WindowInfo], focused: CGRect? = a) -> CGRect? {
    WindowSelector.target(pid: 7, display: right, focused: focused, frontToBack: windows)
}

@Test func usesOrderAfterActivation() {
    let first = WindowInfo(pid: 7, frame: b)
    let second = WindowInfo(pid: 7, frame: c)
    #expect(choose([first,second]) == b)
    #expect(choose([second,first]) == c)
}

@Test func ignoresOtherApplicationsOverlaysAndTransparentWindows() {
    #expect(choose([.init(pid: 2, frame: b), .init(pid: 7, frame: b, layer: 3),
                    .init(pid: 7, frame: b, alpha: 0), .init(pid: 7, frame: c)]) == c)
}

@Test func preservesExistingFocus() {
    let windows = [WindowInfo(pid: 7, frame: b)]
    #expect(choose(windows, focused: nil) == nil)
    #expect(choose(windows, focused: c) == nil)
    #expect(choose(windows, focused: .zero) == nil)
    #expect(choose([], focused: a) == nil)
    #expect(choose([.init(pid: 7, frame: a)]) == nil)
}

@Test func anyPositiveOverlapCountsButTouchingDoesNot() {
    let edge = CGRect(x: -400, y: 50, width: 400, height: 400)
    let sliver = edge.offsetBy(dx: 0.5, dy: 0)
    #expect(choose([.init(pid: 7, frame: b)], focused: sliver) == nil)
    #expect(choose([.init(pid: 7, frame: b)], focused: edge) == b)
    #expect(choose([.init(pid: 7, frame: edge), .init(pid: 7, frame: sliver)]) == sliver)
}

@Test func fullscreenAndNegativeCoordinates() {
    #expect(WindowSelector.target(pid: 8, display: left, focused: b,
                                  frontToBack: [.init(pid: 8, frame: left)]) == left)
    #expect(choose([.init(pid: 7, frame: right)]) == right)
}

@Test func neverGuessBetweenSimilarWindows() {
    #expect(WindowSelector.uniqueMatch(c, frames: [b,c]) == 1)
    #expect(WindowSelector.uniqueMatch(c, frames: [b,c,c]) == nil)
    #expect(WindowSelector.uniqueMatch(c, frames: [c,c.offsetBy(dx: 0.5, dy: 0)]) == nil)
    #expect(WindowSelector.uniqueMatch(b, frames: [c]) == nil)
    #expect(WindowSelector.uniqueMatch(b, frames: [b.offsetBy(dx: 0.5, dy: 0)]) == 0)
}

@Test func consumesEachClickOnlyOnce() {
    var clicks = ClickState()
    let p = CGPoint(x: -1550, y: -100)
    let press = clicks.begin(at: p, time: 12, displays: [left,right], ordinary: true)
    #expect(press?.display == left)
    #expect(clicks.finish(at: p, time: 12.1, ordinary: true)?.id == press?.id)
    #expect(clicks.finish(at: p, time: 12.2, ordinary: true) == nil)
    clicks.cancel()
    #expect(clicks.generation != press?.id)
}

@Test func skipsSpecialClicksAndDrags() {
    var clicks = ClickState()
    let p = CGPoint(x: 40, y: 50)
    #expect(clicks.begin(at: p, time: 1, displays: [right], ordinary: true) == nil)
    #expect(clicks.begin(at: p, time: 1, displays: [left,right], ordinary: false) == nil)
    for (point,time,plain) in [(p,1.1,false), (p,2,true), (CGPoint(x: 75,y: 50),1.1,true)] {
        _ = clicks.begin(at: p, time: 1, displays: [left,right], ordinary: true)
        #expect(clicks.finish(at: point, time: time, ordinary: plain) == nil)
    }
}

@Test func cancelsPendingClickOnNewInput() {
    var clicks = ClickState()
    let p = CGPoint(x: 5, y: 5)
    let old = clicks.begin(at: p, time: 1, displays: [left,right], ordinary: true)
    let new = clicks.begin(at: p, time: 2, displays: [left,right], ordinary: true)
    #expect(old?.id != new?.id)
    clicks.cancel()
    #expect(clicks.finish(at: p, time: 2.1, ordinary: true) == nil)
}

@Test func requiresActiveProcessAndFreshRequest() throws {
    let id = "com.google.Chrome"
    #expect(FocusRequest(applicationID: id, frontmostID: id, pid: 3, excluded: [id], released: 1) == nil)
    #expect(FocusRequest(applicationID: id, frontmostID: "com.apple.finder", pid: 3,
                         excluded: [], released: 1) == nil)
    let request = try #require(FocusRequest(applicationID: id, frontmostID: id, pid: 3,
                                            excluded: [], released: 1))
    #expect(request.isCurrent(frontmostPID: 3, now: 1.08, cancelled: false))
    #expect(!request.isCurrent(frontmostPID: 4, now: 1.08, cancelled: false))
    #expect(!request.isCurrent(frontmostPID: 3, now: 1.08, cancelled: true))
    #expect(!request.isCurrent(frontmostPID: 3, now: 1.4, cancelled: false))
}

@Test func stopsWithoutPermissionOrSecondDisplay() {
    #expect(MonitorStatus(displayCount: 1, paused: false, trusted: true) == .waiting)
    #expect(MonitorStatus(displayCount: 2, paused: true, trusted: true) == .paused)
    #expect(MonitorStatus(displayCount: 2, paused: false, trusted: false) == .needsAccess)
    #expect(MonitorStatus(displayCount: 3, paused: false, trusted: true) == .active)
}

@Test func consumesActivationOnlyOnce() {
    var gate = ActivationGate(expected: "Chrome", previous: "Finder")
    #expect(gate.receive(active: "Finder", elapsed: 0.01) == .wait)
    #expect(gate.receive(active: "Chrome", elapsed: 0.05) == .evaluate)
    #expect(gate.receive(active: "Chrome", elapsed: 0.1) == .discard)
    var alreadyActive = ActivationGate(expected: "Chrome", previous: "Chrome")
    #expect(alreadyActive.receive(active: "Chrome", elapsed: 0.01) == .evaluate)
}

@Test func discardsInterveningOrLateActivation() {
    var gate = ActivationGate(expected: "Chrome", previous: "Finder")
    #expect(gate.receive(active: "Mail", elapsed: 0.02) == .discard)
    #expect(gate.receive(active: "Chrome", elapsed: 0.04) == .discard)
    var late = ActivationGate(expected: "Chrome", previous: "Finder")
    #expect(late.receive(active: "Chrome", elapsed: 0.3) == .discard)
}

@Test func sameAppReopenResolvesStackedChromeWindowsByHit() throws {
    // Chrome is key on B. A is behind another application; Dock brings A forward.
    let chrome: Int32 = 9
    let stacked = WindowInfo(pid: chrome, frame: left)
    let otherApp = WindowInfo(pid: 8, frame: left)
    var gate = ActivationGate(expected: "Chrome", previous: "Chrome")
    #expect(gate.receive(active: "Chrome", elapsed: 0.012) == .evaluate)
    let target = try #require(WindowSelector.target(pid: chrome, display: left, focused: b,
        frontToBack: [.init(pid: chrome, frame: b), stacked, stacked, otherApp]))
    #expect(WindowSelector.uniqueMatch(target, frames: [left, left]) == nil)
    #expect(WindowSelector.acceptsHit(stacked, pid: chrome, target: target, display: left))
    #expect(!WindowSelector.acceptsHit(otherApp, pid: chrome, target: target, display: left))
    #expect(!WindowSelector.acceptsHit(.init(pid: chrome, frame: a), pid: chrome,
                                       target: target, display: left))
    #expect(gate.receive(active: "Chrome", elapsed: 0.04) == .discard)
}

@Test func hitPointStaysOnClickedDisplay() throws {
    let spanning = CGRect(x: -800, y: 120, width: 805, height: 600)
    let point = try #require(WindowSelector.hitPoint(target: spanning, display: right))
    #expect(point == CGPoint(x: 2.5, y: 420))
    #expect(WindowSelector.hitPoint(target: a, display: right) == nil)
    #expect(WindowSelector.acceptsHit(.init(pid: 1, frame: spanning), pid: 1,
                                      target: spanning, display: right))
}

@Test func slowChromeReopenStillHonorsCancellation() throws {
    let request = try #require(FocusRequest(applicationID: "Chrome", frontmostID: "Chrome",
                                            pid: 9, excluded: [], released: 0))
    #expect(request.isCurrent(frontmostPID: 9, now: 0.222, cancelled: false))
    #expect(!request.isCurrent(frontmostPID: 9, now: 0.222, cancelled: true))
    #expect(!request.isCurrent(frontmostPID: 9, now: FocusRequest.lifetime, cancelled: false))
}
