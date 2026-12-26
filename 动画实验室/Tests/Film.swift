#if FILM
    import AppKit

    // Offline sample renderer. Use the same layers with deterministic times so A, B and C stay synchronized.
    @MainActor func exportComparison(_ w: NSWindow) {
        let size = CGSize(width: 1640, height: 480)
        let runs = Look.allCases.map { _ in Playback(persist: false) }
        let orbs = runs.map { Orb(clock: $0) }
        let root = NSView(frame: CGRect(origin: .zero, size: size))
        w.contentView = root
        for (i, o) in orbs.enumerated() {
            let m = runs[i]
            m.style = Look(rawValue: i)!; m.replay(.deep); m.jump(0, play: false)
            o.frame = NSRect(x: 0, y: 0, width: 735, height: 150)
            root.addSubview(o); o.dark = i == 2
            o.birth = Playback.now - 3
            CATransaction.begin(); CATransaction.setDisableActions(true)
            for l in [o.heading, o.time, o.detail, o.cta] {
                l.setAffineTransform(CGAffineTransform(scaleX: 1, y: -1))
            }
            CATransaction.commit()
        }
        let base = CGContext(
            data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
            bytesPerRow: Int(size.width) * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: base, flipped: false)
        base.translateBy(x: 0, y: 480); base.scaleBy(x: 2, y: -2)
        for (i, s) in Look.allCases.enumerated() {
            let x = Double(i) * 274
            let colors = [(0xc7d1ed, 0xe0edf8), (0xbba8ff, 0x90e5fa), (0x26163e, 0x48448a)][i]
            base.saveGState(); base.clip(to: CGRect(x: x, y: 0, width: 274, height: 240))
            base.drawLinearGradient(
                CGGradient(
                    colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                    colors: [ink(colors.0), ink(colors.1)] as CFArray, locations: nil)!,
                start: CGPoint(x: x, y: 0), end: CGPoint(x: x + 274, y: 240), options: [])
            func label(_ text: String, _ y: CGFloat, _ pts: CGFloat, _ opacity: Double) {
                let a = NSAttributedString(
                    string: text,
                    attributes: [
                        .foregroundColor: tone(i == 2 ? 0xf1eeff : 0x262344, opacity),
                        .font: NSFont.systemFont(ofSize: pts, weight: pts > 12 ? .semibold : .regular),
                    ])
                base.saveGState(); base.translateBy(x: x + 137, y: y); base.scaleBy(x: 1, y: -1);
                a.draw(at: .init(x: -a.size().width / 2, y: 0)); base.restoreGState()
            }
            label(s.letter + "    " + s.name, 53, 15, 1)
            label(s.note, 199, 11.5, 0.82)
            base.restoreGState()
        }
        NSGraphicsContext.restoreGraphicsState()
        let still = base.makeImage()!
        let g = CGContext(
            data: nil, width: 1640, height: 480, bitsPerComponent: 8, bytesPerRow: 6560,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for frame in 0..<900 {
            autoreleasepool {
                g.draw(still, in: CGRect(origin: .zero, size: size)); g.saveGState()
                g.translateBy(x: 0, y: 480); g.scaleBy(x: 2, y: -2)
                let time = Double(frame) / 60 - 0.6
                for (i, o) in orbs.enumerated() {
                    let m = runs[i]
                    if frame == 0 { m.idle() }
                    if frame == 36 { m.replay(.deep); m.jump(0, play: false) }
                    if time >= 0 { m.origin = time }
                    o.drawAt(Playback.now)
                    g.saveGState(); g.translateBy(x: Double(i) * 274 + 137, y: 119)
                    let s = 1.04 * o.group.transform.m11 / o.sceneScale
                    g.scaleBy(x: s, y: s);
                    g.translateBy(x: -o.group.bounds.width / 2, y: -o.group.bounds.height / 2)
                    o.group.render(in: g); g.restoreGState()
                }
                g.restoreGState(); g.flush()
                FileHandle.standardOutput.write(
                    Data(bytesNoCopy: g.data!, count: 6560 * 480, deallocator: .none))
            }
        }
        exit(0)
    }
#endif
