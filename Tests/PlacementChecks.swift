import AppKit

@main @MainActor struct PositionTests {
    static func main() throws {
        let app = NSApplication.shared; app.setActivationPolicy(.prohibited)
        var count = 0
        func check(_ yes: Bool, _ name: String) {
            guard yes else { print("FAIL", name); exit(1) }
            count += 1
        }
        func near(_ a: CGPoint, _ b: CGPoint, _ tolerance: Double = 0.01) -> Bool {
            hypot(a.x - b.x, a.y - b.y) < tolerance
        }
        let suite = CommandLine.arguments[1]
        let d = UserDefaults(suiteName: suite)!
        let store = PinStore(d)
        let desktop = CGRect(x: 0, y: 50, width: 1470, height: 873)
        let window = CGRect(x: 55, y: 98, width: 900, height: 700)
        let input = CGRect(x: 130, y: 154, width: 647, height: 120)
        let target = CGPoint(x: 244, y: 537)
        let region = PlacementArea(window: window, screens: [desktop])!
        if CommandLine.arguments.contains("--read") {
            check(store.locked && store.saved != nil, "persistent lock")
            check(near(store.saved!.center(in: window), target), "persist after process restart")
            d.removePersistentDomain(forName: suite)
            print("PASS", count, "restart checks")
            return
        }
        check(!store.locked && !store.snapping && store.saved == nil, "factory positioning")
        check(
            PlacementArea.fromAX(CGRect(x: -380, y: -120, width: 310, height: 60), top: 956)
                == CGRect(x: -380, y: 1016, width: 310, height: 60), "AX top left conversion")
        for box in [
            window, CGRect(x: -1470, y: 0, width: 1470, height: 850),
            CGRect(x: 220, y: 0, width: 325, height: 390), CGRect(x: 1520, y: 1070, width: 920, height: 650),
        ] {
            for a in [0.0, 0.25, 0.5, 0.75, 1.0] {
                let pin = CGPoint(x: box.minX + 26 + (box.width - 52) * a, y: box.midY)
                for width in [46.0, 48, 122, 190, 252, 312] {
                    guard let d = Dock.plan(pin, in: box, avoid: .zero, span: width, details: true) else {
                        print(pin, box, width); check(false, "no layout"); return
                    }
                    check(box.contains(d.frame), "edge clamp")
                    check(!d.frame.intersects(circ(pin.x, pin.y, 20)), "no overlap with fixed star")
                    let start = CGPoint(x: d.frame.midX, y: d.frame.midY)
                    let g = Grip(start, pin: pin)
                    check(near(g.pin(in: box), pin), "drag from strip")
                    var g2 = g; g2.cursor.y += 20
                    check(near(g2.pin(in: box), CGPoint(x: pin.x, y: pin.y + 20)), "drag mapping")
                }
            }
        }
        let closed = PlacementArea(
            window: CGRect(x: -1900, y: 12, width: 230, height: 255), screens: [desktop])
        check(closed == nil, "not visible")
        let multi = PlacementArea(
            window: CGRect(x: -580, y: 82, width: 1341, height: 533),
            screens: [desktop, CGRect(x: -876, y: 0, width: 876, height: 737)])!
        check(multi.visible(.init(x: -15, y: 210)).maxX == 0, "left screen")
        check(multi.visible(.init(x: 3, y: 250)).minX == 0, "right screen")
        let leading = WindowPin(.init(x: window.minX + 40, y: window.maxY - 38), in: window)
        let resized = CGRect(x: 31, y: 88, width: 603, height: 510)
        check(
            near(leading.center(in: resized), CGPoint(x: resized.minX + 40, y: resized.maxY - 38)),
            "edge inset")
        let middle = WindowPin(.init(x: window.midX, y: window.midY), in: window)
        check(near(middle.center(in: resized), CGPoint(x: resized.midX, y: resized.midY)), "relative center")
        let f = Floating(store: store), v = f.badge
        var shell = CodexShell()
        for role in ["AXWindow", "AXButton", "AXButton", "AXButton"] + Array(repeating: "AXGroup", count: 5) {
            shell.visit(role)
        }
        check(shell.matches(complete: true, bounds: window), "Codex empty renderer regression")
        check(!shell.matches(complete: false, bounds: window), "no standby for partial scan")
        check(!shell.matches(complete: true, bounds: input), "no standby for small panels")
        for role in ["AXWebArea", "AXDialog", "AXSheet", "AXTextField", "AXSearchField", "AXTextArea"] {
            var other = shell; other.visit(role)
            check(!other.matches(complete: true, bounds: window), "reject non-shell " + role)
        }
        var recovery = RendererRecovery()
        check(recovery.check(now: 10, shell: true) && recovery.waiting, "retry empty renderer")
        check(!recovery.check(now: 10.5, shell: true) && recovery.waiting, "stay visible during cooldown")
        check(recovery.check(now: 11, shell: true), "same PID retry")
        check(!recovery.check(now: 12, shell: true), "retry backoff")
        check(!recovery.check(now: 12.1, shell: false) && !recovery.waiting, "renderer recovered")
        check(recovery.check(now: 12.2, shell: true), "second renderer reload")
        let display = NSScreen.screens.first!.visibleFrame
        let axWindow = PlacementArea.fromAX(display, top: NSScreen.screens.first!.frame.maxY)
        f.showWaiting(window: axWindow)
        check(f.waiting && f.presented && f.lastAvailable == nil, "visible standby without write target")
        check(display.contains(f.win.frame), "standby stays on screen")
        check(store.saved == nil, "standby does not move saved pin")
        let mock = AXUIElementCreateApplication(getpid())
        let editor = Composer(pid: getpid(), window: mock, field: mock, frame: axWindow.insetBy(dx: 60, dy: 80), winFrame: axWindow)
        f.show(editor, state: HUD(empty: true), notify: false, showButton: true)
        check(f.presented && !f.waiting && f.lastAvailable != nil, "restore normal editor without restart")
        f.showWaiting(window: axWindow, tip: "正在重新连接")
        check(f.lastAvailable == nil && f.note.isVisible, "discard stale target and display reconnect hint")
        f.hide()
        check(!f.presented && !f.waiting && !f.note.isVisible, "hide all when leaving host")
        f.area = nil
        f.lock(true)
        f.configure(region, input: input)
        let lockedPin = f.pin
        f.configure(region, input: input.offsetBy(dx: 0, dy: 117))
        check(near(lockedPin, f.pin) && store.saved != nil, "lock before first show")
        f.reset()
        var taps = 0, moves = 0
        f.didPlace = { moves += 1 }; v.action = { _ in taps += 1 }
        var serial = 1.0
        let k = MistOptions(effects: 2)
        func prepare(_ p: Phase, _ n: Double = 0) {
            serial += 1
            f.configure(region, input: input)
            v.show(HUD(phase: p, started: Timing.now - serial, elapsed: 8, count: 2), settings: k)
            v.drawAt(Timing.now + n)
        }
        func press(_ stop: Bool = false) -> (CGPoint, CGPoint) {
            let local = CGPoint(x: v.hit.midX, y: v.hit.midY)
            let point = CGPoint(x: f.win.frame.minX + local.x, y: f.win.frame.midY)
            v.beginPress(screen: point, local: local)
            return (point, local)
        }
        for p in [Phase.idle, .manual, .undoable, .done, .error, .generate, .review, .write] {
            prepare(p)
            let before = taps
            v.acceptedAt = -Double.infinity
            let (initial, local) = press(p.canStop)
            check(taps == before, "no action on mouse down")
            v.movePress(to: CGPoint(x: initial.x + 3, y: initial.y), release: true, local: local)
            check(
                taps == before + ([Phase.idle, .manual, .done, .undoable].contains(p) ? 1 : 0),
                "click semantics \(p)")
            let old = taps, oldMoves = moves
            let (start, loc) = press()
            let shift = CGPoint(x: start.x + 4, y: start.y)
            v.movePress(to: shift, release: false, local: loc)
            v.movePress(to: start, release: true, local: loc)
            check(taps == old && moves == oldMoves + 1, "drag returning to origin \(p)")
            let (_, pt) = press(p.canStop)
            v.movePress(to: target, release: false, local: pt)
            check(f.grip != nil, "active drag")
            check(
                v.disk.shadowOpacity == 0 && v.disk.shadowPath == nil && !f.win.hasShadow,
                "no shadow while dragging")
            f.configure(region, input: input.offsetBy(dx: 0, dy: 101))
            check(f.win.frame.insetBy(dx: -1, dy: -1).contains(target), "retained through tick \(p)")
            v.movePress(to: target, release: true, local: pt)
            check(taps == old && moves == oldMoves + 2, "drag never activates \(p)")
            let retained = f.pin
            f.configure(region, input: input.offsetBy(dx: 42, dy: 50))
            check(near(f.pin, retained), "release remembered")
            store.reset()
        }
        prepare(.generate)
        let old = taps
        let (start, local) = press(true)
        v.movePress(to: target, release: false, local: local)
        prepare(.done); prepare(.undoable)
        v.movePress(to: target, release: true, local: local)
        check(taps == old, "response during drag")
        prepare(.generate)
        _ = press(true); prepare(.done)
        v.movePress(to: start, release: true, local: local)
        check(taps == old, "phase changed mid press")
        prepare(.idle)
        let (a, b) = press()
        v.movePress(to: CGPoint(x: a.x + 24, y: a.y), release: false, local: b)
        let previous = store.saved
        f.hide()
        v.movePress(to: target, release: true, local: b)
        check(
            previous == store.saved && f.grip == nil && v.press == nil && taps == old,
            "aborted by window switch")
        f.reset(); prepare(.idle)
        let (_, l) = press()
        v.movePress(to: target, release: true, local: l)
        check(near(f.pin, target, 1), "exact drop")
        check(near(store.saved!.center(in: window), target, 1), "save")
        f.lock(true)
        let (at, loc) = press()
        v.movePress(to: CGPoint(x: at.x + 105, y: at.y + 19), release: true, local: loc)
        check(near(f.pin, target, 1) && taps == old, "locked drag not click")
        v.acceptedAt = -Double.infinity
        _ = press(); v.movePress(to: at, release: true, local: loc)
        check(taps == old + 1, "lock retains click")
        f.reset(); prepare(.idle)
        check(store.saved == nil && !store.locked && near(f.pin, region.automatic(input)), "reset")
        let x = window.minX + 34
        let snapTarget = CGPoint(x: x, y: window.midY)
        check(near(PlacementArea.clamp(snapTarget, in: window), snapTarget), "free by default")
        d.set(true, forKey: PinStore.snapKey)
        let (_, s) = press()
        v.movePress(to: snapTarget, release: true, local: s)
        check(abs(f.pin.x - (window.minX + 26)) < 0.1, "optional snap")
        f.reset(); f.hide()
        d.set(Data("broken".utf8), forKey: PinStore.savedKey)
        check(store.saved == nil, "corrupt pin falls back")
        store.saved = WindowPin(target, in: window); store.locked = true
        d.synchronize()
        print("PASS", count, "placement and gesture checks")
    }
}
