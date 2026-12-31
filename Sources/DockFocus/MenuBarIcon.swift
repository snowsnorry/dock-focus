import AppKit

@MainActor
enum MenuBarIcon {
    static let normal = make(needsAccess: false)
    static let needsAccess = make(needsAccess: true)

    private static func make(needsAccess: Bool) -> NSImage {
        let symbol = NSImage(systemSymbolName: "rectangle.on.rectangle", accessibilityDescription: nil)
        let image = NSImage(size: NSSize(width: 22, height: 18), flipped: false) { _ in
            NSGraphicsContext.saveGraphicsState()
            if needsAccess {
                // Leave a clear margin around the mark, including on translucent menu bars.
                let clip = NSBezierPath(rect: NSRect(x: 0, y: 0, width: 22, height: 18))
                clip.appendRoundedRect(NSRect(x: 16, y: 7.5, width: 6, height: 10.5),
                                       xRadius: 2.5, yRadius: 2.5)
                clip.windingRule = .evenOdd
                clip.addClip()
            }
            symbol?.draw(in: NSRect(x: 0, y: 1.5, width: 20, height: 15))
            NSGraphicsContext.restoreGraphicsState()
            if needsAccess {
                NSColor.black.setFill()
                NSBezierPath(roundedRect: NSRect(x: 18, y: 12, width: 2, height: 5.5),
                             xRadius: 1, yRadius: 1).fill()
                NSBezierPath(ovalIn: NSRect(x: 18, y: 9, width: 2, height: 2)).fill()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = needsAccess ? "DockFocus · " + localized("Accessibility required") : "DockFocus"
        return image
    }
}
