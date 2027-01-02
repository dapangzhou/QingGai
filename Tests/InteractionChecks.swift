import AppKit

@main @MainActor struct InteractionChecks {
    static func main() throws {
        let app = NSApplication.shared; app.setActivationPolicy(.prohibited)
        let out = URL(fileURLWithPath: CommandLine.arguments[1])
        var count = 0
        func check(_ ok: Bool, _ description: String) {
            guard ok else { print("FAIL", description); exit(1) }; count += 1
        }
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 500, height: 158), styleMask: .borderless,
            backing: .buffered, defer: false)
        let demo = Playground(frame: window.frame)
        window.contentView = demo; demo.layoutSubtreeIfNeeded(); demo.position()
        let star = demo.badge, bar = star.ribbon
        let saved = PinStore().saved
        let light = MistOptions(effects: 2, theme: 1)
        demo.config = light
        func wait(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
        func save(_ name: String) throws {
            demo.layoutSubtreeIfNeeded()
            star.drawAt(Timing.now + 0.5)
            let rep = demo.bitmapImageRepForCachingDisplay(in: demo.bounds)!
            demo.cacheDisplay(in: demo.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])!.write(
                to: out.appendingPathComponent(name + ".png"))
        }
        func press(_ p: CGPoint, inBar: Bool = false, at now: Double = Timing.now) {
            let src: NSView = inBar ? bar : star
            let pt = window.convertPoint(toScreen: src.convert(p, to: nil))
            star.beginPress(screen: pt, local: p, bar: inBar)
            star.movePress(to: pt, release: true, local: p, bar: inBar, now: now)
        }
        func point(_ a: QuickAction) -> CGPoint {
            let r = bar.content.targets(bar.dock!).first { $0.0 == a }!.1
            return CGPoint(x: r.midX, y: r.midY)
        }
        let mid = CGPoint(x: 26, y: 24)
        let origin = demo.center
        demo.choose(0)
        try save("idle")
        star.setNear(true); wait(0.32); check(!star.toolsOpen, "no accidental hover")
        wait(0.36); check(star.toolsOpen && bar.active, "hover after 400ms")
        check(bar.content.actions == [.optimize, .interview, .preview, .more], "draft actions")
        check(bar.dock?.side == .left && star.frame.midX == origin.x, "right side fixed pin")
        check(bar.dock!.insetForStar > 0 && bar.dock!.frame.contains(origin), "glass joins star")
        check(
            bar.content.targets(bar.dock!).allSatisfy { $0.1.maxX < bar.bounds.width - 26 },
            "no star collision")
        try save("tools")
        star.setNear(false); wait(0.12); star.setNear(true, bar: true); wait(0.25)
        check(star.toolsOpen && bar.active, "cross gap")
        let one = point(.preview), two = point(.interview)
        star.beginPress(screen: .zero, local: one, bar: true)
        star.movePress(to: .zero, release: true, local: two, bar: true)
        check(star.toolsOpen && demo.state.phase == .idle, "same control required")
        press(one, inBar: true)
        check(demo.label.contains("上文示例") && !star.toolsOpen, "local preview")
        star.setNear(false, bar: true); star.setNear(true); star.reveal()
        star.setNear(false); wait(0.4)
        check(!star.toolsOpen && bar.isHidden, "leave delay")
        star.setNear(true); star.reveal()
        star.dismiss(); check(!star.toolsOpen && bar.isHidden, "escape close")
        star.reveal(); check(!star.toolsOpen, "no reopen under cursor")
        star.setNear(false)
        demo.choose(5); star.setNear(true); star.reveal()
        check(bar.content.actions == [.focus, .more], "empty tools")
        star.setNear(false); star.dismiss()
        check(abs(star.base - 0.7) < 0.01, "empty opacity")
        var idle = HUD(); idle.browsing = true; star.show(idle, settings: light)
        check(abs(star.base - 0.55) < 0.01, "browse opacity")
        idle.waiting = true; star.show(idle, settings: light)
        star.setNear(true); star.reveal()
        check(!star.toolsOpen && star.primary(.idle) == .focus, "connecting cannot offer rewrite")
        check(abs(star.base - 0.75) < 0.01 && star.toolTip != nil, "connecting indicator")
        star.setNear(false)
        demo.choose(0); check(abs(star.base - 0.9) < 0.01, "draft opacity")
        star.acceptedAt = -Double.infinity
        press(mid)
        check(demo.state.phase == .generate && bar.active, "demo optimize")
        press(mid)
        check(demo.state.phase == .generate, "click processing badge inert")
        press(point(.stop), inBar: true)
        check(demo.state.phase == .generate, "350ms guard")
        let pinBefore = star.frame
        let stop = point(.stop)
        let before = bar.convert(stop, to: demo)
        star.setNear(true); star.reveal()
        let after = bar.convert(point(.stop), to: demo)
        check(
            !bar.content.detail.isEmpty && before == after && pinBefore == star.frame,
            "fixed stop under detail")
        try save("running")
        wait(0.39); press(point(.stop), inBar: true)
        check(demo.state.phase == .cancelled, "stop only on square")
        star.setNear(false); demo.choose(2)
        try save("success")
        check(bar.content.actions == [.undo] && bar.active, "only undo on completion")
        check(star.lastAX == "撤销上次优化" && star.toolTip == star.lastAX, "undo action and tooltip")
        check(star.check.isHidden && !star.center.isHidden && star.spectrum.opacity == 0, "single undo arrow")
        star.acceptedAt = -Double.infinity
        press(mid)
        check(demo.state.phase == .restored && !demo.history, "immediate undo on the arrow")
        check(!star.accessibilityPerformPress(), "no additional undo after restoring")
        demo.choose(2)
        check(star.accessibilityPerformPress() && !demo.history, "accessible undo")
        demo.choose(2)
        star.acceptedAt = -Double.infinity
        press(point(.undo), inBar: true)
        check(demo.state.phase == .restored && !demo.history, "immediate undo on the label")
        demo.choose(2)
        let t = demo.state.verified
        for effects in [0, 1, 2] {
            for celebrate in [false, true] {
                let settings = MistOptions(effects: effects, celebrate: celebrate)
                for (interval, expected) in [
                    (0.0, Phase.done), (1.99, .done), (2, .undoable), (7.99, .undoable), (8, .idle),
                    (9, .idle),
                ] {
                    let beat = star.timeline.sample(at: t + interval, options: settings)
                    check(beat.phase == expected, "timed action \(interval), \(effects), \(celebrate)")
                }
            }
        }
        star.drawAt(t + 2.2)
        check(star.primary(star.visiblePhase) == .undo, "compact arrow undoes at 2s")
        check(bar.dock == nil && star.lastAX == "撤销上次优化", "collapsed undo label")
        var gesture = PointerPress(
            start: .zero, phase: .done, started: t, action: .undo, fromBar: false, locked: false)
        gesture.sample(.zero)
        check(gesture.accepts(.undoable, started: t, action: .undo, onBar: false), "same arrow across 2s")
        check(!gesture.accepts(.undoable, started: t + 1, action: .undo, onBar: false), "no cross-run undo")
        star.drawAt(t + 8.01)
        check(
            !gesture.accepts(
                star.visiblePhase, started: t, action: star.primary(star.visiblePhase), onBar: false),
            "8s hold no click")
        check(star.primary(star.visiblePhase) == .optimize, "optimize after 8s")
        check(star.toolTip != "撤销上次优化" && star.lastAX == "优化提示词", "undo label expires")
        demo.choose(2); star.setNear(true); star.drawAt(Timing.now + 2.5)
        check(!star.toolsOpen, "stationary cursor after success")
        demo.state.verified = Timing.now - 4; star.show(demo.state, settings: light)
        star.setNear(false); star.setNear(true); star.reveal()
        check(bar.content.actions == [.undo] && bar.active, "hover exposes only undo")
        try save("undo-tools")
        star.acceptedAt = -Double.infinity; press(point(.undo), inBar: true)
        check(demo.state.phase == .restored && !demo.history, "restore")
        star.setNear(false); demo.choose(4)
        try save("error")
        star.acceptedAt = -Double.infinity; press(mid)
        check(demo.state.phase == .error, "red icon does not retry")
        press(point(.retry), inBar: true)
        check(demo.state.phase == .generate, "explicit retry")
        demo.config.theme = 2; demo.choose(3)
        try save("check-dark")
        star.acceptedAt = -Double.infinity; press(point(.verify), inBar: true)
        check(demo.label.contains("对比示例"), "review")
        demo.choose(0)
        star.setNear(true); star.reveal()
        try save("tools-dark")
        star.setNear(false); star.dismiss()
        let old = window.convertPoint(toScreen: star.convert(mid, to: nil))
        star.beginPress(screen: old, local: mid)
        let new = window.convertPoint(toScreen: CGPoint(x: 51, y: 82))
        star.movePress(to: new, release: false, local: mid)
        star.movePress(to: new, release: true, local: mid)
        check(abs(demo.center.x - 51) < 1 && PinStore().saved == saved, "isolated preview drag")
        star.setNear(false); star.setNear(true); star.reveal()
        check(bar.dock?.side == .right, "left edge")
        try save("left-dark")
        let narrow = CGRect(x: 0, y: 0, width: 309, height: 424)
        let high = Dock.plan(CGPoint(x: 155, y: 40), in: narrow, avoid: .zero, span: 185, details: true)
        let low = Dock.plan(CGPoint(x: 155, y: 390), in: narrow, avoid: .zero, span: 185, details: true)
        check(high?.side == .above && low?.side == .below, "vertical layouts")
        let fake = HUD(phase: .generate, started: Timing.now - 2)
        star.show(fake, settings: MistOptions())
        star.drawAt(Timing.now + 0.15)
        check(star.link?.isPaused == false, "animate")
        demo.config = light
        star.setNear(false); star.setNear(false, bar: true)
        demo.choose(2)
        check(star.visiblePhase == .done, "wall clock success")
        wait(2.12)
        check(star.visiblePhase == .undoable && star.primary(star.visiblePhase) == .undo, "wall clock 2s")
        star.setNear(true); wait(0.69)
        check(star.toolsOpen && bar.active, "live hover")
        wait(1.30)
        demo.state.phase = .undoable
        star.show(demo.state, settings: light)
        check(star.toolsOpen, "changing notice text does not cancel tools")
        let pressed = point(.undo)
        star.beginPress(screen: .zero, local: pressed, bar: true)
        wait(4.08)
        check(star.visiblePhase == .idle && !star.toolsOpen, "wall clock 8s")
        star.movePress(to: .zero, release: true, local: pressed, bar: true)
        check(
            demo.history && star.primary(star.visiblePhase) == .optimize,
            "hold across timeout no unintended action")
        press(mid)
        check(demo.state.phase == .generate, "actual click on star after 8s")
        let hit = point(.stop)
        let dragStart = window.convertPoint(toScreen: bar.convert(hit, to: nil))
        let dragEnd = CGPoint(x: dragStart.x + 45, y: dragStart.y + 12)
        let oldPin = demo.center
        star.beginPress(screen: dragStart, local: hit, bar: true)
        star.movePress(to: dragEnd, release: false, local: hit, bar: true)
        demo.choose(2)
        check(!bar.isHidden && !bar.active && star.press != nil, "keep mouse capture through response")
        star.movePress(to: dragEnd, release: true, local: hit, bar: true)
        check(
            demo.center.x == oldPin.x + 45 && demo.history && star.press == nil && demo.state.phase == .done,
            "strip drag through response")
        demo.stop(); check(star.link == nil && demo.monitor == nil && !star.toolsOpen, "cleanup")
        print("PASS", count, "interaction and sandbox checks")
    }
}
