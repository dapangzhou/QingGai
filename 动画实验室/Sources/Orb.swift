import SwiftUI
import QuartzCore
import AppKit

func tone(_ hex: Int, _ alpha: Double = 1) -> NSColor {
    NSColor(
        srgbRed: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255,
        blue: Double(hex & 255) / 255, alpha: alpha)
}
func ink(_ hex: Int, _ alpha: Double = 1) -> CGColor { tone(hex, alpha).cgColor }
extension Color {
    init(hex: Int, _ a: Double = 1) { self.init(nsColor: tone(hex, a)) }
}
func star(_ x: Double, _ y: Double, _ r: Double) -> CGPath {
    let p = CGMutablePath()
    p.move(to: .init(x: x, y: y - r))
    for i in 0..<4 {
        let a = Double(i) * Double.pi / 2
        func at(_ h: Double, _ v: Double) -> CGPoint {
            .init(x: x + cos(a) * h * r - sin(a) * v * r, y: y + sin(a) * h * r + cos(a) * v * r)
        }
        p.addCurve(to: at(1, 0), control1: at(0.17, -0.26), control2: at(0.26, -0.17))
    }
    p.closeSubpath(); return p
}
func circ(_ cx: Double, _ cy: Double, _ r: Double) -> CGRect {
    .init(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r)
}
func capsule(_ b: CGRect, _ pad: Double = 0) -> CGPath {
    let d = b.insetBy(dx: pad, dy: pad), r = d.height / 2
    return CGPath(roundedRect: d, cornerWidth: r, cornerHeight: r, transform: nil)
}
func line(_ pts: [(Double, Double)]) -> CGPath {
    let p = CGMutablePath()
    for (i, t) in pts.enumerated() {
        if i == 0 { p.move(to: .init(x: t.0, y: t.1)) } else { p.addLine(to: .init(x: t.0, y: t.1)) }
    }
    return p
}
func transform(_ a: Double = 0, _ scale: Double = 1) -> CATransform3D {
    CATransform3DScale(CATransform3DMakeRotation(a, 0, 0, 1), scale, scale, 1)
}
final class Overlay: NSView {
    override var isFlipped: Bool { true }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
}
@MainActor final class Orb: NSView {
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    let clock: Playback
    let group = CALayer(), back = CAGradientLayer(), rim = CAShapeLayer(), reflection = CAGradientLayer()
    let material = NSVisualEffectView(), overlay = Overlay()
    let edge = (0..<7).map { _ in CAShapeLayer() }
    let icon = CALayer(), disk = CAGradientLayer(), arc = CAGradientLayer(), track = CAShapeLayer(),
        segment = CAShapeLayer()
    let point = CALayer(), center = CAShapeLayer(), twinkle = CAShapeLayer(), check = CAShapeLayer()
    let orbit = CALayer(), outer = CAShapeLayer()
    let sparks = (0..<10).map { _ in CAShapeLayer() }
    let heading = CATextLayer(), detail = CATextLayer(), time = CATextLayer(), cta = CATextLayer(),
        stop = CAShapeLayer(), stopFill = CALayer()
    let pulse = CAShapeLayer()
    var link: CADisplayLink?
    var tracking: NSTrackingArea?
    var dark = false, near = false
    var hover = 0.0, hoverStart = 0.0, hoverFrom = 0.0
    var hit = CGRect.zero, actionArea = CGRect.zero
    var visiblePhase = Phase.idle
    var sceneScale = 2.0
    var previousWidth = -1.0, previousHeight = -1.0
    var previousTone = "", lastText = [String: String]()
    var lastAX = ""
    var birth = Playback.now
    var startTime = Playback.now
    var wasEmpty = false
    var previousTarget = 0.0, fromWidth = 0.0, currentWidth = 0.0
    var paintCount = 0
    init(clock: Playback) {
        self.clock = clock
        super.init(frame: .zero)
        wantsLayer = true
        material.material = .hudWindow; material.blendingMode = .withinWindow; material.state = .active
        material.wantsLayer = true; material.layer?.masksToBounds = true
        addSubview(material)
        overlay.wantsLayer = true; overlay.frame = bounds
        overlay.autoresizingMask = [.width, .height]
        addSubview(overlay, positioned: .above, relativeTo: material)
        overlay.layer?.zPosition = 5
        overlay.layer!.addSublayer(group)
        for x in [back, reflection, rim, pulse] as [CALayer] { group.addSublayer(x) }
        for x in edge { group.addSublayer(x); x.fillColor = nil; x.lineCap = .round }
        group.addSublayer(icon)
        for x in [track, disk, arc, point, orbit, center, twinkle, check] as [CALayer] { icon.addSublayer(x) }
        for x in [heading, detail, time, stopFill, stop, cta] as [CALayer] { group.addSublayer(x) }
        for x in [track, outer, check, pulse, rim, segment, center] {
            x.lineCap = .round; x.lineJoin = .round; x.fillColor = nil
        }
        orbit.addSublayer(outer)
        for x in sparks { orbit.addSublayer(x) }
        for x in [heading, detail, time, cta] {
            x.alignmentMode = .center; x.truncationMode = .end; x.isWrapped = false
        }
        heading.alignmentMode = .left
        back.shadowOffset = CGSize(width: 0, height: 4); back.shadowRadius = 10
        disk.startPoint = CGPoint(x: 0.15, y: 0); disk.endPoint = CGPoint(x: 0.8, y: 1)
        arc.type = .conic; arc.startPoint = CGPoint(x: 0.5, y: 0.5); arc.endPoint = CGPoint(x: 0.5, y: 0)
        arc.mask = segment
        arc.locations = [0, 0.15, 0.44, 0.7, 0.9, 0.99, 1]
        point.shadowRadius = 2.2; point.shadowOpacity = 1; point.shadowOffset = .zero
        center.lineWidth = 1.9; center.strokeColor = NSColor.white.cgColor
        check.path = line([(-5.6, 0), (-1.5, 4.1), (5.9, -4.5)])
        check.lineWidth = 2.35; check.strokeColor = NSColor.white.cgColor
        disk.shadowRadius = 4; disk.shadowOpacity = 0.38; disk.shadowOffset = CGSize(width: 0, height: 1)
        stop.path = CGPath(
            roundedRect: CGRect(x: -3.7, y: -3.7, width: 7.4, height: 7.4), cornerWidth: 1.25,
            cornerHeight: 1.25, transform: nil)
        setAccessibilityElement(true); setAccessibilityRole(.button)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        tracking = NSTrackingArea(
            rect: .zero, options: [.activeInKeyWindow, .inVisibleRect, .mouseEnteredAndExited, .mouseMoved],
            owner: self, userInfo: nil)
        addTrackingArea(tracking!)
    }
    override func layout() { super.layout(); overlay.frame = bounds; refresh() }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        link?.invalidate(); link = nil
        if window != nil { refresh() }
    }
    override func hitTest(_ p: NSPoint) -> NSView? {
        guard !clock.empty, let parent = superview else { return nil }
        return hit.insetBy(dx: -2, dy: -2).contains(convert(p, from: parent)) ? self : nil
    }
    func hoverAt(_ value: Bool) {
        if value == near { return }
        near = value; hoverFrom = hover; hoverStart = Playback.now; refresh()
    }
    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        hoverAt(hit.insetBy(dx: -3, dy: -3).contains(p))
        if hit.contains(p) && (actionArea.contains(p) || !visiblePhase.processing) {
            NSCursor.pointingHand.set()
        } else {
            NSCursor.arrow.set()
        }
    }
    override func mouseExited(with event: NSEvent) { hoverAt(false); NSCursor.arrow.set() }
    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if visiblePhase.processing && !actionArea.contains(p) { return }
        if hit.contains(p) { clock.activate(visiblePhase); hoverAt(false); refresh() }
    }
    override func accessibilityPerformPress() -> Bool { clock.activate(visiblePhase); refresh(); return true }
    func refresh() {
        guard window != nil, bounds.width > 10, bounds.height > 10 else { return }
        if link == nil {
            let l = displayLink(target: self, selector: #selector(frameTick(_:)))
            l.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
            l.add(to: .main, forMode: .common); link = l
        }
        link?.isPaused = false
        drawAt(Playback.now)
    }
    @objc func frameTick(_ l: CADisplayLink) { drawAt(Playback.now) }
    func put(
        _ layer: CATextLayer, _ txt: String, _ font: NSFont, _ color: NSColor, _ rect: CGRect, _ key: String,
        _ a: Double
    ) {
        let id = "\(txt)/\(font.pointSize)/\(dark)/\(sceneScale)/\(visiblePhase.rawValue)"
        if lastText[key] != id {
            lastText[key] = id
            layer.string = NSAttributedString(
                string: txt, attributes: [.font: font, .foregroundColor: color])
            layer.contentsScale = (window?.backingScaleFactor ?? 2) * sceneScale
        }
        layer.frame = rect; layer.opacity = Float(a)
    }
    func palette(_ b: Beat, _ style: Look, _ full: Bool) {
        let p = b.phase
        let id = "\(dark)-\(p.rawValue)-\(style.rawValue)-\(clock.glass)-\(full)"
        if previousTone == id { return }
        previousTone = id
        let c: (Int, Int, Int)
        if p == .idle {
            c = (0x8b5cf6, 0x5145d9, 0x67e8f9)
        } else if p.success {
            c = (0x34d399, 0x059669, 0x6ee7b7)
        } else if p == .manual {
            c = (0xffbd42, 0xe17008, 0xffdf77)
        } else if p == .error {
            c = (0xff8787, 0xe1415d, 0xffb9a7)
        } else if p == .cancelled {
            c = (0x9caac8, 0x64748b, 0xbfcde2)
        } else if p == .context {
            c = (0x38bdf8, 0x4562ed, 0x67e8f9)
        } else if p == .review || p == .check {
            c = (0x22d3ee, 0x2462e8, 0x5dfad8)
        } else if style == .mist {
            c = (0x999efe, 0x6061be, 0xa2c8ff)
        } else if style == .nebula {
            c = (0xe376fd, 0x6942ee, 0x87e8ff)
        } else {
            c = (0x9c61ff, 0x5042df, 0x67e8f9)
        }
        let opacity = clock.glass ? (dark ? 0.75 : 0.70) : 1.0
        back.colors =
            dark
            ? [ink(0x302d53, opacity), ink(0x15172c, opacity + 0.04)]
            : [ink(0xffffff, opacity + 0.1), ink(0xf3f6ff, opacity)]
        back.shadowColor = ink(dark ? 0x020415 : 0x43457e); back.shadowOpacity = dark ? 0.38 : 0.20
        reflection.colors = [ink(0xffffff, clock.glass ? (dark ? 0.13 : 0.52) : 0), ink(0xffffff, 0)]
        reflection.endPoint = CGPoint(x: 0.5, y: 0.5)
        rim.strokeColor = ink(0xffffff, dark ? 0.25 : 0.93); rim.lineWidth = 0.85
        disk.colors = [ink(c.0), ink(c.1)]
        disk.shadowColor = ink(c.1)
        track.strokeColor = ink(c.0, 0.2); track.lineWidth = 1.25
        segment.strokeColor = ink(0xffffff); segment.lineWidth = style == .mist ? 1.35 : 1.95
        arc.colors = [
            ink(c.1, 0), ink(c.1, 0), ink(c.0, 0.25), ink(c.0, 0.85), ink(0x38bdf8), ink(c.2), ink(c.2),
        ]
        point.backgroundColor = ink(c.2); point.shadowColor = ink(c.2)
        outer.lineWidth = 0.8; outer.strokeColor = ink(c.0, 0.65); outer.strokeStart = 0.05;
        outer.strokeEnd = 0.55
        for (i, s) in sparks.enumerated() {
            let a = Double(i) * 2.39996, r = 17.4 + 1.65 * Double(i % 3)
            s.path = star(cos(a) * r, sin(a) * r, i % 3 == 0 ? 1.7 : 0.85)
            s.fillColor = ink(i % 2 == 0 ? c.0 : c.2)
        }
        for (i, s) in edge.enumerated() {
            s.lineWidth = i == 6 ? 1.15 : 0.94
            s.strokeColor = ink(i < 4 ? c.0 : c.2, 0.12 + Double(i) * 0.106)
        }
        stopFill.backgroundColor = ink(dark ? 0xffffff : 0x5146a6, dark ? 0.12 : 0.1)
        stop.fillColor = ink(dark ? 0xebebff : 0x554dc5)
        pulse.strokeColor = ink(c.0); pulse.lineWidth = 1.3
        let f = CGMutablePath()
        f.addPath(star(-1.1, 1, 6.5)); f.addPath(star(4.1, -4.4, 2.6))
        twinkle.path = f; twinkle.fillColor = ink(0xffffff)
        center.path = nil; center.fillColor = nil
        switch p {
        case .undoable, .restoring:
            let a = CGMutablePath(); a.move(to: .init(x: -6, y: -2)); a.addLine(to: .init(x: 1, y: -2))
            a.addCurve(to: .init(x: 2, y: 5), control1: .init(x: 7, y: -2), control2: .init(x: 8, y: 5))
            a.addPath(line([(-2, -6), (-6, -2), (-2, 2)])); center.path = a
        case .error:
            let a = CGMutablePath(); a.addPath(line([(0, -5), (0, 1)]));
            a.addPath(line([(0, 4.5), (0, 4.6)])); center.path = a
        case .manual:
            let a = CGMutablePath();
            a.addRoundedRect(
                in: CGRect(x: -2.5, y: -3, width: 8.5, height: 10), cornerWidth: 1.8, cornerHeight: 1.8)
            a.addPath(line([(-6, 3), (-6, -6), (2, -6)])); center.lineWidth = 1.5; center.path = a
        case .cancelled:
            center.path = line([(-4, -4), (4, 4)]).copy(); let a = CGMutablePath(); a.addPath(center.path!);
            a.addPath(line([(4, -4), (-4, 4)])); center.path = a
        default: break
        }
        if p != .manual { center.lineWidth = 1.9 }
        let label = p.name + (p.canStop ? "，点右边的方块取消" : p == .done ? "，点击还原" : "")
        if lastAX != label { setAccessibilityLabel(label); lastAX = label }
    }
    func drawAt(_ now: Double) {
        let t = clock.clock(now), b = clock.beat(t), p = b.phase, k = clock.choices, style = clock.style
        let motion = clock.motion, full = clock.full, run = clock.currentRun
        visiblePhase = p
        if wasEmpty && !clock.empty { birth = now }
        wasEmpty = clock.empty
        let appear = motion ? ease((now - birth) / 0.19) : 1
        let hoverT = motion ? ease((now - hoverStart) / 0.17) : 1
        hover = hoverFrom + ((near ? 1 : 0) - hoverFrom) * hoverT
        let active = clock.playing && motion
        let hovering = hoverT < 1
        let fade = motion && now - birth < 0.47
        let expanded = b.expanded
        let details = k.density == 2 || (near && k.density != 0)
        let useTime = k.seconds && (details || k.density > 0)
        var text = p.name, suffix = "", extra = "", sec = ""
        var width = 180.0
        let h = 36.0
        let inkText = tone(dark ? 0xf6f5ff : 0x252742), soft = tone(dark ? 0xc6c5e4 : 0x626887)
        if p.processing {
            if p == .generate && t < 1.43 && run != .normal && !details { text = "已参考 3 轮" }
            if p == .generate && t >= 10 { text = "模型处理中" }
            if p == .generate && t >= 20 { text = "本次处理较久" }
            if p == .generate && t >= 30 { text = "仍在等待，可取消" }
            if useTime { sec = t >= 30 ? "\(Int(t))s" : String(format: "%.1fs", t) }
            if details && t < 20 && p != .context && p != .prepare {
                extra = run == .deep ? "深度 · 3 轮" : run == .normal ? "智能 · 单稿" : "智能 · 3 轮"
            }
            width = CGFloat(text.count) * 13.2 + 75 + (useTime ? 51 : 4) + (extra.isEmpty ? 0 : 80)
            width = min(296, max(useTime ? 180 : 146, width))
        } else if p == .done {
            if useTime { sec = String(format: "%.1fs", b.elapsed) }
            if k.density != 0 { extra = "\(Playback.original.count) → \(clock.candidate.count) 字" }
            width = 126 + (useTime ? 45 : 0) + (extra.isEmpty ? 0 : 57)
        } else if p == .manual {
            text = "关键条件有变化"; suffix = "核对"; width = 202
        } else if p == .error {
            text = "网络连接失败"; suffix = "重试"; width = 197
        } else if p == .cancelled {
            text = "已取消，原稿保留"; width = 172
        } else if p == .restored || p == .restoring {
            width = 128
        } else {
            width = 132
        }
        if previousTarget != width {
            let isNew = previousTarget <= 0 || expanded < 0.6 || !motion || !clock.playing
            fromWidth = isNew ? width : currentWidth; previousTarget = width; startTime = now
        }
        let wt = motion && clock.playing ? ease((now - startTime) / 0.18) : 1
        currentWidth = fromWidth + (width - fromWidth) * wt
        let ready = k.diameter + 2 * hover
        let hh = ready + (h - ready) * expanded, ww = hh + (currentWidth - hh) * expanded
        let press: Double =
            motion && p.processing && t < 0.38
            ? (t < 0.08
                ? -0.065 * ease(t / 0.08)
                : (-0.065 + 0.095 * rise((t - 0.08) / 0.12) - 0.03 * ease((t - 0.2) / 0.18))) : 0
        let aimed = clock.zoomed ? clock.zoom : 1
        let z = max(0.05, min(aimed, (bounds.width - 14) / max(204, currentWidth)))
        sceneScale = z
        let factor = z * (1 + press) * (0.90 + 0.1 * appear)
        let mx = clock.zoomed ? bounds.midX : bounds.maxX - ww * factor / 2 - 17
        let my = bounds.midY
        hit = CGRect(
            x: mx - ww * factor / 2, y: my - hh * factor / 2, width: ww * factor, height: hh * factor)
        actionArea = CGRect(x: hit.maxX - 36 * factor, y: hit.minY, width: 36 * factor, height: hit.height)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit(); paintCount += 1 }
        if clock.empty {
            hit = .zero; group.isHidden = true; material.isHidden = true; link?.isPaused = true; return
        }
        group.isHidden = false
        group.position = CGPoint(x: mx, y: my)
        group.bounds = CGRect(x: 0, y: 0, width: ww, height: hh)
        group.transform = transform(0, factor); group.opacity = Float(appear)
        let rect = group.bounds
        let glass = clock.glass && expanded > 0.01
        if glass {
            if material.isHidden || material.frame != hit {
                material.frame = hit; material.layer?.cornerRadius = hit.height / 2
            }
            material.alphaValue = expanded * appear
        }
        material.isHidden = !glass
        palette(b, style, full)
        if ww != previousWidth || hh != previousHeight {
            previousWidth = ww; previousHeight = hh
            for x in [back, reflection] { x.frame = rect; x.cornerRadius = hh / 2 }
            reflection.masksToBounds = true
            back.shadowPath = capsule(rect)
            let path = capsule(rect, 0.55)
            rim.path = path
            for x in edge { x.path = path }
        }
        back.opacity = Float(expanded)
        reflection.opacity = Float(expanded); rim.opacity = Float(expanded)
        let loop = motion ? t : 0.6
        let showFx = full && k.shine && style != .mist
        let sweep = (loop / 3.4).truncatingRemainder(dividingBy: 1)
        for (i, s) in edge.enumerated() {
            s.isHidden = !showFx || !p.processing
            if !s.isHidden {
                let f = (sweep + Double(i) * 0.021).truncatingRemainder(dividingBy: 1)
                s.strokeStart = f; s.strokeEnd = min(1, f + 0.022)
                s.opacity = Float(expanded * 0.8)
            }
        }
        let burst = motion && (p == .done || p == .manual || p == .error) ? unit(b.age / 0.57) : 1.0
        pulse.isHidden = burst >= 1 || !full
        if burst < 1 && full {
            pulse.path = capsule(rect, -rise(burst) * 5); pulse.opacity = Float(0.66 * (1 - burst))
        }
        let radius = (hh / 2 - 1.0) * (1 - expanded) + 12 * expanded
        let slot = hh / 2 + (20 - hh / 2) * expanded
        icon.position = CGPoint(x: slot, y: hh / 2)
        let collapse = p == .done ? 1 - b.morph : 0.0
        let processing = p.processing || collapse > 0.001
        let r =
            processing
            ? (9.9 * expanded + radius * (1 - expanded)) * (1 - 0.17 * sin(b.morph * Double.pi)) : radius
        disk.frame = circ(0, 0, r); disk.cornerRadius = r
        let rr = (14.35 + (1 - expanded) * 1.2) * (p == .done ? 0.44 + collapse * 0.56 : 1)
        arc.isHidden = !processing || !k.shine
        point.isHidden = arc.isHidden || style == .mist || !full
        track.isHidden = !processing
        orbit.isHidden = style != .nebula || !showFx || !processing
        if processing {
            let angle = 2 * Double.pi * loop / (style == .mist ? 1.85 : 1.4)
            let circle = circ(0, 0, rr)
            track.path = CGPath(ellipseIn: circle, transform: nil)
            arc.bounds = CGRect(x: 0, y: 0, width: 36, height: 36)
            segment.path = CGPath(ellipseIn: circ(18, 18, rr), transform: nil)
            arc.transform = transform(angle)
            let op = Float((p == .done ? collapse : 1) * expanded)
            arc.opacity = op; track.opacity = op; point.opacity = op
            point.bounds = circ(1.35, 1.35, 1.35); point.cornerRadius = 1.35
            point.position = CGPoint(x: rr * sin(angle), y: -rr * cos(angle))
            if !orbit.isHidden {
                orbit.opacity = op; orbit.transform = transform(-angle * 0.55)
                outer.path = CGPath(ellipseIn: circ(0, 0, 17), transform: nil)
                for (i, x) in sparks.enumerated() {
                    x.opacity = Float(0.61 + 0.39 * sin(loop * 5 + Double(i) * 1.3))
                }
            }
        }
        let sx = motion ? unit((now - birth) / 0.45) : 1
        let swell = processing && showFx ? 1 + 0.06 * sin(2 * Double.pi * loop / 1.8) : 1
        let sparkle = full ? sin(sx * Double.pi) * 0.22 : 0
        twinkle.transform = transform(hover * 0.1396 * (1 - expanded), r / 11.6 * swell + sparkle)
        twinkle.opacity = Float(p == .idle || p.processing ? 1 : collapse)
        center.isHidden = center.path == nil
        center.transform = transform(p == .restoring && motion ? Double.pi * ease(b.age / 0.38) : 0, r / 13.4)
        check.isHidden = p != .done && p != .restored
        check.strokeEnd = b.check
        let alpha = expanded * ease((ww - width + 33) / 33)
        let ty = hh / 2 - 8.2
        let side = ww - (p.canStop ? 35 : 12)
        let ts = side - (sec.isEmpty ? 0 : 47)
        let right = extra.isEmpty ? ts : ts - (p == .done ? 78 : 79)
        let left = 39.0
        let titleWidth = max(0, right - left)
        let titleOpacity = titleWidth < Double(text.count) * 12.6 ? 0.0 : alpha
        let textA = motion && p.processing && t < 0.40 ? ease((t - 0.18) / 0.18) : 1
        put(
            heading, text, .systemFont(ofSize: 12.55, weight: .semibold), inkText,
            CGRect(x: left, y: ty, width: titleWidth, height: 18), "h", titleOpacity * textA)
        put(
            time, sec, .monospacedDigitSystemFont(ofSize: 11.9, weight: .medium), soft,
            CGRect(x: ts, y: ty + 0.6, width: 46, height: 17), "t", alpha * textA)
        put(
            detail, extra, .monospacedDigitSystemFont(ofSize: 11.3, weight: .medium), soft,
            CGRect(x: right, y: ty + 1, width: 78, height: 17), "d", alpha * textA)
        put(
            cta, suffix, .systemFont(ofSize: 12, weight: .semibold), tone(dark ? 0xfdfaff : 0x5752c2),
            CGRect(x: ww - 49, y: ty + 0.3, width: 41, height: 17), "s", alpha)
        for x in [stop, stopFill] as [CALayer] {
            x.isHidden = !p.canStop; x.opacity = Float(alpha); x.position = CGPoint(x: ww - 18, y: hh / 2)
        }
        stopFill.bounds = CGRect(x: 0, y: 0, width: 22, height: 22); stopFill.cornerRadius = 11
        if !(active || hovering || fade || wt < 1) { link?.isPaused = true }
    }
}
struct OrbBridge: NSViewRepresentable {
    let clock: Playback
    var dark: Bool
    func makeNSView(context: Context) -> Orb { Orb(clock: clock) }
    func updateNSView(_ view: Orb, context: Context) {
        _ = clock.choices; _ = clock.revision; _ = clock.style; _ = clock.reduced; _ = clock.opaque;
        _ = clock.zoom; _ = clock.zoomed
        if !clock.motion { _ = clock.progress }
        if view.dark != dark {
            view.dark = dark
            view.material.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        }
        view.refresh()
    }
    static func dismantleNSView(_ view: Orb, coordinator: ()) { view.link?.invalidate(); view.link = nil }
}
