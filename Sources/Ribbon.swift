import AppKit

enum Side: CaseIterable { case right, left, above, below }
struct Dock: Equatable {
    var frame: CGRect
    var side: Side
    var rowY: Double = 0  // distance from top, in flipped local coordinates
    static let row = 38.0
    var insetForStar = 0.0
    // Extend only the glass behind the fixed star. Keep the original hit regions.
    func joined(to pin: CGPoint, in box: CGRect) -> Dock {
        guard side == .left || side == .right, abs(frame.midY - pin.y) < 0.5 else { return self }
        var v = self
        let edge = side == .left ? pin.x + 19 : pin.x - 19
        let inset = side == .left ? edge - frame.maxX : frame.minX - edge
        guard inset > 0 else { return self }
        if side == .right { v.frame.origin.x -= inset }
        v.frame.size.width += inset
        guard box.contains(v.frame) else { return self }
        v.insetForStar = inset
        return v
    }
    static func plan(
        _ pin: CGPoint, in box: CGRect, avoid: CGRect, span: Double, details: Bool, space: Double = 25
    ) -> Self? {
        let w = min(max(62, span), box.width - 4), h = row
        guard w >= 62, box.height >= h else { return nil }
        let x = max(box.minX + 2, min(box.maxX - w - 2, pin.x - w / 2))
        let y = max(box.minY, min(box.maxY - h, pin.y - h / 2))
        let candidates: [(Side, CGPoint)] = [
            (.right, .init(x: pin.x + space, y: y)), (.left, .init(x: pin.x - space - w, y: y)),
            (.above, .init(x: x, y: pin.y + space)), (.below, .init(x: x, y: pin.y - space - h)),
        ]
        func area(_ r: CGRect) -> Double {
            let a = r.intersection(avoid)
            return a.isNull ? 0 : a.width * a.height
        }
        var best: Dock?, lowest = Double.infinity
        for (side, o) in candidates {
            let r = CGRect(origin: o, size: CGSize(width: w, height: h))
            guard box.contains(r) else { continue }
            let score = area(r)
            if score < lowest { best = Self(frame: r, side: side); lowest = score }
        }
        guard var b = best else { return nil }
        // A second line never displaces the primary controls or the stop button.
        if details {
            let more = 21.0
            let down = b.frame.insetBy(dx: 0, dy: -more / 2).offsetBy(dx: 0, dy: -more / 2)
            let up = down.offsetBy(dx: 0, dy: more)
            let choices = [down, up].filter {
                box.contains($0) && !$0.insetBy(dx: -1, dy: -1).contains(pin)
                    && !(b.side == .above && $0 == down) && !(b.side == .below && $0 == up)
            }
            if let choice = choices.min(by: { area($0) < area($1) }) {
                b.frame = choice; b.rowY = choice == up ? more : 0
            }
        }
        return b
    }
}

