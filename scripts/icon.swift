import AppKit

// Draw directly at each icon size for crisp linework down to 16 pt.
func render(_ pixels: Int, to url: URL) throws {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                  colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.current = context
    let scale = CGFloat(pixels) / 1024.0
    let gc = context.cgContext
    gc.scaleBy(x: scale, y: scale)
    func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> NSColor {
        NSColor(srgbRed: red / 255, green: green / 255, blue: blue / 255, alpha: 1)
    }
    func gradient(_ path: NSBezierPath, _ top: NSColor, _ bottom: NSColor) {
        NSGradient(starting: bottom, ending: top)!.draw(in: path, angle: 90)
    }
    let page = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824),
                            xRadius: 184, yRadius: 184)
    gc.saveGState()
    gc.setShadow(offset: CGSize(width: 0, height: -13), blur: 29, color: NSColor.black.withAlphaComponent(0.24).cgColor)
    NSColor.white.setFill()
    page.fill()
    gc.restoreGState()
    gc.saveGState()
    page.addClip()
    gradient(page, .white, color(238, 238, 239))
    let band = NSBezierPath(rect: NSRect(x: 100, y: 676, width: 824, height: 248))
    gradient(band, color(255, 224, 76), color(255, 183, 0))
    NSColor.white.withAlphaComponent(0.55).setStroke()
    page.lineWidth = 12
    page.stroke()
    if pixels > 32 {
        for x in stride(from: 116, to: 924, by: 38) {
            let hole = NSBezierPath(roundedRect: NSRect(x: x, y: 641, width: 20, height: 10), xRadius: 5, yRadius: 5)
            color(199, 200, 202).setFill()
            hole.fill()
        }
    }
    for (y, w) in [(518, 598), (406, 302), (294, 302)] {
        color(182, 183, 187).setFill()
        let stroke = pixels <= 32 ? 38 : 20
        NSBezierPath(roundedRect: NSRect(x: 212, y: y, width: w, height: stroke), xRadius: 12, yRadius: 12).fill()
    }
    let badge = NSBezierPath(ovalIn: NSRect(x: 566, y: 143, width: 340, height: 340))
    gc.saveGState()
    gc.setShadow(offset: CGSize(width: 0, height: -9), blur: 18, color: color(173, 117, 0).withAlphaComponent(0.27).cgColor)
    badge.fill()
    gc.restoreGState()
    gradient(badge, color(255, 208, 49), color(245, 153, 0))
    let label = NSAttributedString(string: "⌘", attributes: [
        .font: NSFont.systemFont(ofSize: 245, weight: .bold), .foregroundColor: NSColor.white
    ])
    label.draw(at: NSPoint(x: 736 - label.size().width / 2, y: 313 - label.size().height / 2 + 6))
    gc.restoreGState()
    context.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()
    try bitmap.representation(using: .png, properties: [:])!.write(to: url)
}

let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(size)x\(size)" + (scale == 1 ? "" : "@2x") + ".png"
        try render(size * scale, to: root.appendingPathComponent(name))
    }
}
