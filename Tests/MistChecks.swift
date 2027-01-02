import AppKit
@main @MainActor struct MistChecks {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        var count = 0
        func check(_ b: Bool, _ name: String) {
            guard b else { print("FAIL", name); exit(1) }
            count += 1
        }
        let f = Floating(store: PinStore(UserDefaults(suiteName: "local.qinggai.\(UUID())")!)), v = f.badge
        let visible = CGRect(x: 0, y: 50, width: 1470, height: 873)
        let sample = CGRect(x: 200, y: 165, width: 592, height: 120)
        f.configure(PlacementArea(window: visible, screens: [visible])!, input: sample)
        let home = f.win.frame
        check(
            f.win.styleMask.contains(.nonactivatingPanel) && f.strip.styleMask.contains(.nonactivatingPanel),
            "nonactivating")
        for screen in [
            visible, CGRect(x: -1800, y: 0, width: 1800, height: 1080),
            CGRect(x: 0, y: 960, width: 1040, height: 849), CGRect(x: 0, y: 0, width: 616, height: 492),
        ] {
            for width in [120.0, 300.0, screen.width - 18] {
                for q in [0.02, 0.4, 0.97] {
                    let h = CGRect(
                        x: screen.minX + 8, y: screen.minY + q * (screen.height - 45), width: width,
                        height: 44)
                    let region = PlacementArea(window: screen, screens: [screen])!
                    let p = region.automatic(h)
                    let layout = Dock.plan(p, in: screen, avoid: h, span: 203, details: false)!
                    check(screen.contains(layout.frame) && !layout.frame.intersects(h), "position")
                    check(!layout.frame.contains(p), "fixed collapsed center")
                }
            }
        }
        let now = Timing.now
        func test(_ phase: Phase, _ elapsed: Double, _ conf: MistOptions = MistOptions(), _ density: Int = 1)
        {
            var config = conf; config.density = density
            let message = HUD(
                phase: phase, started: now - elapsed, elapsed: elapsed, count: 4, speed: .deep,
                delta: "17 → 52 字", retry: true)
            v.show(message, settings: config, at: now)
            v.drawAt(now + 0.6); v.drawAt(now + 0.88)
            check(
                !f.win.hasShadow && v.group.shadowOpacity == 0
                    && v.group.sublayers?.allSatisfy({ $0.shadowOpacity == 0 && $0.shadowPath == nil })
                        == true,
                "shadow-free badge \(phase)")
            check(visible.contains(f.win.frame) && f.win.frame == home, "fixed origin")
            check(!f.win.frame.intersects(sample), "no collision")
            check(v.bounds.contains(v.hit), "pointer \(phase) \(v.hit) \(v.bounds)")
            check(v.hit.width == config.diameter + 8 && !v.containsButton(v.hit.origin), "round target")
            if ![Phase.idle, .undoable].contains(phase) {
                let row = v.ribbon
                check(row.active && row.dock != nil, "shown \(phase)")
                if phase == .done {
                    check(row.content.actions == [.undo] && row.content.tools, "single undo label")
                    check(row.content.value.isEmpty && row.content.detail.isEmpty, "no additional text")
                    check(!row.isAccessibilityElement() && v.accessibilityLabel() == "撤销上次优化", "single AX control")
                    let hit = row.content.targets(row.dock!)[0].1
                    check(hit.width >= 44 && row.action(.init(x: hit.midX, y: hit.midY)) == .undo, "undo target")
                } else {
                    check(!row.content.title.isEmpty, "legible \(phase) \(density) \(elapsed)")
                }
                check(row.alphaValue > 0.9, "visible label")
                check(row.content.actions.contains(.stop) == phase.canStop, "can cancel \(phase)")
                check(
                    visible.contains(row.dock!.frame) && !sample.intersects(row.dock!.frame),
                    "bar avoids input")
            }
        }
        for i in 0...2 {
            for d in 0...2 {
                for phase in [
                    Phase.context, .generate, .review, .check, .write, .done, .manual, .undoable, .error,
                    .cancelled, .restoring, .restored, .idle,
                ] {
                    test(phase, 3, MistOptions(effects: i, theme: i, scale: i), d)
                }
            }
        }
        for elapsed in [10.1, 20.1, 31.0] { test(.generate, elapsed) }
        test(.generate, 5, MistOptions(), 2)
        let r = v.ribbon
        check(r.content.detail.contains("深度") && r.content.detail.contains("4 轮"), "context label")
        let stop = r.content.targets(r.dock!).first!.1
        check(stop.width >= 30 && r.action(.init(x: stop.midX, y: stop.midY)) == .stop, "cancel target")
        let first = v.arc.transform
        v.drawAt(now + 1.1); check(!CATransform3DEqualToTransform(first, v.arc.transform), "ring movement")
        test(.review, 7)
        check(r.content.title == "正在复核", "deep review")
        test(.done, 9)
        check(v.check.isHidden && !v.center.isHidden && v.visiblePhase == .done, "confirmed undo arrow")
        v.drawAt(now + 3.6); v.drawAt(now + 3.9)
        check(v.visiblePhase == .undoable && r.dock == nil, "return to arrow")
        check(v.primary(.undoable) == .undo && v.toolTip == "撤销上次优化", "collapsed undo")
        v.show(HUD(phase: .done, started: now, verified: now), settings: MistOptions(tools: false))
        v.drawAt(now + 0.25)
        check(r.dock == nil && v.primary(v.visiblePhase) == .undo, "compact mode keeps undo on arrow")
        test(.manual, 7); v.drawAt(now + 6)
        check(v.visiblePhase == .manual && r.dock == nil, "pending compact")
        test(.idle, 0); v.drawAt(now + 1.2)
        check(v.link?.isPaused == true, "no idle frames")
        test(.generate, 3, MistOptions(reduced: true, opaque: true))
        check(!v.prefs.transparent && v.link?.isPaused == true, "follow accessibility")
        f.hide(); check(v.link == nil && v.suspended && !f.strip.isVisible, "release link")
        print("PASS", count, "glass UI checks")
    }
}
