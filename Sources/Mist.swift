import SwiftUI
import QuartzCore
import AppKit

func tone(_ hex: Int, _ alpha: Double = 1) -> NSColor {
    NSColor(
        srgbRed: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255,
        blue: Double(hex & 255) / 255, alpha: alpha)
}
func ink(_ hex: Int, _ alpha: Double = 1) -> CGColor { tone(hex, alpha).cgColor }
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
@MainActor final class Mist: NSView {
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    var timeline = MistTimeline(), prefs = MistOptions()
    var action: ((QuickAction) -> Void)?
    var cancelHint = "，可按 Control Option P 取消"
    var options: (() -> Void)?
    var drag: ((CGPoint, CGPoint, Bool) -> Void)?
    var dragAborted: (() -> Void)?
    var isLocked: (() -> Bool)?
    var moveRibbon: ((CGRect?) -> Void)?
    var toolsChanged: ((Bool) -> Void)?
    let ribbon = Ribbon(frame: .zero)
    var space = CGRect.zero, avoid = CGRect.zero, pin = CGPoint.zero
    var press: PointerPress?
    var suspended = true, rendering = false, dark = false
    var visiblePhase = Phase.idle
    var link: CADisplayLink?
    var tracking: NSTrackingArea?
    var controlOpen = false { didSet { dismiss() } }
    var overStar = false, overBar = false
    var near: Bool { overStar || overBar }
    var toolsOpen = false, details = false, blocked = false
    var hoverWork: DispatchWorkItem?, leaveWork: DispatchWorkItem?, clockWork: DispatchWorkItem?
    var acceptedAt = -Double.infinity, pressedAt = -Double.infinity, releasedAt = -Double.infinity
    var lifted = false
    var hover = 0.0, hoverStart = 0.0, hoverFrom = 0.0
    var base = 1.0, baseFrom = 1.0, baseTarget = 1.0, baseStart = 0.0
    var birth = 0.0, openAt = 0.0, closingAt: Double?, lockedAt = -Double.infinity
    var hit = CGRect.zero
    var snapHint = false
    var previousTone = "", lastAX = ""
    private static let waitingTip = "正在连接 Codex 输入框，点按重试"
    private var draftTip: String?
    let group = CALayer(), disk = CAGradientLayer(), arc = CAGradientLayer(), track = CAShapeLayer(),
        segment = CAShapeLayer()
    let rim = CAGradientLayer(), glint = CAShapeLayer(), light = CAGradientLayer(), spark = CAShapeLayer()
    let spectrum = CAGradientLayer()
    let center = CAShapeLayer(), twinkle = CAShapeLayer(), check = CAShapeLayer(), halo = CAShapeLayer()
    let lockImage = CALayer()
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer!.addSublayer(group)
        for x in [halo, track, disk, rim, light, glint, arc, spectrum, center, check, lockImage] as [CALayer]
        {
            group.addSublayer(x)
        }
        for x in [glint, track, segment, center, check, halo] {
            x.lineCap = .round; x.lineJoin = .round; x.fillColor = nil
        }
        spectrum.frame = CGRect(x: -10, y: -10, width: 20, height: 20); spectrum.mask = twinkle;
        twinkle.position = CGPoint(x: 10, y: 10)
        spectrum.startPoint = CGPoint(x: 0.2, y: 0.12); spectrum.endPoint = CGPoint(x: 0.9, y: 0.88)
        disk.startPoint = CGPoint(x: 0.15, y: 0); disk.endPoint = CGPoint(x: 0.8, y: 1)
        disk.locations = [0, 0.49, 1]
        rim.startPoint = CGPoint(x: 0.2, y: 0); rim.endPoint = CGPoint(x: 0.85, y: 1)
        rim.colors = [ink(0xffffff, 0.90), ink(0xebf6ff, 0.18), ink(0xc9ecff, 0.72)]
        rim.mask = spark; spark.fillColor = nil; spark.strokeColor = ink(0xffffff); spark.lineWidth = 1.12
        light.type = .radial; light.startPoint = CGPoint(x: 0.36, y: 0.05);
        light.endPoint = CGPoint(x: 0.6, y: 0.7)
        light.colors = [ink(0xffffff, 0.52), ink(0xffffff, 0.1), ink(0xffffff, 0)]; light.masksToBounds = true
        glint.strokeColor = ink(0xffffff, 0.86); glint.lineWidth = 1.25
        arc.type = .conic; arc.startPoint = CGPoint(x: 0.5, y: 0.5); arc.endPoint = CGPoint(x: 0.5, y: 0)
        arc.mask = segment; arc.locations = [0, 0.15, 0.44, 0.7, 0.9, 1]
        center.lineWidth = 1.9; center.strokeColor = NSColor.white.cgColor
        check.path = line([(-5.6, 0), (-1.5, 4.1), (5.9, -4.5)])
        check.lineWidth = 2.35; check.strokeColor = NSColor.white.cgColor
        let icon = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .semibold))
        lockImage.contents = icon?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        lockImage.backgroundColor = ink(0xffffff); lockImage.cornerRadius = 8.5;
        lockImage.contentsGravity = .center
        lockImage.contentsScale = 2; lockImage.frame = CGRect(x: 6, y: -21, width: 17, height: 17)
        ribbon.star = self
        setAccessibilityElement(true); setAccessibilityRole(.button)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        tracking = NSTrackingArea(
            rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited, .mouseMoved],
            owner: self, userInfo: nil)
        addTrackingArea(tracking!)
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow(); link?.invalidate(); link = nil
        if window != nil { refresh() }
    }
    func containsButton(_ p: CGPoint) -> Bool {
        hypot(p.x - bounds.midX, p.y - bounds.midY) <= prefs.diameter / 2 + 4
    }
    override func hitTest(_ p: NSPoint) -> NSView? {
        guard !suspended, let parent = superview else { return nil }
        return containsButton(convert(p, from: parent)) ? self : nil
    }
    func primary(_ phase: Phase) -> QuickAction? {
        switch phase.controlPhase {
        case .idle: return timeline.state.useFocus ? .focus : .optimize
        case .undoable: return .undo
        case .manual: return .verify
        default: return nil
        }
    }
    func setNear(_ value: Bool, bar: Bool = false) {
        let was = near
        if bar { overBar = value } else { overStar = value }
        guard was != near else { return }
        hoverFrom = hover; hoverStart = Timing.now
        hoverWork?.cancel(); leaveWork?.cancel()
        if near {
            if !blocked && press == nil && !toolsOpen && !details {
                let task = DispatchWorkItem { [weak self] in self?.reveal() }
                hoverWork = task; DispatchQueue.main.asyncAfter(deadline: .now() + 0.40, execute: task)
            }
        } else {
            blocked = false
            let task = DispatchWorkItem { [weak self] in
                guard let self, !self.near, self.press == nil else { return }
                self.dismiss(suppress: false, animated: true)
            }
            leaveWork = task; DispatchQueue.main.asyncAfter(deadline: .now() + 0.30, execute: task)
        }
        refresh()
    }
    func reveal() {
        guard !timeline.state.waiting, !controlOpen, near, !blocked, press == nil, !suspended else { return }
        if visiblePhase.processing {
            details = true
        } else if prefs.tools && (visiblePhase == .idle || visiblePhase.controlPhase == .undoable) {
            toolsOpen = true; closingAt = nil; openAt = Timing.now
        }
        refresh()
    }
    func dismiss(suppress: Bool = true, animated: Bool = false) {
        hoverWork?.cancel(); leaveWork?.cancel()
        if suppress { blocked = near }
        details = false
        if toolsOpen {
            toolsOpen = false; toolsChanged?(false)
            if animated && prefs.motion { closingAt = Timing.now }
        }
        if !animated { closingAt = nil }
        refresh()
    }
    func requestMenu() {
        abortPress(); dismiss(); options?()
    }
    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseMoved(with event: NSEvent) {
        guard press == nil else { return }
        let inside = containsButton(convert(event.locationInWindow, from: nil))
        setNear(inside)
        if inside && primary(visiblePhase) != nil {
            NSCursor.pointingHand.set()
        } else if inside && isLocked?() != true {
            NSCursor.openHand.set()
        } else {
            NSCursor.arrow.set()
        }
    }
    override func mouseExited(with event: NSEvent) {
        if press == nil { setNear(false); NSCursor.arrow.set() }
    }
    override func rightMouseDown(with event: NSEvent) { requestMenu() }
    func beginPress(screen: CGPoint, local: CGPoint, bar: Bool = false) {
        guard !suspended, bar ? ribbon.active : containsButton(local) else { return }
        let target = bar ? ribbon.action(local) : primary(visiblePhase)
        hoverWork?.cancel(); leaveWork?.cancel(); pressedAt = Timing.now; releasedAt = -Double.infinity
        press = PointerPress(
            start: screen, phase: visiblePhase, started: timeline.state.started,
            action: target, fromBar: bar, locked: isLocked?() == true)
        refresh()
    }
    func movePress(
        to position: CGPoint, release: Bool, local: CGPoint, bar: Bool = false, now: Double = Timing.now
    ) {
        guard var gesture = press else { return }
        let wasMoved = gesture.moved
        gesture.sample(position)
        press = release ? nil : gesture
        if release {
            releasedAt = now; lifted = gesture.moved && !gesture.locked
            if !bar && !containsButton(local) { setNear(false) }
            if bar && !ribbon.bounds.contains(local) { setNear(false, bar: true) }
        }
        if gesture.moved {
            if !wasMoved && gesture.locked { lockedAt = now }
            if !gesture.locked && isLocked?() != true {
                if !release { NSCursor.closedHand.set() }
                if !bar && (toolsOpen || details) { dismiss() }
                drag?(gesture.start, position, release)
            }
            if release { NSCursor.arrow.set(); dismiss(); snapHint = false }
            refresh(); return
        }
        guard release else { return }
        if !near && toolsOpen { dismiss(suppress: false, animated: true) }
        let phaseBeforeRefresh = visiblePhase.controlPhase
        refresh()
        guard phaseBeforeRefresh == visiblePhase.controlPhase else { return }
        let current = bar ? ribbon.action(local) : (containsButton(local) ? primary(visiblePhase) : nil)
        guard gesture.accepts(visiblePhase, started: timeline.state.started, action: current, onBar: bar),
            let target = current, now - acceptedAt >= 0.35,
            !(target == .stop && now - timeline.state.started < 0.35)
        else { return }
        guard controlIsCurrent(at: now) else { return }
        acceptedAt = now
        dismiss()
        if target == .more { options?() } else { action?(target) }
    }
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { requestMenu(); return }
        guard let window else { return }
        beginPress(
            screen: window.convertPoint(toScreen: event.locationInWindow),
            local: convert(event.locationInWindow, from: nil))
    }
    func trackMouse(_ release: Bool, bar: Bool = false) {
        let source: NSView = bar ? ribbon : self
        guard let host = source.window else { abortPress(); return }
        let point = NSEvent.mouseLocation
        movePress(
            to: point, release: release,
            local: source.convert(host.convertPoint(fromScreen: point), from: nil), bar: bar)
    }
    override func mouseDragged(with event: NSEvent) { trackMouse(false) }
    override func mouseUp(with event: NSEvent) { trackMouse(true) }
    func abortPress() {
        if press != nil { press = nil; dragAborted?(); NSCursor.arrow.set() }
        snapHint = false
    }
    private func controlIsCurrent(at now: Double) -> Bool {
        let s = timeline.state
        return s.verified <= 0 || s.phase.controlPhase != .undoable
            || s.phaseAt(now).controlPhase == visiblePhase.controlPhase
    }
    override func accessibilityPerformPress() -> Bool {
        guard let target = primary(visiblePhase), let action, !suspended, controlIsCurrent(at: Timing.now)
        else { return false }
        dismiss()
        action(target); return true
    }
    func hideStrip() {
        if ribbon.dock != nil {
            ribbon.dock = nil; ribbon.active = false; ribbon.over = nil; moveRibbon?(nil)
            if overBar {
                overBar = false; hoverFrom = hover; hoverStart = Timing.now
                if !overStar { blocked = false }
            }
        }
    }
    func suspend() {
        suspended = true; abortPress(); overStar = false; overBar = false; hover = 0; hoverFrom = 0;
        blocked = false
        clockWork?.cancel(); dismiss(); hideStrip(); link?.invalidate(); link = nil
    }
    func locate(_ pin: CGPoint, in space: CGRect, avoid: CGRect) {
        guard self.pin != pin || self.space != space || self.avoid != avoid else { return }
        self.pin = pin; self.space = space; self.avoid = avoid
        refresh()
    }
    func show(_ state: HUD, settings: MistOptions, at now: Double = Timing.now) {
        let d =
            settings.theme == 2
            || (settings.theme == 0
                && NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua)
        let prior = timeline.state
        let changed = state != prior || prefs != settings || d != dark || suspended
        if suspended { birth = now }
        let color = d != dark || suspended || prefs.transparent != settings.transparent
        if color { ribbon.appearance = NSAppearance(named: d ? .darkAqua : .aqua) }
        let newSession =
            state.started != prior.started || state.phaseAt(now).controlPhase != prior.phaseAt(now).controlPhase
            || state.waiting != prior.waiting || state.useFocus != prior.useFocus
            || state.verified != prior.verified || suspended
        dark = d; prefs = settings; suspended = false
        timeline.enter(state, at: now)
        updateTip(state.phaseAt(now), waiting: state.waiting)
        if newSession || (!prefs.tools && toolsOpen) {
            // A state change under the pointer is never a fresh hover.
            if !state.phase.processing || !prior.phase.processing { dismiss() }
            scheduleBoundary()
        }
        if color { ribbon.refresh() }
        if changed || state.phase.processing || state.phase == .manual { refresh() }
    }
    private func updateTip(_ phase: Phase, waiting: Bool) {
        let undoTip = Phase.undoable.name
        if toolTip != Self.waitingTip && toolTip != undoTip { draftTip = toolTip }
        let tip = waiting ? Self.waitingTip : (phase.controlPhase == .undoable ? undoTip : draftTip)
        if toolTip != tip { toolTip = tip }
    }
    func scheduleBoundary() {
        clockWork?.cancel()
        let s = timeline.state
        let since = s.verified > 0 ? s.verified : timeline.changed
        let boundaries: [Double]
        switch s.phase {
        case .done, .undoable: boundaries = s.verified > 0 ? [2, 8] : [2]
        case .manual: boundaries = [4.99]
        case .restored, .cancelled: boundaries = [1.71]
        default: return
        }
        let now = Timing.now
        guard let next = boundaries.map({ since + $0 }).first(where: { $0 > now }) else { return }
        let work = DispatchWorkItem { [weak self] in
            self?.refresh(); self?.scheduleBoundary()
        }
        clockWork = work; DispatchQueue.main.asyncAfter(deadline: .now() + (next - now), execute: work)
    }
    func refresh() {
        guard !suspended, !rendering, window != nil, bounds.width > 10, bounds.height > 10 else { return }
        if link == nil {
            let l = displayLink(target: self, selector: #selector(frameTick(_:)))
            l.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
            l.add(to: .main, forMode: .common); link = l
        }
        link?.isPaused = false; drawAt(Timing.now)
    }
    @objc func frameTick(_ l: CADisplayLink) { drawAt(Timing.now) }
    func palette(_ b: Beat, _ full: Bool) {
        let p = b.phase
        let theme = UserDefaults.standard.integer(forKey: "v4.accent")
        let custom = UserDefaults.standard.integer(forKey: "v4.starColor")
        let id = "\(custom)-\(theme)-\(dark)-\(p.rawValue)-\(prefs.transparent)-\(full)"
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
        } else {
            c = (0x999efe, 0x6061be, 0xa2c8ff)
        }
        disk.colors = [ink(c.0), ink(c.1), ink(p == .idle ? 0x5686ee : c.0)]
        if p == .idle || p.processing {
            let alpha: CGFloat = prefs.transparent ? 0.83 : 1
            disk.colors =
                dark
                ? [ink(0x585978, alpha), ink(0x242745, alpha), ink(0x424263, alpha)]
                : [ink(0xffffff, alpha), ink(0xf1f6ff, alpha), ink(0xceccfe, alpha)]
        }
        switch theme {
        case 1: spectrum.colors = [ink(0x5ae6ff), ink(0x245bff), ink(0x10b6eb)]
        case 2: spectrum.colors = dark ? [ink(0xffffff), ink(0x999bbe)] : [ink(0x48486a), ink(0x8995ba)]
        case 3: spectrum.colors = [NSColor.controlAccentColor.cgColor, NSColor.systemTeal.cgColor]
        case 4: spectrum.colors = [ink(custom), ink(custom, 0.85), ink(dark ? 0xcbf6ff : 0x5686ee)]
        default:
            spectrum.colors =
                dark
                ? [ink(0xdcbbff), ink(0x929aff), ink(0x63edff)]
                : [ink(0x913bff), ink(0x5059fa), ink(0x17c5ee)]
        }
        track.strokeColor = ink(c.0, 0.25); track.lineWidth = 1.6
        segment.strokeColor = ink(0xffffff); segment.lineWidth = 1.9
        arc.colors = [ink(c.1, 0), ink(c.0, 0.25), ink(c.0, 0.85), ink(0x38bdf8), ink(c.2), ink(c.2)]
        let f = CGMutablePath()
        f.addPath(star(-1.1, 1, 6.5)); f.addPath(star(4.1, -4.4, 2.6))
        twinkle.path = f; twinkle.fillColor = ink(0xffffff)
        center.path = nil; center.fillColor = nil
        switch p {
        case .done, .undoable, .restoring:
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
        case .info, .cancelled:
            center.path = line([(-4, -4), (4, 4)]).copy(); let a = CGMutablePath(); a.addPath(center.path!);
            a.addPath(line([(4, -4), (-4, 4)])); center.path = a
        default: break
        }
        if p != .manual { center.lineWidth = 1.9 }
    }
    func updateRibbon(_ b: Beat, now: Double) -> Bool {
        if controlOpen { hideStrip(); return false }
        let k = prefs, s = timeline.state, p = b.phase
        var opacity = b.expanded
        let bar: Strip
        var animating = false
        let fixed = UserDefaults.standard.integer(forKey: "v4.placement") == 2 && !s.waiting && !s.browsing
        let holdingUndo = p.controlPhase == .undoable && ribbon.content.phase.controlPhase == .undoable
            && (overBar || press?.fromBar == true)
        if (fixed || holdingUndo || toolsOpen || closingAt != nil) && (p == .idle || p.controlPhase == .undoable) {
            bar = Strip.menu(s, p)
            if fixed || holdingUndo || p == .done {
                opacity = 1
            } else if let t = closingAt {
                opacity = 1 - ease((now - t) / 0.15)
                if opacity <= 0 { closingAt = nil }
            } else {
                opacity = k.motion ? ease((now - openAt) / 0.18) : 1
            }
            animating = opacity < 1 && (toolsOpen || closingAt != nil)
        } else {
            bar = Strip.status(b, s, k, details)
            if p == .done && (!k.tools || !k.feedback) { opacity = 0 }
        }
        if press?.fromBar == true && ribbon.dock != nil
            && (press?.moved == true || press?.phase.controlPhase != p.controlPhase) {
            // Preserve the source window until AppKit delivers mouseUp, even when the request finishes.
            if let dock = ribbon.dock,
                let held = Dock.plan(
                    pin, in: space, avoid: avoid, span: dock.frame.width - dock.insetForStar,
                    details: dock.frame.height > 40,
                    space: k.diameter / 2 + 4), held.frame != dock.frame
            {
                ribbon.dock = held; moveRibbon?(held.frame); ribbon.refresh()
            }
            ribbon.active = false
            return false
        }
        if opacity <= 0.001 && !animating {
            hideStrip(); return false
        }
        var item = bar
        if item.tools && item.width > space.width - 6 && item.phase.controlPhase != .undoable {
            item.actions = [.more]; item.width = 64
        }
        guard
            let proposed = Dock.plan(
                pin, in: space, avoid: avoid, span: item.width, details: !item.detail.isEmpty,
                space: k.diameter / 2 + 4)
        else {
            hideStrip(); if toolsOpen { toolsOpen = false; toolsChanged?(false) }; return false
        }
        let loc = item.tools ? proposed.joined(to: pin, in: space) : proposed
        let changed = ribbon.content != item || ribbon.dock != loc
        let wasTool = ribbon.content.tools && ribbon.dock != nil
        let move = loc.frame != ribbon.dock?.frame
        ribbon.content = item; ribbon.dock = loc
        ribbon.alphaValue = opacity
        if item.tools {
            let shift = loc.side == .left ? 1.0 : loc.side == .right ? -1.0 : 0.0
            let w = loc.frame.width * 0.28 * (1 - opacity)
            ribbon.layer?.setAffineTransform(
                CGAffineTransform(translationX: shift * w / 2, y: 0).scaledBy(
                    x: 1 - w / loc.frame.width, y: 1))
        } else {
            ribbon.layer?.setAffineTransform(.identity)
        }
        ribbon.active = opacity >= 0.94 && closingAt == nil
        if move { moveRibbon?(loc.frame) }
        if item.tools && toolsOpen && !wasTool { toolsChanged?(true) }
        if changed { ribbon.refresh() }
        return animating
    }
    func drawAt(_ now: Double) {
        guard !suspended, !rendering else { return }
        rendering = true; defer { rendering = false }
        let k = prefs, s = timeline.state, b = timeline.sample(at: now, options: k), t = b.elapsed,
            p = b.phase
        let motion = k.motion, full = k.full
        if visiblePhase != p {
            if visiblePhase.controlPhase != p.controlPhase && (!p.processing || !visiblePhase.processing) {
                dismiss()
            }
            visiblePhase = p
            updateTip(p, waiting: s.waiting)
        }
        let appear = motion ? ease((now - birth) / 0.19) : 1
        let hoverT = motion ? ease((now - hoverStart) / 0.12) : 1
        hover = hoverFrom + ((near ? 1 : 0) - hoverFrom) * hoverT
        let target: Double =
            (k.smart && !k.opaque && p == .idle)
            ? (s.waiting ? 0.75 : s.browsing ? 0.55 : s.empty ? 0.7 : 0.9) : 1
        if baseTarget != target || now == birth {
            baseFrom = now - birth < 0.04 ? target : base; baseStart = now; baseTarget = target
        }
        base = baseFrom + (baseTarget - baseFrom) * (motion ? ease((now - baseStart) / 0.18) : 1)
        let moving = press?.moved == true && press?.locked == false
        let lifting = moving && k.feedback
        let elapsed = now - releasedAt
        var factor = 1 + 0.065 * hover
        if motion {
            if lifting {
                factor = 1.11
            } else if press != nil {
                factor *= 1 - 0.10 * ease((now - pressedAt) / 0.08)
            } else if elapsed < 0.22 {
                let q = unit(elapsed / 0.22)
                let amount: Double = lifted && k.feedback ? 0.10 : -0.075
                factor += amount * cos(q * Double.pi * 1.8) * (1 - q) * (1 - q)
            }
            factor *= 0.90 + 0.1 * appear
        }
        let label =
            s.waiting
            ? Self.waitingTip
            : p == .idle && s.useFocus ? "定位输入框" : p.controlPhase.name + (p.canStop ? cancelHint : "")
        if lastAX != label { setAccessibilityLabel(label); lastAX = label }
        let r = k.diameter / 2
        hit = circ(bounds.midX, bounds.midY, r + 4)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        palette(b, full)
        group.position = CGPoint(x: bounds.midX, y: bounds.midY)
        group.transform = transform(0, factor)
        group.opacity = Float(
            appear * (press != nil || now - lockedAt < 0.65 ? 1 : base + (1 - base) * hover))
        let radius = r - (p.processing ? 3.1 : 0)
        let diskRect = circ(0, 0, radius)
        if disk.frame != diskRect {
            disk.frame = diskRect; disk.cornerRadius = radius
            rim.frame = diskRect;
            spark.path = CGPath(ellipseIn: disk.bounds.insetBy(dx: 0.6, dy: 0.6), transform: nil)
            light.frame = diskRect; light.cornerRadius = radius
            let g = CGMutablePath()
            g.addArc(
                center: .zero, radius: radius - 2.1, startAngle: Double.pi * 1.16, endAngle: Double.pi * 1.58,
                clockwise: false)
            glint.path = g
        }
        rim.isHidden = !k.glass; glint.isHidden = !k.transparent; light.isHidden = !k.transparent
        lockImage.isHidden = now - lockedAt >= 0.65
        halo.isHidden = !(snapHint && lifting)
        if !halo.isHidden {
            halo.strokeColor = ink(0x8473ff, 0.95); halo.lineWidth = 1.5;
            halo.path = CGPath(ellipseIn: circ(0, 0, r + 1.4), transform: nil)
        }
        arc.isHidden = !p.processing || !k.shine; track.isHidden = !p.processing
        if p.processing {
            track.path = CGPath(ellipseIn: circ(0, 0, r - 0.45), transform: nil)
            arc.bounds = CGRect(x: 0, y: 0, width: 44, height: 44)
            segment.path = CGPath(ellipseIn: circ(22, 22, r - 0.45), transform: nil)
            arc.transform = transform(2 * Double.pi * (motion ? t * k.rate : 0.6) / 1.85)
        }
        let sparkle = full ? sin(unit((now - birth) / 0.45) * Double.pi) * 0.12 : 0
        spectrum.transform = transform(hover * 0.12, radius / 11 + sparkle)
        spectrum.opacity = Float(p == .idle || p.processing ? 1 : 0)
        center.isHidden = center.path == nil
        center.transform = transform(
            p == .restoring && motion ? Double.pi * ease(b.age / 0.38) : 0, radius / 14)
        check.isHidden = p != .restored
        check.strokeEnd = k.celebrate ? b.check : 1
        check.transform = transform(0, radius / 13)
        CATransaction.commit()
        let barAnimation = updateRibbon(b, now: now)
        let transition =
            (p == .done || p == .cancelled || p == .restored || p == .restoring
                || (p == .manual && b.age < 5.1))
        let active =
            motion
            && (transition || (p.processing && (k.shine || t < 0.6)) || hoverT < 1 || now - birth < 0.47
                || now - baseStart < 0.19 || elapsed < 0.23 || now - pressedAt < 0.09)
        link?.isPaused = !(active || barAnimation || now - lockedAt < 0.66)
    }
}
