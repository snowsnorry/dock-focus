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
        let base = box(90, 90, 844, 844, 200)
        let blue = NSColor(srgbRed: 0.06, green: 0.24, blue: 0.78, alpha: 1)
        let sky = NSColor(srgbRed: 0.09, green: 0.75, blue: 0.99, alpha: 1)
        NSGradient(starting: blue, ending: sky)!.draw(in: base, angle: 65)
        NSColor.white.withAlphaComponent(0.65).setStroke()
        let rear = box(215, 415, 435, 303, 46)
        rear.lineWidth = 45
        rear.stroke()
        NSColor.white.setFill()
        box(350, 285, 488, 342, 58).fill()
        NSGradient(starting: blue, ending: sky)!.draw(in: box(396, 331, 396, 250, 19), angle: 50)
        box(506, 366, 176, 31, 15).fill()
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