struct Strip: Equatable {
    var title = "", value = "", detail = ""
    var actions = [QuickAction]()
    var tools = false
    var phase = Phase.idle
    var width: Double = 184
    static func menu(_ s: HUD, _ p: Phase) -> Self {
        if p.controlPhase == .undoable {
            return Self(actions: [.undo], tools: true, phase: p, width: 62)
        }
        let raw = UserDefaults.standard.string(forKey: "v4.tools") ?? "优化,访谈,上文"
        var list = [QuickAction]()
        for name in raw.components(separatedBy: CharacterSet(charactersIn: ",，、 ")) {
            if let a = QuickAction(rawValue: name),
                [QuickAction.optimize, .interview, .preview, .draft, .studio, .isolated].contains(a),
                !list.contains(a), list.count < 4
            {
                list.append(a)
            }
        }
        let items: [QuickAction] = s.useFocus ? [.focus, .more] : (list.isEmpty ? [.optimize] : list) + [.more]
        return Self(actions: items, tools: true, phase: p, width: items.reduce(10) { $0 + $1.span })
    }
    static func status(_ b: Beat, _ s: HUD, _ k: MistOptions, _ detailed: Bool) -> Self {
        let p = b.phase, t = b.elapsed
        var z = Self(title: p.name, phase: p)
        if p.processing {
            if s.preview {
                z.title = "本机预览"
            } else if p.canStop && t >= 30 {
                z.title = "仍在等待"
            } else if p.canStop && t >= 20 {
                z.title = p == .review ? "复核较久" : "处理较久"
            } else if p == .generate && t >= 10 {
                z.title = "模型处理中"
            } else if p == .generate && s.count > 0 && t < 1.6 && !detailed {
                z.title = "已参考 \(s.count) 轮"
            }
            if p.canStop { z.actions = [.stop] }
            if k.seconds && k.density > 0 { z.value = t >= 30 ? "\(Int(t))s" : String(format: "%.1fs", t) }
            if k.density == 2 || (detailed && k.density != 0) {
                z.detail =
                    s.preview
                    ? "仅本机预览"
                    : s.speed.title + "  ·  "
                        + (p == .context ? "检查上文" : s.count > 0 ? "已参考 \(s.count) 轮" : "仅当前草稿")
            }
            z.width = 195
        } else if p.controlPhase == .undoable {
            return menu(s, p)
        } else if p == .manual {
            z.title = s.title.isEmpty ? "请核对改动" : s.title; z.actions = [.verify]; z.width = 161
        } else if p == .error {
            z.title = s.retry ? "优化请求失败" : "未能自动回填"
            z.actions = s.retry ? [.retry] : []; z.width = 167
        } else if p == .cancelled {
            z.title = "已取消，原稿保留"; z.width = 152
        } else if p == .info {
            z.title = s.title; z.width = min(292, Double(z.title.count) * 13 + 34)
        } else {
            z.width = 106
        }
        return z
    }
    func targets(_ d: Dock) -> [(QuickAction, CGRect)] {
        let y = d.rowY + 1
        if tools {
            let a: [QuickAction] = d.side == .left ? Array(actions.reversed()) : actions
            let scale = (d.frame.width - d.insetForStar - 10) / (width - 10)
            var x = 5.0 + (d.side == .right ? d.insetForStar : 0)
            return a.map { key in
                let size = key.span * scale
                defer { x += size }
                return (key, CGRect(x: x, y: y, width: size, height: 36))
            }
        }
        guard let a = actions.first else { return [] }
        let w = a == .stop ? 35.0 : 48.0
        return [(a, CGRect(x: d.frame.width - w - 3, y: y, width: w, height: 36))]
    }
}

@MainActor final class Ribbon: NSVisualEffectView {
    weak var star: Mist?
    var dock: Dock?
    var content = Strip()
    var over: QuickAction?
    var area: NSTrackingArea?
    var active = false
    private let surface = StripSurface(frame: .zero)
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ p: NSPoint) -> NSView? {
        guard active, !isHidden, let parent = superview, bounds.contains(convert(p, from: parent)) else {
            return nil
        }
        return self
    }
    override init(frame: NSRect) {
        super.init(frame: frame)
        material = .hudWindow; blendingMode = .behindWindow; state = .active
        wantsLayer = true; layer?.cornerRadius = 19; layer?.masksToBounds = true
        surface.bar = self; surface.frame = bounds; surface.autoresizingMask = [.width, .height];
        addSubview(surface)
        setAccessibilityElement(true); setAccessibilityRole(.group)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        area = NSTrackingArea(
            rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited, .mouseMoved],
            owner: self, userInfo: nil)
        addTrackingArea(area!)
    }
    func refresh() {
        surface.frame = bounds; surface.needsDisplay = true
        // The joined label and green arrow represent one accessible button.
        setAccessibilityElement(content.phase.controlPhase != .undoable)
        let label = ([content.title, content.value, content.detail] + content.actions.map { $0.title }).filter
        { !$0.isEmpty }.joined(separator: "，")
        setAccessibilityLabel(label)
    }
    func action(_ p: CGPoint) -> QuickAction? {
        guard let dock, active else { return nil }
        return content.targets(dock).first { $0.1.contains(p) }?.0
    }
    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseMoved(with event: NSEvent) {
        guard let star, star.press == nil else { return }
        star.setNear(true, bar: true)
        let a = action(convert(event.locationInWindow, from: nil))
        if a != over { over = a; surface.needsDisplay = true }
        if a != nil { NSCursor.pointingHand.set() } else { NSCursor.openHand.set() }
    }
    override func mouseExited(with event: NSEvent) {
        over = nil; surface.needsDisplay = true; star?.setNear(false, bar: true); NSCursor.arrow.set()
    }
    override func rightMouseDown(with event: NSEvent) { star?.requestMenu() }
    override func mouseDown(with event: NSEvent) {
        guard let window, let star else { return }
        if event.modifierFlags.contains(.control) { star.requestMenu(); return }
        star.beginPress(
            screen: window.convertPoint(toScreen: event.locationInWindow),
            local: convert(event.locationInWindow, from: nil), bar: true)
    }
    override func mouseDragged(with event: NSEvent) { star?.trackMouse(false, bar: true) }
    override func mouseUp(with event: NSEvent) { star?.trackMouse(true, bar: true) }
}

