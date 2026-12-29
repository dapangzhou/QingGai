import AppKit
import Carbon.HIToolbox
import ServiceManagement

final class Hotkey {
    static let alphabet = Dictionary(
        uniqueKeysWithValues: zip(
            "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map(String.init),
            [0, 11, 8, 2, 14, 3, 5, 4, 34, 38, 40, 37, 46, 45, 31, 35, 12, 15, 1, 17, 32, 9, 13, 7, 16, 6]))
    static let labels = ["优化或取消", "还原", "对比", "深度访谈", "打开工作台", "完全隔离"]
    static let factory = [kVK_ANSI_P, kVK_ANSI_Z, kVK_ANSI_D, -1, -1, -1]
    static var codes: [Int] {
        guard let a = UserDefaults.standard.array(forKey: "v4.keys") as? [Int], a.count == 6,
            a.allSatisfy({ $0 == -1 || alphabet.values.contains($0) })
        else { return factory }; return a
    }
    var registered: Int { keys.count }
    private var handler: EventHandlerRef?
    private var keys = [UInt32: EventHotKeyRef]()
    var enabled: Bool { keys[1] != nil }
    var onTap: ((UInt32) -> Void)?
    init() {
        var spec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, ptr in
                guard let ptr = ptr, let event = event else { return noErr }
                var hot = EventHotKeyID()
                GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                    MemoryLayout<EventHotKeyID>.size, nil, &hot)
                if hot.signature == 0x51474950 {
                    let owner = Unmanaged<Hotkey>.fromOpaque(ptr).takeUnretainedValue()
                    owner.onTap?(hot.id)
                }
                return noErr
            }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
    func set(_ active: Bool) {
        if !active {
            for key in keys.values { UnregisterEventHotKey(key) }
            keys.removeAll(); return
        }
        for (index, code) in Self.codes.enumerated() where code >= 0 {
            let id = UInt32(index + (index < 3 ? 1 : 2))
            if keys[id] != nil { continue }
            var value: EventHotKeyRef?
            let hot = EventHotKeyID(signature: 0x51474950, id: id)
            if RegisterEventHotKey(
                UInt32(code), UInt32(controlKey | optionKey), hot, GetApplicationEventTarget(), 0, &value)
                == noErr
            {
                keys[id] = value
            }
        }
    }
    func escape(_ active: Bool) {
        if !active {
            if let key = keys.removeValue(forKey: 4) { UnregisterEventHotKey(key) }
        } else if keys[4] == nil {
            var value: EventHotKeyRef?
            let key = EventHotKeyID(signature: 0x51474950, id: 4)
            if RegisterEventHotKey(UInt32(kVK_Escape), 0, key, GetApplicationEventTarget(), 0, &value)
                == noErr
            {
                keys[4] = value
            }
        }
    }
    deinit { set(false); if let h = handler { RemoveEventHandler(h) } }
}
@MainActor final class Floating {
    let win: NSPanel
    let badge = Mist(frame: NSRect(x: 0, y: 0, width: 52, height: 48))
    let strip: NSPanel
    var input = CGRect.zero
    let note: NSPanel
    let label = NSTextField(labelWithString: "")
    var activeTip = ""
    var forceNote = false
    let store: PinStore
    var area: PlacementArea?
    var automatic = CGPoint.zero
    var pin = CGPoint.zero
    var grip: Grip?
    var lastAvailable: Composer?
    var didPlace: (() -> Void)?
    var presented: Bool { win.isVisible && !badge.suspended }
    var locked: Bool { store.locked }
    func lock(_ flag: Bool) {
        if flag, let area, store.saved == nil { store.saved = WindowPin(pin, in: area.window) }
        store.locked = flag
        if flag { badge.abortPress() }
    }
    func reset() {
        badge.abortPress(); grip = nil; store.reset()
        if let area { pin = automatic; screen = area.visible(pin); place() }
    }
    func move(_ origin: CGPoint, _ point: CGPoint, release: Bool) {
        guard let area, !store.locked else { grip = nil; return }
        if grip == nil { grip = Grip(origin, pin: pin); note.orderOut(nil) }
        guard var g = grip else { return }
        g.cursor = point; grip = g
        let v = area.visible(point)
        let next = g.pin(in: v)
        let snapped = PlacementArea.clamp(next, in: v, snap: store.snapping)
        badge.snapHint =
            !release && store.snapping
            && (next != snapped || next.x == v.minX + 26 || next.x == v.maxX - 26 || next.y == v.minY + 24
                || next.y == v.maxY - 24)
        pin = release ? snapped : next; screen = v
        if release {
            grip = nil; store.saved = WindowPin(pin, in: area.window); didPlace?()
        }
        place()
    }
    var screen: CGRect = .zero
    var fading = false
    init(store: PinStore = PinStore()) {
        self.store = store
        func panel(_ size: CGSize) -> NSPanel {
            let p = NSPanel(
                contentRect: CGRect(origin: .zero, size: size),
                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isMovable = false; p.isMovableByWindowBackground = false; p.backgroundColor = .clear;
            p.isOpaque = false; p.level = .floating; p.hidesOnDeactivate = false
            p.isFloatingPanel = true; p.becomesKeyOnlyIfNeeded = true; p.hasShadow = true;
            p.isReleasedWhenClosed = false
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary];
            p.animationBehavior = .none
            return p
        }
        win = panel(badge.frame.size); win.contentView = badge; win.hasShadow = false
        strip = panel(CGSize(width: 180, height: 38)); strip.contentView = badge.ribbon;
        strip.hasShadow = false
        note = panel(CGSize(width: 100, height: 30)); note.ignoresMouseEvents = true
        let back = NSView(); back.wantsLayer = true; back.layer?.cornerRadius = 10
        back.layer?.backgroundColor = NSColor(srgbRed: 0.103, green: 0.105, blue: 0.151, alpha: 0.95).cgColor
        label.textColor = .white; label.font = .systemFont(ofSize: 12, weight: .medium);
        label.lineBreakMode = .byTruncatingTail
        back.addSubview(label); note.contentView = back
        badge.setAccessibilityElement(true); badge.setAccessibilityRole(.button)
        badge.drag = { [weak self] origin, point, release in self?.move(origin, point, release: release) }
        badge.dragAborted = { [weak self] in self?.grip = nil }
        badge.isLocked = { [weak self] in self?.store.locked ?? true }
        badge.moveRibbon = { [weak self] rect in
            guard let self else { return }
            guard let rect else { self.strip.orderOut(nil); return }
            self.strip.setFrame(rect, display: true)
            if self.win.isVisible && !self.strip.isVisible {
                self.strip.order(.below, relativeTo: self.win.windowNumber)
            }
        }
    }
    func place() {
        guard !screen.isEmpty else { return }
        let scale = max(1, win.backingScaleFactor)
        let origin = CGPoint(
            x: ((pin.x - 26) * scale).rounded() / scale, y: ((pin.y - 24) * scale).rounded() / scale)
        if win.frame.origin != origin { win.setFrameOrigin(origin) }
        badge.locate(CGPoint(x: win.frame.midX, y: win.frame.midY), in: screen, avoid: input)
    }
    func configure(_ region: PlacementArea, input: CGRect, temporary: Bool = false) {
        area = region; self.input = input; automatic = region.automatic(input)
        if store.locked && store.saved == nil && !temporary {
            store.saved = WindowPin(automatic, in: region.window)
        }
        if let grip {
            screen = region.visible(grip.cursor)
            pin = grip.pin(in: screen)
        } else {
            let target = store.saved?.center(in: region.window) ?? automatic
            screen = region.visible(target)
            pin = PlacementArea.clamp(target, in: screen)
        }
        place()
    }
    func show(_ f: Composer, state: HUD, notify: Bool, showButton: Bool) {
        if lastAvailable?.identical(to: f) != true { badge.abortPress(); grip = nil }
        lastAvailable = f
        display(window: f.winFrame, input: f.frame, state: state, notify: notify, showButton: showButton)
    }
    var waiting: Bool { presented && lastAvailable == nil }
    func showWaiting(window: CGRect, tip: String = "") {
        if lastAvailable != nil { badge.abortPress(); grip = nil }
        lastAvailable = nil
        let hud = HUD(tip: tip, browsing: true, empty: true, waiting: true)
        display(window: window, input: nil, state: hud, notify: !tip.isEmpty, showButton: true)
    }
    private func display(window frame: CGRect, input: CGRect?, state: HUD, notify: Bool, showButton: Bool) {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let window = PlacementArea.fromAX(frame, top: top)
        guard let region = PlacementArea(window: window, screens: NSScreen.screens.map({ $0.visibleFrame }))
        else { hide(); return }
        // A window-only anchor is geometry, never a target for focus or paste.
        let target =
            input.map { PlacementArea.fromAX($0, top: top) }
            ?? CGRect(x: window.maxX - 36, y: window.minY + 100, width: 14, height: 12)
        configure(region, input: target, temporary: input == nil)
        activeTip = state.tip; forceNote = notify
        if showButton {
            if fading { fading = false; win.alphaValue = 1; win.ignoresMouseEvents = false }
            badge.show(state, settings: .current)
            if !win.isVisible { win.orderFrontRegardless() }
            if badge.ribbon.dock != nil && !strip.isVisible {
                strip.order(.below, relativeTo: win.windowNumber)
            }
        } else {
            badge.suspend(); win.orderOut(nil)
        }
        renderNote()
    }
    func renderNote() {
        guard grip == nil, !screen.isEmpty, forceNote, !badge.toolsOpen, !badge.controlOpen,
            !activeTip.isEmpty
        else { note.orderOut(nil); return }
        label.stringValue = activeTip; label.sizeToFit()
        let size = CGSize(width: min(510, screen.width - 16, label.frame.width + 24), height: 30)
        label.frame = CGRect(
            x: 12, y: floor((30 - label.frame.height) / 2), width: size.width - 24, height: label.frame.height
        )
        let x = max(screen.minX + 8, min(win.frame.midX - size.width / 2, screen.maxX - size.width - 6))
        var y = max(screen.minY, min(screen.maxY - 30, pin.y + 62 > screen.maxY ? pin.y - 58 : pin.y + 28))
        if strip.isVisible && strip.frame.intersects(CGRect(x: x, y: y, width: size.width, height: 30)) {
            y = max(screen.minY, min(screen.maxY - 30, strip.frame.minY >= pin.y ? pin.y - 58 : pin.y + 28))
        }
        note.setFrame(CGRect(x: x, y: y, width: size.width, height: 30), display: true)
        if !note.isVisible { note.orderFrontRegardless() }
    }
    func hide(animated: Bool = false) {
        lastAvailable = nil; grip = nil
        note.orderOut(nil)
        if animated && badge.prefs.motion && win.isVisible {
            if fading { return }
            fading = true; win.ignoresMouseEvents = true; badge.suspend()
            NSAnimationContext.runAnimationGroup(
                { context in
                    context.duration = 0.14
                    win.animator().alphaValue = 0
                },
                completionHandler: { [weak self] in
                    MainActor.assumeIsolated {
                        guard let self, self.fading else { return }
                        self.hide()
                    }
                })
            return
        }
        badge.suspend()
        if win.isVisible { win.orderOut(nil) }
        if fading { fading = false; win.alphaValue = 1; win.ignoresMouseEvents = false }
    }
}
