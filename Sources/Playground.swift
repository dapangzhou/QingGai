import SwiftUI
import AppKit

// Standalone interaction sandbox. It receives appearance values, never the app delegate or editor.
@MainActor final class Playground: NSView {
    let badge = Mist(frame: CGRect(x: 0, y: 0, width: 52, height: 48))
    var choice = -1
    var config = MistOptions()
    var state = HUD()
    var pending: DispatchWorkItem?
    var lock = false, snap = false
    var history = false
    let before = "帮我解释月相", after = "请用简单的例子解释月相是怎样变化的。"
    var label = "可在这里拖动、悬停或点击星光"
    var grip: Grip?
    var relative: WindowPin?
    var center: CGPoint = .zero
    var monitor: Any?
    var zone: CGRect { bounds.insetBy(dx: 5, dy: 5) }
    var editor: CGRect { CGRect(x: 14, y: 14, width: bounds.width - 28, height: 44) }
    override var isFlipped: Bool { false }
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true; layer?.cornerRadius = 14; layer?.masksToBounds = true
        addSubview(badge.ribbon); addSubview(badge)
        badge.ribbon.isHidden = true; badge.ribbon.blendingMode = .withinWindow
        badge.moveRibbon = { [weak self] frame in
            guard let self else { return }
            if let frame { self.badge.ribbon.frame = frame }
            self.badge.ribbon.isHidden = frame == nil
        }
        badge.drag = { [weak self] start, next, release in
            guard let self, let window = self.window else { return }
            @MainActor func local(_ p: CGPoint) -> CGPoint {
                self.convert(window.convertPoint(fromScreen: p), from: nil)
            }
            var grip = self.grip ?? Grip(local(start), pin: self.center)
            grip.cursor = local(next)
            let free = grip.pin(in: self.zone)
            let snapped = PlacementArea.clamp(free, in: self.zone, snap: self.snap)
            self.badge.snapHint = free != snapped
            self.grip = release ? nil : grip
            self.relative = WindowPin(release ? snapped : free, in: self.zone)
            self.position()
        }
        badge.dragAborted = { [weak self] in self?.grip = nil }
        badge.isLocked = { [weak self] in self?.lock ?? false }
        badge.action = { [weak self] key in self?.handle(key) }
        badge.options = { [weak self] in self?.menuMock() }
        badge.toolsChanged = { [weak self] open in self?.watchEscape(open) }
    }
    required init?(coder: NSCoder) { fatalError() }
    func watchEscape(_ open: Bool) {
        if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
        if open {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, event.window == self.window, event.keyCode == 53, self.badge.toolsOpen else {
                    return event
                }
                self.badge.dismiss(); return nil
            }
        }
    }
    func stop() { pending?.cancel(); watchEscape(false); badge.suspend() }
    override func layout() { super.layout(); position() }
    func position() {
        guard zone.width >= 80 && zone.height > 60 else { return }
        center = PlacementArea.clamp(
            relative?.center(in: zone) ?? CGPoint(x: zone.maxX - 56, y: editor.maxY + 34), in: zone)
        badge.setFrameOrigin(CGPoint(x: center.x - 26, y: center.y - 24))
        badge.locate(center, in: zone, avoid: editor)
    }
    func menuMock() {
        let menu = NSMenu()
        for (i, t) in ["模拟优化", "预览上文示例", "模拟还原", lock ? "解锁预览位置" : "锁定预览位置", "重置预览位置"].enumerated() {
            let item = menu.addItem(withTitle: t, action: #selector(menuItem(_:)), keyEquivalent: "")
            item.tag = i; item.target = self
        }
        menu.popUp(
            positioning: nil,
            at: badge.convert(badge.window?.mouseLocationOutsideOfEventStream ?? .zero, from: nil), in: badge)
    }
    @objc func menuItem(_ x: NSMenuItem) {
        switch x.tag {
        case 0: handle(.optimize)
        case 1: handle(.preview)
        case 2: handle(.undo)
        case 3: lock.toggle(); label = lock ? "预览位置已锁定" : "预览位置已解锁"; needsDisplay = true
        default: relative = nil; lock = false; position()
        }
    }
    func handle(_ a: QuickAction) {
        switch a {
        case .focus: simulate(.idle, "已定位模拟输入框")
        case .stop: simulate(.cancelled, "已取消模拟，草稿保留")
        case .compare, .verify: simulate(.idle, "对比示例 · 解释月相 → 用简单的例子解释月相")
        case .preview: simulate(.idle, "上文示例 · 刚才聊到了月亮的形状")
        case .undo: history = false; simulate(.restored, "已还原示例草稿")
        case .optimize, .draft, .again, .retry:
            simulate(.generate, a == .draft ? "仅改草稿 · 模拟中" : "本机模拟中，点方块可取消", count: a == .draft ? 0 : 3)
            let w = DispatchWorkItem { [weak self] in self?.simulate(.done, "已回填示例，8 秒后恢复星光") }
            pending = w; DispatchQueue.main.asyncAfter(deadline: .now() + 2.8, execute: w)
        case .interview, .studio, .isolated: simulate(.idle, a.title + " · 本机示例")
        case .more: menuMock()
        }
    }
    func simulate(_ p: Phase, _ hint: String, count: Int = 3) {
        pending?.cancel(); label = hint; needsDisplay = true
        let now = Timing.now
        if p == .done { history = true }
        state = HUD(
            phase: p, started: now, elapsed: 2.8, count: count, speed: .smart,
            delta: "\(before.count) → \(after.count) 字", retry: p == .error, verified: p == .done ? now : 0)
        badge.show(state, settings: config)
    }
    func choose(_ index: Int) {
        history = false
        switch index {
        case 1: handle(.optimize)
        case 2: simulate(.done, "成功示例 · 绿色箭头可还原")
        case 3: simulate(.manual, "核对示例 · 点橙色按钮查看")
        case 4: simulate(.error, "失败示例 · 点重试即可重新模拟")
        case 5: simulate(.idle, "空稿示例 · 点星光定位输入框"); state.empty = true; badge.show(state, settings: config)
        default: simulate(.idle, "可在这里拖动、悬停或点击星光")
        }
    }
    override func draw(_ dirtyRect: NSRect) {
        let dark =
            config.theme == 2
            || (config.theme == 0 && effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua)
        NSGradient(starting: tone(dark ? 0x28293e : 0xf0effd), ending: tone(dark ? 0x162632 : 0xe3f1ff))?
            .draw(in: bounds, angle: 25)
        func text(
            _ string: String, in rect: CGRect, _ size: Double, _ color: NSColor,
            _ weight: NSFont.Weight = .regular
        ) {
            let style = NSMutableParagraphStyle(); style.lineBreakMode = .byTruncatingTail
            (string as NSString).draw(
                in: rect,
                withAttributes: [
                    .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color,
                    .paragraphStyle: style,
                ])
        }
        text(
            label, in: CGRect(x: 18, y: bounds.maxY - 34, width: bounds.width - 36, height: 20), 12.4,
            tone(dark ? 0xd2d5ff : 0x59517c), .medium)
        tone(dark ? 0x343448 : 0xffffff, 0.92).setFill()
        NSBezierPath(roundedRect: editor, xRadius: 21, yRadius: 21).fill()
        let sample = state.empty ? "随心输入" : history ? after : before
        text(sample, in: editor.insetBy(dx: 17, dy: 12), 13, tone(dark ? 0xd9d9e7 : 0x434261))
    }
}

@MainActor struct MistDemo: NSViewRepresentable {
    let index: Int, token: Int
    let settings: MistOptions
    let snap: Bool
    func makeNSView(context: Context) -> Playground {
        Playground(frame: CGRect(x: 0, y: 0, width: 470, height: 152))
    }
    func updateNSView(_ v: Playground, context: Context) {
        v.config = settings; v.snap = snap; v.position()
        if v.choice != token {
            v.choice = token; v.choose(index)
        } else {
            v.badge.show(v.state, settings: settings); v.needsDisplay = true
        }
    }
    static func dismantleNSView(_ view: Playground, coordinator: ()) { view.stop() }
}
