import AppKit
let directory = URL(fileURLWithPath: CommandLine.arguments[1])
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = size * scale
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let ctx = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = ctx
        ctx.cgContext.scaleBy(x: Double(px) / 1024, y: Double(px) / 1024)
        let path = NSBezierPath(
            roundedRect: NSRect(x: 62, y: 62, width: 900, height: 900), xRadius: 210, yRadius: 210)
        NSGradient(colors: [
            NSColor(srgbRed: 0.55, green: 0.58, blue: 1, alpha: 1),
            NSColor(srgbRed: 0.32, green: 0.18, blue: 0.82, alpha: 1),
            NSColor(srgbRed: 0.14, green: 0.065, blue: 0.43, alpha: 1),
        ])!.draw(in: path, angle: -57)
        NSColor.white.withAlphaComponent(0.22).setStroke(); path.lineWidth = 6; path.stroke()
        for index in 0..<110 {
            let j = Double(index)
            let arc = NSBezierPath()
            arc.appendArc(
                withCenter: NSPoint(x: 512, y: 512), radius: 331, startAngle: -113 + j * 2.6,
                endAngle: -109 + j * 2.6)
            arc.lineWidth = 10 + 0.35 * j; arc.lineCapStyle = .round
            NSColor(srgbRed: 0.48, green: 0.94, blue: 1, alpha: 0.008 * j).setStroke(); arc.stroke()
        }
        let sym = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)!
            .withSymbolConfiguration(.init(pointSize: 480, weight: .semibold))!
        let temp = NSImage(size: sym.size, flipped: false) { r in
            sym.draw(in: r); NSColor.white.setFill(); r.fill(using: .sourceAtop); return true
        }
        let x = 440 / max(sym.size.width, sym.size.height)
        temp.draw(
            in: NSRect(
                x: 512 - sym.size.width * x / 2, y: 512 - sym.size.height * x / 2, width: sym.size.width * x,
                height: sym.size.height * x))
        ctx.flushGraphics(); NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try rep.representation(using: .png, properties: [:])!.write(
            to: directory.appendingPathComponent(name))
    }
}
