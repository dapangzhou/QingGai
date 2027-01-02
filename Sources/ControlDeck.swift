import AppKit
import SwiftUI

enum DeckGeometry {
    static func fit(pin: CGPoint, window: CGRect, input: CGRect, height: CGFloat) -> CGRect {
        let v = window.insetBy(dx: 6, dy: 6)
        let w = min(320, v.width), h = min(height, v.height)
        let x = min(max(v.minX, pin.x - w / 2), v.maxX - w)
        let y = min(max(v.minY, pin.y - h + 48), v.maxY - h)
        let gap = 29.0
        var frames = [CGRect]()
        for left in [pin.x + gap, pin.x - gap - w] where left >= v.minX && left + w <= v.maxX {
            frames.append(CGRect(x: left, y: y, width: w, height: h))
            if input.maxY > v.minY && input.maxY + h + 8 <= v.maxY {
                frames.append(CGRect(x: left, y: input.maxY + 8, width: w, height: h))
            }
        }
        let up = min(h, v.maxY - pin.y - gap), down = min(h, pin.y - gap - v.minY)
        if up >= min(220, h) { frames.append(CGRect(x: x, y: pin.y + gap, width: w, height: up)) }
        if down >= min(220, h) { frames.append(CGRect(x: x, y: pin.y - gap - down, width: w, height: down)) }
        if frames.isEmpty {
            if max(up, down) > 172 {
                return up >= down
                    ? CGRect(x: x, y: pin.y + gap, width: w, height: up)
                    : CGRect(x: x, y: v.minY, width: w, height: down)
            }
            return CGRect(x: x, y: y, width: w, height: h)
        }
        func score(_ f: CGRect) -> Double {
            let a = f.intersection(input)
            return (a.isNull ? 0 : 500 + a.width * a.height / 32) + (h - f.height) * 1.4
        }
        return frames.min { score($0) < score($1) }!
    }
}
final class DeckWindow: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
@MainActor final class DeckHost: NSHostingView<DeckView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var acceptsFirstResponder: Bool { false }
    override var mouseDownCanMoveWindow: Bool { false }
}
enum DeckPage { case main, preview, save }
struct DeckStatus: Equatable {
    var browsing = false, empty = true, locked = false, available = false, undo = false, pending = false
    var retryOriginal: UUID?
    var phase: Phase? = nil
    var elapsed = 0
    var failure = ""
    @MainActor mutating func syncVersions(_ app: QingGai) {
        let last = app.previous
        available = !app.versions.items.isEmpty
        undo = last != nil
        pending = app.pending != nil
        // A successful fragment write consumed the original selection. The pending
        // preview still has its original source, as does a failed request's own retry.
        retryOriginal = app.pending?.revision.id
            ?? (last?.options?.retryScope?.hasSelection == true ? nil : last?.id)
    }
}
@MainActor final class ControlDeck: ObservableObject {
    weak var owner: QingGai?
    var window: DeckWindow?
    var open: Bool { window != nil }
    private var outside: Any?
    private var target: ThreadStamp?
    private var wasFocused = false
    private var draft: String?
    private var read: Task<Void, Never>?
    private var revision = UUID()
    private let defaults: UserDefaults
    @Published var plan: RunOptions
    @Published private(set) var alwaysCompare: Bool
    @Published var status = DeckStatus()
    @Published var page = DeckPage.main
    @Published var expanded = false
    @Published var history: History?
    @Published var busy = false
    @Published var hint = ""
    @Published var stale = false
    @Published var rounds: Scope = .three
    @Published var compact = false
    var chosen: Int { plan.mask?.selected.count ?? 0 }
    var canRun: Bool { !status.empty && !status.browsing && !busy && !stale && status.phase == nil }
    init(_ owner: QingGai? = nil, defaults: UserDefaults = .standard) {
        self.owner = owner; self.defaults = defaults
        let initial = RunOptions.load(defaults)
        plan = initial; alwaysCompare = initial.review
    }
    func syncReview() {
        let required = defaults.bool(forKey: "review")
        if required != alwaysCompare {
            alwaysCompare = required
            plan.review = required
        } else if required && !plan.review {
            plan.review = true
        }
    }
    var preferredHeight: Double {
        switch page {
        case .save: return 324
        case .preview: return 486
        case .main:
            if status.phase != nil { return 264 }
            var height: Double = 431
            if expanded { height += 142 }
            if plan.choice == .fixed { height += 40 }
            if status.available || status.pending { height += 47 }
            if !hint.isEmpty { height += 38 }
            if !status.failure.isEmpty { height += 66 }
            return height
        }
    }
    func relayout() {
        guard let app = owner, let w = window, !app.ui.screen.isEmpty else { return }
        let frame = DeckGeometry.fit(
            pin: app.ui.pin, window: app.ui.screen, input: app.ui.input, height: preferredHeight)
        let small = frame.height < 248
        if compact != small { compact = small }
        if w.frame != frame { w.setFrame(frame, display: true) }
    }
    func toggle() {
        if open { close(); return }
        guard let app = owner, !app.comparing, !app.paused, !app.serviceActive, app.hasPermission,
            let c = app.ui.lastAvailable, app.ui.presented, Composer.app?.processIdentifier == c.pid
        else { return }
        app.ui.badge.dismiss()
        target = ThreadStamp(c); wasFocused = false
        plan = RunOptions.load(defaults); syncReview(); page = .main; expanded = false
        rounds = plan.history.scope == .related ? .three : plan.history.scope
        status = DeckStatus()
        let p = DeckWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 431),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.isReleasedWhenClosed = false
        p.isMovable = false; p.hidesOnDeactivate = false; p.isFloatingPanel = true;
        p.becomesKeyOnlyIfNeeded = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        p.animationBehavior = .none; p.hasShadow = true;
        p.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        let host = DeckHost(rootView: DeckView(model: self))
        host.sizingOptions = []; host.wantsLayer = true; host.layer?.cornerRadius = 22;
        host.layer?.masksToBounds = true
        p.contentView = host
        if MistOptions.current.theme != 0 {
            p.appearance = NSAppearance(named: MistOptions.current.theme == 2 ? .darkAqua : .aqua)
        }
        window = p; app.ui.badge.controlOpen = true
        sync(c, browsing: app.browsing)
        guard open else { return }
        p.orderFrontRegardless()
        if MistOptions.current.motion {
            let x = app.ui.pin.x - p.frame.midX, y = app.ui.pin.y - p.frame.midY
            let offset = CABasicAnimation(keyPath: "transform.translation")
            offset.fromValue = NSValue(point: CGPoint(x: x * 0.04, y: y * 0.04));
            offset.toValue = NSValue(point: .zero)
            offset.duration = 0.18; offset.timingFunction = CAMediaTimingFunction(name: .easeOut)
            host.layer?.add(offset, forKey: "fromStar")
            let a = CABasicAnimation(keyPath: "transform.scale"); a.fromValue = 0.96; a.toValue = 1;
            a.duration = 0.18; a.timingFunction = CAMediaTimingFunction(name: .easeOut)
            host.layer?.add(a, forKey: "open")
            p.alphaValue = 0
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18; p.animator().alphaValue = 1
            }
        }
        app.hot.escape(true)
        outside = NSEvent.addGlobalMonitorForEvents(matching: [
            .leftMouseDown, .rightMouseDown, .otherMouseDown,
        ]) { [weak self] _ in
            guard let self, let app = self.owner, self.open else { return }
            if !app.ui.input.insetBy(dx: -4, dy: -4).contains(NSEvent.mouseLocation) { self.close() }
        }
    }
    func close(animated: Bool = true) {
        guard let p = window else { return }
        window = nil; target = nil; wasFocused = false; draft = nil
        owner?.hot.escape(false)
        if let outside { NSEvent.removeMonitor(outside); self.outside = nil }
        owner?.ui.badge.controlOpen = false
        p.ignoresMouseEvents = true
        if animated && MistOptions.current.motion {
            NSAnimationContext.runAnimationGroup(
                { ctx in
                    ctx.duration = 0.14; p.animator().alphaValue = 0
                },
                completionHandler: {
                    MainActor.assumeIsolated {
                        p.orderOut(nil); p.contentView = nil
                    }
                })
        } else {
            p.orderOut(nil); p.contentView = nil
        }
        invalidate(requireReview: false)
        plan = RunOptions.load(defaults); syncReview(); page = .main; expanded = false; hint = ""; stale = false
    }
    func sync(_ c: Composer, browsing: Bool) {
        guard open, let app = owner else { return }
        guard target?.matches(c) == true, (!wasFocused || !browsing), app.ui.presented else {
            close(animated: false); return
        }
        if !browsing { wasFocused = true }
        let current = browsing ? nil : c.value
        if !SelectionGuard.sameDraft(current, draft) {
            draft = current
            if busy || history != nil { invalidate(requireReview: true) }
        }
        let configured = RunOptions.load(defaults)
        if plan.baseline != configured.baseline {
            let needsCheck = (plan.mask != nil || stale) && configured.baseline.enabled
            invalidate(requireReview: needsCheck); plan = configured
            if !needsCheck { hint = "上文设置有变，已重新载入" }
            page = .main
        }
        syncReview()
        var next = DeckStatus(
            browsing: browsing, empty: current.map { TextPolicy.plain($0).isEmpty } ?? true,
            locked: app.ui.locked)
        if !browsing, let current, app.owner?.identical(to: c) == true, SelectionGuard.sameDraft(app.lastValue, current) {
            next.syncVersions(app)
        }
        if app.running != nil || app.writing {
            next.phase = app.stage; next.elapsed = max(0, Int(Timing.now - app.started))
        } else if !browsing, app.retryWindowOpen(), app.retryPlan != nil,
            app.retryField?.identical(to: c) == true, SelectionGuard.sameDraft(app.retryValue, current)
        {
            next.failure = app.note
        }
        if next != status { status = next }
        if next.phase != nil && page != .main { page = .main }
        relayout()
    }
    func invalidate(requireReview: Bool) {
        let previous = busy || history != nil || plan.mask != nil || stale
        revision = UUID(); read?.cancel(); read = nil; busy = false; history = nil; plan.mask = nil
        stale = previous && requireReview
        if stale { hint = "内容或选项已变，请重新预览上文" }
        if page == .preview { page = .main }
    }
    func change(_ mutate: (inout RunOptions) -> Void) {
        syncReview()
        let prior = plan
        var value = prior; mutate(&value)
        if alwaysCompare { value.review = true }
        if prior.speed != value.speed || prior.style != value.style || prior.history != value.history {
            invalidate(requireReview: value.history.enabled)
            value.mask = nil
        }
        plan = value
        if !stale { hint = "" }
        relayout()
    }
    func context(_ choice: ContextChoice) {
        guard choice == .none || plan.baseline.enabled else { return }
        let n = rounds
        change { $0.choose(choice, rounds: n) }
    }
    func show(_ route: DeckPage) { syncReview(); expanded = false; page = route; relayout() }
    func escape() {
        if page == .preview && busy {
            invalidate(requireReview: true); relayout()
        } else if page != .main {
            show(.main)
        } else if expanded {
            expanded = false; relayout()
        } else {
            close()
        }
    }
    func active() -> (Composer, String)? {
        guard let c = Composer.active(), target?.matches(c) == true, let raw = c.value else {
            close(animated: false)
            owner?.recoveryNotice("输入框已变化，请点回原输入框")
            return nil
        }
        if !SelectionGuard.sameDraft(raw, draft) { sync(c, browsing: false) }
        guard open else { return nil }
        return (c, raw)
    }
    func preview() {
        guard !busy, let (c, raw) = active(), let target, plan.history.enabled,
            plan.baseline == HistoryOptions.current
        else { return }
        show(.preview)
        if history != nil { return }
        let selected = plan, token = UUID()
        revision = token; busy = true; hint = ""
        read = Task { [weak self] in
            do {
                let result = try await Transcript.collect(
                    c, draft: String(TextPolicy.plain(raw).prefix(16000)), options: selected.history,
                    skip: false, speed: selected.speed, style: selected.style)
                guard let self, self.revision == token, !Task.isCancelled else { return }
                guard self.open, c.current(raw), target.matches(c),
                    selected.baseline == HistoryOptions.current
                else {
                    self.invalidate(requireReview: true); self.relayout(); return
                }
                self.busy = false; self.stale = false
                self.history = result; self.plan.mask = TurnMask(result)
            } catch {
                guard let self, self.revision == token else { return }
                self.invalidate(requireReview: true); self.hint = error.localizedDescription; self.relayout()
            }
        }
    }
    func save() {
        guard plan.baseline == RunOptions.load(defaults).baseline else { close(); return }
        syncReview()
        plan.save(in: defaults); plan.baseline = RunOptions.load(defaults).baseline
        hint = stale ? "默认已更新，请重新预览上文" : "已保存为默认设置"; show(.main)
    }
    func focus() {
        guard let app = owner else { return }
        guard let current = app.passive.visible(), target?.matches(current) == true else {
            close(); app.recoveryNotice("未找到原输入框，请点击聊天输入框"); return
        }
        if AXUIElementSetAttributeValue(current.field, kAXFocusedAttribute as CFString, kCFBooleanTrue) != .success {
            hint = "无法自动定位，请点击聊天输入框"
            relayout()
        }
        app.tick()
    }
    func execute() {
        guard let app = owner, open else { return }
        if status.phase != nil {
            guard app.running != nil, app.stage.canStop, Timing.now - app.started >= 0.35 else { return }
            close(); app.cancel("cancelled"); app.message("已取消，原稿保留", 1.8); app.tick(); return
        }
        if status.browsing { focus(); return }
        guard page == .main, active() != nil, canRun else { return }
        if status.pending { compare(); return }
        syncReview()
        let selected = plan
        close(); app.trigger(options: selected)
    }
    func retry(_ failed: Bool) {
        let offered = status.retryOriginal
        guard active() != nil, let app = owner else { return }
        if failed {
            close(); app.retryFailure()
        } else if let offered, offered == status.retryOriginal,
            offered == (app.pending?.revision ?? app.previous)?.id
        {
            close(); app.trigger(retry: true)
        } else {
            hint = "原稿已失效，请核对当前草稿后重新优化"; relayout()
        }
    }
    func compare() {
        guard status.pending || status.available else {
            hint = "暂无可对比的版本，请先优化草稿"; relayout(); return
        }
        guard active() != nil else { return }
        close(); owner?.compare()
    }
    func undo() {
        guard status.undo else {
            hint = "暂无可还原的版本，请核对当前草稿"; relayout(); return
        }
        guard active() != nil else { return }
        close(); owner?.undo()
    }
    func lock() { owner?.togglePositionLock() }
    func reset() { owner?.resetPosition() }
    func studio() {
        guard !busy, let (_, raw) = active(), let target, let owner else { return }
        var context = History.empty("独立工作台")
        if let history, plan.mask != nil, !stale, plan.baseline == HistoryOptions.current, target.identified,
            let chosen = try? plan.apply(history)
        {
            context = chosen
        }
        let choice = plan
        close(animated: false)
        owner.openStudio(0, seed: raw, doc: target.document, context: context, speed: choice.speed)
    }
    func settings() { close(); owner?.settings() }
}
