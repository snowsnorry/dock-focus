import AppKit

// Recreate the bundled icon with: swift script/make_icon.swift
let set = URL(fileURLWithPath: ".build/DockFocus.iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let context = NSGraphicsContext(bitmapImageRep: image)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x: CGFloat(pixels)/1024, y: CGFloat(pixels)/1024)
        func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
            NSBezierPath(roundedRect: NSRect(x:x, y:y, width:w, height:h), xRadius:r, yRadius:r)
        }
        let base = box(100, 100, 824, 824, 190)
        let blue = NSColor(srgbRed: 0.06, green: 0.20, blue: 0.75, alpha: 1)
        let azure = NSColor(srgbRed: 0.04, green: 0.47, blue: 0.97, alpha: 1)
        let sky = NSColor(srgbRed: 0.16, green: 0.81, blue: 1, alpha: 1)
        NSGradient(colors: [blue, azure, sky])!.draw(in: base, angle: 68)
        if pixels >= 128 {
            NSColor.white.withAlphaComponent(0.24).setStroke()
            let rim = box(102, 102, 820, 820, 188)
            rim.lineWidth = 4
            rim.stroke()
            let unit = CGFloat(pixels) / 1024
            context.cgContext.setShadow(offset: CGSize(width: 0, height: -10 * unit),
                                        blur: 20 * unit, color: blue.withAlphaComponent(0.5).cgColor)
        }

        // Keep the frame and Dock on whole pixels at the smallest sizes.
        let compact = pixels <= 32
        let frame = compact ? box(192, 256, 640, 512, 96) : box(202, 272, 620, 480, 100)
        frame.append(compact ? box(256, 320, 512, 384, 40) : box(250, 320, 524, 384, 52))
        frame.windingRule = .evenOdd
        NSColor.white.setFill()
        frame.fill()
        let dock = compact ? box(320, 384, 384, 64, 24) : box(318, 364, 388, 66, 22)
        dock.fill()

        let arrow = NSBezierPath()
        arrow.move(to: NSPoint(x: 412, y: 548))
        arrow.line(to: NSPoint(x: 512, y: 644))
        arrow.line(to: NSPoint(x: 612, y: 548))
        arrow.move(to: NSPoint(x: 512, y: 640))
        arrow.line(to: NSPoint(x: 512, y: compact ? 508 : 492))
        arrow.lineWidth = compact ? 68 : 54
        arrow.lineCapStyle = .round
        arrow.lineJoinStyle = .round
        NSColor.white.setStroke()
        arrow.stroke()
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try image.representation(using: .png, properties: [:])!.write(to: set.appendingPathComponent(name))
    }
}
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", set.path, "-o", "Resources/DockFocus.icns"]
try tool.run()
tool.waitUntilExit()
exit(tool.terminationStatus)
