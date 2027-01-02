import AppKit
import SwiftUI

@main @MainActor struct DeckChecks {
    static func main() throws {
        let app = NSApplication.shared; app.setActivationPolicy(.prohibited)
        var count = 0
        func check(_ yes: Bool, _ name: String) {
            guard yes else { print("FAIL", name); exit(1) }
            count += 1
        }
        let owner = QingGai()
        let now = Date()
        func sampleRevision(_ age: Double) -> Revision {
            Revision(before: "旧稿", after: "新稿", at: now.addingTimeInterval(-age), style: .smart, speed: .smart)
        }
        for age in [-1.0, 0, 599, 600] {
            let valid = age == 0 || age == 599
            let item = sampleRevision(age)
            var list = Versions()
            list.add(item); list.trim(now)
            check((list.items.first?.id == item.id) == valid, "版本时限 \(age)")
            owner.versions.add(item); owner.stack = [item.id]
            owner.pending = (nil, item, ["核对"])
            owner.cached.item = .init(
                key: Data(), edit: .init(text: "新稿", warnings: [], decision: "模拟"), date: item.at)
            owner.trimChatRecords(now)
            check((owner.previous?.id == item.id) == valid && owner.stack.isEmpty != valid, "还原时限 \(age)")
            check((owner.pending != nil) == valid, "待核对时限 \(age)")
            check((owner.cached.item != nil) == valid, "缓存时限 \(age)")
            let held = HeldResult(before: "旧稿", after: "新稿", reason: "焦点变化")
            owner.background = held
            owner.trimChatRecords(held.created.addingTimeInterval(age))
            check((owner.background != nil) == valid, "暂存时限 \(age)")
            owner.clearEdits()
        }
        owner.lastEvent = "request-error"; owner.noteUntil = now.addingTimeInterval(5)
        check(owner.retryWindowOpen(at: now), "刚失败可以重试")
        check(!owner.retryWindowOpen(at: now.addingTimeInterval(-1)), "时间回拨不延长重试")
        check(!owner.retryWindowOpen(at: now.addingTimeInterval(5)), "提示到期不重试")
        owner.standalone = true // No host observation while checking empty-state feedback.
        owner.undo()
        check(owner.note.contains("还原"), "无可还原版本时给出提示")
        owner.compare()
        check(owner.note.contains("对比"), "无可对比版本时给出提示")
        let folder = URL(fileURLWithPath: CommandLine.arguments[1])
        let suite = "local.qinggai.decktests.\(UUID())"
        let d = UserDefaults(suiteName: suite)!
        defer { d.removePersistentDomain(forName: suite) }
        let m = ControlDeck()
        m.status.empty = false
        m.undo(); check(m.hint.contains("还原"), "面板提示无可还原版本")
        m.compare(); check(m.hint.contains("对比"), "面板提示无可对比版本")
        m.hint = ""
        let light = RunOptions.load(d)
        m.plan = light
        let window = DeckWindow(
            contentRect: CGRect(x: 0, y: 0, width: 320, height: 430),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.backgroundColor = .clear; window.isOpaque = false
        check(!window.canBecomeKey && !window.canBecomeMain, "input focus")
        func shot(_ name: String, dark: Bool = false, w: CGFloat = 320, h: CGFloat? = nil) throws {
            let rect = CGRect(x: 0, y: 0, width: w, height: h ?? m.preferredHeight)
            window.setContentSize(rect.size)
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let v = DeckHost(rootView: DeckView(model: m)); v.sizingOptions = []
            window.contentView = v; v.frame = rect
            check(!v.acceptsFirstResponder && v.acceptsFirstMouse(for: nil), "accept nonactivating click")
            v.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.12))
            let b = v.bitmapImageRepForCachingDisplay(in: rect)!
            v.cacheDisplay(in: rect, to: b)
            try b.representation(using: .png, properties: [:])!.write(
                to: folder.appendingPathComponent(name + ".png"))
        }
        try shot("main")
        m.expanded = true; try shot("expanded", dark: true); m.escape()
        check(!m.expanded, "escape collapse")
        m.context(.fixed);
        m.change {
            $0.speed = .deep; $0.style = .explore; $0.review = true
        }
        try shot("fixed", dark: true)
        let sample = History(
            turns: [
                Turn(user: "我想了解月亮的变化。", assistant: "月亮本身不发光，我们能看见它反射的阳光。"),
                Turn(user: "换个话题，帮我挑选旅行箱。", assistant: "先看看行程和行李数量。"),
                Turn(user: "刚才的月相，能讲得简单一点吗？", assistant: "可以用手电筒和一个小球做演示。"),
            ], label: "三轮示例")
        m.plan.mask = TurnMask(sample); m.history = sample
        m.plan.mask?.selected.remove(1)
        m.show(.preview)
        try shot("preview")
        m.escape(); check(m.page == .main && m.chosen == 2, "keep choices")
        let filtered = try m.plan.apply(sample)
        check(filtered.count == 2 && !filtered.preview.contains("旅行箱"), "exclude one")
        let altered = History(turns: Array(sample.turns.reversed()), label: "different")
        do { _ = try m.plan.apply(altered); check(false, "stale history") } catch {
            check(true, "blocked reordered history")
        }
        var repeated = m.plan; repeated.mask?.selected.removeAll()
        check(try repeated.apply(sample).count == 0, "deselect all")
        let record = Revision(
            before: "初稿", after: "更新", at: Date(), style: m.plan.style, speed: m.plan.speed, options: m.plan)
        check(try record.options!.apply(sample).count == 2 && record.options!.review, "replay")
        let denied = HistoryOptions(enabled: false, automatic: false, scope: .one)
        check(try m.plan.constrained(by: denied).apply(sample).count == 0, "global off")
        let tightened = HistoryOptions(enabled: true, automatic: false, scope: .one)
        check(try m.plan.constrained(by: tightened).apply(sample).count == 0, "scope tightening")
        m.show(.save); try shot("save")
        m.escape(); check(m.page == .main, "cancel default")
        check(RunOptions.load(d) == light, "no persist on selection")
        m.plan.save(in: d)
        let saved = RunOptions.load(d)
        check(
            saved.mask == nil && saved.style == .explore && saved.review && saved.speed == .deep
                && saved.history.scope == .three, "preferences only")
        m.change { $0.style = .compare }
        check(m.stale && !m.canRun && m.history == nil, "require renewed preview")
        m.context(.none); check(m.canRun && !m.stale && m.plan.mask == nil, "explicit draft only clears gate")
        m.plan.save(in: d)
        check(!RunOptions.load(d).history.enabled && !d.bool(forKey: "noHistory"), "draft only preference")
        d.set(true, forKey: "noHistory")
        light.save(in: d);
        check(d.bool(forKey: "noHistory") && !RunOptions.load(d).history.enabled, "never reactivate")
        m.plan = RunOptions.load(d); m.context(.smart)
        check(m.plan.choice == .none, "panel locked when disabled")
        try shot("disabled")
        m.plan = light; m.status.empty = true; try shot("empty")
        check(!m.canRun, "empty denied")
        m.status = DeckStatus(browsing: true)
        try shot("narrow", w: 278, h: 328)
        m.status = DeckStatus(empty: false, available: true, undo: true)
        try shot("versions")
        m.status.pending = true; try shot("pending")
        m.status = DeckStatus(empty: false, phase: .generate, elapsed: 4)
        try shot("running", dark: true)
        m.status = DeckStatus(empty: false, failure: "暂时无法连接，请稍后重试。")
        try shot("failure")
        for width in [272.0, 328, 676, 1060, 1690] {
            for height in [256.0, 420, 680, 900] {
                let box = CGRect(x: -402, y: 102, width: width, height: height)
                let input = CGRect(x: box.minX + 20, y: box.minY + 32, width: box.width - 40, height: 78)
                for u in [0.0, 0.3, 0.5, 0.9, 1] {
                    for v in [0.0, 0.2, 0.6, 1] {
                        let pt = CGPoint(
                            x: box.minX + 26 + (width - 52) * u, y: box.minY + 24 + (height - 48) * v)
                        for h in [252.0, 431, 573, 640] {
                            let target = DeckGeometry.fit(pin: pt, window: box, input: input, height: h)
                            check(
                                box.contains(target) && target.width <= 320 && target.height <= h, "geometry")
                            if width > 750 { check(!target.contains(pt), "star visible") }
                        }
                    }
                }
            }
        }
        for speed in Speed.allCases {
            for style in Style.allCases {
                for mode in ContextChoice.allCases {
                    m.status = DeckStatus(empty: false); m.plan = light;
                    m.change {
                        $0.speed = speed; $0.style = style
                    }
                    m.context(mode)
                    check(
                        m.plan.speed == speed && m.plan.style == style && m.plan.choice == mode && m.canRun,
                        "combination")
                }
            }
        }
        print("PASS", count, "panel checks")
    }
}