@MainActor final class StripSurface: NSView {
    weak var bar: Ribbon?
    override var isFlipped: Bool { true }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        guard let bar, let d = bar.dock, let star = bar.star else { return }
        let c = bar.content, dark = star.dark, trans = star.prefs.transparent
        let ink = tone(dark ? 0xf7f6ff : 0x25263a), muted = tone(dark ? 0xc8c9df : 0x63647c)
        let accent = tone(dark ? 0xc6bbff : 0x5a43cd)
        let edge = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.55, dy: 0.55), xRadius: 18.5, yRadius: 18.5)
        let op: Double = trans ? 0.62 : 1
        NSGradient(
            starting: tone(dark ? 0x38364d : 0xffffff, op), ending: tone(dark ? 0x212135 : 0xf2f1fc, op))?
            .draw(in: bounds, angle: 90)
        tone(dark ? 0xffffff : 0x7f70af, dark ? 0.19 : 0.23).setStroke(); edge.lineWidth = 1; edge.stroke()
        func label(
            _ text: String, _ box: CGRect, _ color: NSColor, _ bold: Bool = false, _ size: Double = 12.5,
            _ align: NSTextAlignment = .center, _ mono: Bool = false
        ) {
            guard !text.isEmpty, box.width > 4 else { return }
            let style = NSMutableParagraphStyle(); style.alignment = align;
            style.lineBreakMode = .byTruncatingTail
            let weight: NSFont.Weight = bold ? .semibold : .medium
            let font: NSFont =
                mono
                ? .monospacedDigitSystemFont(ofSize: size, weight: weight)
                : .systemFont(ofSize: size, weight: weight)
            let row = CGRect(
                x: box.minX, y: box.midY - (font.ascender - font.descender) / 2 - 0.8, width: box.width,
                height: font.ascender - font.descender + 3)
            (text as NSString).draw(
                in: row, withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
        }
        let targets = c.targets(d)
        for (i, pair) in targets.enumerated() {
            let (a, r) = pair
            let highlighted = a == bar.over
            if i > 0 {
                tone(dark ? 0xffffff : 0x6a6089, 0.17).setFill()
                CGRect(x: r.minX - 0.5, y: r.midY - 7, width: 1, height: 14).fill()
            }
            if a == .stop {
                let dot = CGRect(x: r.midX - 12, y: r.midY - 12, width: 24, height: 24)
                tone(dark ? 0xffffff : 0x6656bb, highlighted ? 0.22 : 0.10).setFill();
                NSBezierPath(ovalIn: dot).fill()
                accent.setFill();
                NSBezierPath(roundedRect: dot.insetBy(dx: 8, dy: 8), xRadius: 1.75, yRadius: 1.75).fill()
            } else {
                if highlighted || !c.tools {
                    tone(dark ? 0xb9b3ff : 0x735bef, highlighted ? 0.19 : 0.11).setFill()
                    NSBezierPath(roundedRect: r.insetBy(dx: 2, dy: 4), xRadius: 14, yRadius: 14).fill()
                }
                let primary = [QuickAction.undo, .optimize, .retry, .verify, .focus].contains(a)
                label(
                    a.rawValue, r, highlighted || primary ? accent : ink, primary || highlighted,
                    r.width < a.span - 6 ? 11 : 12.5)
            }
        }
        if c.tools { return }
        let right = targets.first?.1.minX ?? (bounds.width - 12)
        let end = right - 3, extra = c.value.isEmpty ? 0.0 : 48.0
        let show = extra > 0 && end - extra - 14 >= Double(c.title.count) * 12.5
        let room = show ? end - extra : end
        label(c.title, CGRect(x: 15, y: d.rowY, width: room - 15, height: 38), ink, true, 12.6, .left)
        if show {
            label(
                c.value, CGRect(x: room, y: d.rowY, width: extra, height: 38), muted, false, 11.8, .right,
                true)
        }
        if bounds.height > 40 {
            label(
                c.detail, CGRect(x: 15, y: d.rowY == 0 ? 31.5 : 6, width: bounds.width - 24, height: 19),
                muted, false, 11.5, .left)
        }
    }
}
