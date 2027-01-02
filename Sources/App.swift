import Cocoa
import SwiftUI
import ServiceManagement

#if !QINGGAI_TEST && !QINGGAI_LOOPBACK
    @main
#endif
@MainActor final class QingGai: NSObject, NSApplicationDelegate, NSMenuDelegate {
    nonisolated static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "4.0.4"
    }
    static var candidate: Bool { Bundle.main.bundleIdentifier?.hasSuffix(".candidate") == true }
    static func main() {
        // Explicit read-only troubleshooting. Never print a draft, URL, title or identifier.
        if CommandLine.arguments.contains("--check-chat") {
            guard let c = Composer.active() else {
                print("未连接。请核对权限，并将光标放在前台聊天输入框。")
                exit(2)
            }
            let stamp = ThreadStamp(c)
            let watch = WriteGuard()
            watch.watch(c)
            let focused = watch.observingFocus
            let selection = c.selectedRange != nil
            let direct = c.supportsValueWrite || (c.supportsSelectionWrite && c.writable("AXSelectedTextRange"))
            let method = direct ? "原生写入" : "剪贴板兼容"
            print(stamp.target, stamp.status, "焦点监听", focused, "选区范围", selection, "编辑器路径", method)
            let stable = Composer.active().map { stamp.matches($0) } == true
            exit(stable && stamp.canWrite && (stamp.identified || focused) && selection ? 0 : 3)
        }
        if candidate && CommandLine.arguments.contains("--check-candidate") {
            NSApplication.shared.setActivationPolicy(.prohibited)
            let delegate = QingGai()
            delegate.applicationDidFinishLaunching(
                Notification(name: NSApplication.didFinishLaunchingNotification))
            RunLoop.main.run(until: Date().addingTimeInterval(0.5))
            guard delegate.standalone, delegate.timer == nil, delegate.hot.registered == 0,
                let window = delegate.studioWindow, window.contentView != nil, !window.isVisible,
                NSApp.mainMenu?.items.last?.submenu?.items.contains(where: { $0.keyEquivalent == "v" })
                    == true,
                Vault.service.hasSuffix(".candidate.go"), SafeFile.domain.hasSuffix(".candidate")
            else { print("FAIL candidate smoke"); exit(1) }
            print("PASS 候选版启动、独立窗口、编辑菜单、钥匙串与存储标识隔离、未启用快捷键和监听")
            for host in ChatAccess.installed {
                let running = !NSRunningApplication.runningApplications(withBundleIdentifier: host).isEmpty
                print(ChatAccess.name(host), host, "running", running, "authorized", ChatAccess.allowed(host: host))
            }
            if CommandLine.arguments.contains("--observe-idle") {
                withExtendedLifetime(delegate) {
                    RunLoop.main.run(until: Date().addingTimeInterval(125))
                }
            }
            window.contentView = nil
            exit(0)
        }
        if CommandLine.arguments.contains("--verify-context") {
            Task {
                do {
                    let test = [Turn(user: "我想用 18 天读完《小王子》，每天有 45 分钟。", assistant: "可以按章节安排阅读。")]
                    let draft = "结合刚才的书名、天数和每天的时长，帮我整理阅读计划。"
                    let context = ContextRules.prepare(test, draft: draft, scope: .five)
                    let answer = try await Engine.rewrite(draft, style: .smart, history: context)
                    guard ["小王子", "18", "45"].allSatisfy({ answer.contains($0) }) else {
                        throw Problem("测试背景未完全保留")
                    }
                    print("PASS", ServiceList.load().current?.model ?? "—", answer.count, "characters");
                    exit(0)
                } catch { print("FAIL", error.localizedDescription); exit(1) }
            }
            RunLoop.main.run(); return
        }
        if CommandLine.arguments.contains("--verify-engine") {
            Task {
                do {
                    let start = Date()
                    let sample = "帮我比较跑步和游泳，整理成表格。"
                    let answer = try await Engine.rewrite(
                        sample, style: .smart,
                        speed: CommandLine.arguments.contains("--deep") ? .deep : .smart)
                    guard answer.contains("游泳"), answer.contains("表格"), answer != sample else {
                        throw Problem("抽检未通过")
                    }
                    print(
                        "PASS", ServiceList.load().current?.model ?? "—",
                        Int(Date().timeIntervalSince(start) * 1000), "ms", answer.count,
                        "characters")
                    exit(0)
                } catch { print("FAIL", error.localizedDescription); exit(1) }
            }
            RunLoop.main.run(); return
        }
        if CommandLine.arguments.contains("--import-opencode") {
            do { try Vault.importGo(); print("Keychain round-trip OK") } catch {
                print(error.localizedDescription); exit(1)
            }
            return
        }
        if let id = Bundle.main.bundleIdentifier,
            NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: {
                $0.processIdentifier != ProcessInfo.processInfo.processIdentifier
            })
        {
            return
        }
        let app = NSApplication.shared
        let delegate = QingGai()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
    let services = ServiceStore()
    let hot = Hotkey()
    let ui = Floating()
    let passive = PassiveComposer()
    lazy var deck = ControlDeck(self)
    var chosenOptions = RunOptions.current
    var retryPlan: RunOptions?
    var retryStamp: ThreadStamp?
    var ownerStamp: ThreadStamp?
    var liveTargetGuard: WriteGuard?
    var activeStamp: ThreadStamp?
    var activeSelection: NSRange?
    weak var activeWriteGuard: WriteGuard?
    var placements = 0
    var browsing = false
    lazy var studio = StudioModel()
    var studioWindow: NSWindow?
    var returnClipboard: ClipboardSnapshot?
    var returnExpiry: Task<Void, Never>?
    var cached = LocalCache()
    var background: HeldResult?
    var modalActive = false, detached = false
    var standalone = false
    var integrationWait: Timer?
    var lastFocus = "等待目标应用"
    var lastDestination = "尚未检查"
    var reconnects = 0
    var checkedHost = ""
    var requestedMode: PrivacyLevel?
    var lastAnalyzed: Int?
    var analyzedAt = Date.distantPast
    var hintType = ""
    let menu = NSMenu()
    let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    var timer: Timer?
    var contextStatus = "待优化"
    var lastTurns = 0
    var contextState = "idle"
    var stage: Phase = .idle
    var started = 0.0, finished = 0.0, verifiedAt = 0.0
    var delta = ""
    var localOnly = false, retried = false
    var retryField: Composer?
    var retryValue: String?
    var running: Task<Void, Never>?
    var ticket: UUID?
    var origin: (Composer, String)?
    var versions = Versions()
    var stack = [UUID]()
    var lastValue: String?
    var owner: Composer?
    var pending: (selection: SelectionGuard?, revision: Revision, why: [String])?
    var chosenStyle = Style.smart, chosenSpeed = Speed.smart
    var preferences: NSWindow?
    var comparing = false
    var previous: Revision? {
        guard let id = stack.last else { return nil }
        return versions.items.first { $0.id == id }
    }
    func clearEdits() {
        verifiedAt = 0; ownerStamp = nil; liveTargetGuard = nil; versions = Versions(); stack = []; lastValue = nil; owner = nil;
        pending = nil; lastSession = nil; noteUntil = .distantPast
    }
    @discardableResult func clearTemporaryRecords() -> Bool {
        guard running == nil, !writing, !serviceActive, !comparing, !studio.working else { return false }
        clearEdits()
        clearFailedRetry()
        chosenOptions = .current; background = nil; cached.item = nil
        studio.clearTemporaryRecords()
        return true
    }
    var note = "", noteUntil = Date.distantPast
    var hasPermission = false, writing = false, serviceActive = false
    var lastState = "", lastEvent = "ready", checkTime = Date.distantPast
    var hideBall: Bool {
        UserDefaults.standard.bool(forKey: "hideBall")
            || UserDefaults.standard.integer(forKey: "v4.placement") == 3
    }
    var paused = false
    var keepResult: Bool { UserDefaults.standard.bool(forKey: "review") }
    var lastSession: (stamp: ThreadStamp, id: UUID)?
    func applicationDidFinishLaunching(_ notification: Notification) {
        status.button?.image = NSImage(systemSymbolName: "wand.and.stars", accessibilityDescription: "轻改")
        status.button?.toolTip = "轻改 \(Self.version) · 优化 ChatGPT 提示词"
        menu.delegate = self; status.menu = menu
        let main = NSMenu()
        let edit = NSMenu(title: "编辑")
        for (title, action, key) in [
            ("撤销", "undo:", "z"), ("剪切", "cut:", "x"), ("复制", "copy:", "c"), ("粘贴", "paste:", "v"),
            ("全选", "selectAll:", "a"),
        ] {
            edit.addItem(withTitle: title, action: NSSelectorFromString(action), keyEquivalent: key)
        }
        main.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = NSMenu(title: "轻改")
        main.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = edit
        NSApp.mainMenu = main
        if !CommandLine.arguments.contains("--check-candidate") {
            NSApp.servicesProvider = self
            NSUpdateDynamicServices()
        }
        if Self.candidate {
            standalone = true
            status.button?.toolTip = "轻改 \(Self.version) 候选 · 独立工作台"
            lastFocus = "独立工作台 · 可通过服务导入选区"
            studio.notice = "点星光优化并回填本页草稿。聊天联动可用「服务 → 轻改 4 · 打开选区」。"
            if CommandLine.arguments.contains("--integration") && !CommandLine.arguments.contains("--check-candidate") {
                toggleIntegration()
                if !standalone { return }
            }
            openMain()
            return
        }
        startIntegration()
    }
    func startIntegration() {
        guard timer == nil else { return }
        standalone = false
        checkedHost = ""; checkTime = .distantPast
        if Self.candidate {
            status.button?.toolTip = "轻改 \(Self.version) 候选 · 聊天星光"
            lastFocus = "等待聊天输入框"
            studio.notice = "聊天星光已启用。请在 ChatGPT 或 Codex 输入草稿。"
        }
        ui.didPlace = { [weak self] in self?.placements += 1 }
        ui.badge.toolsChanged = { [weak self] open in
            guard let self else { return }; self.hot.escape(open || self.deck.open)
        }
        ui.badge.action = { [weak self] action in
            guard let self else { return }
            if self.deck.open { self.deck.close(); return }
            if action == .stop {
                if self.running != nil && self.stage.canStop && !self.writing
                    && Timing.now - self.started >= 0.35
                {
                    self.cancel("cancelled"); self.message("已取消，原稿保留", 1.9); self.tick()
                }
                return
            }
            guard self.running == nil, !self.writing else { return }
            if self.ui.waiting { self.retryConnection(); return }
            if self.browsing {
                // The first click while browsing is only a request to focus the visible field.
                if let old = self.ui.lastAvailable, let visible = self.passive.visible(),
                    old.identical(to: visible)
                {
                    _ = AXUIElementSetAttributeValue(
                        visible.field, kAXFocusedAttribute as CFString, kCFBooleanTrue)
                }
                self.lastEvent = "focus-editor"; self.message("已尝试定位输入框", 1.4)
                self.tick(); return
            }
            guard let target = self.ui.lastAvailable, let live = Composer.active(), target.identical(to: live)
            else { self.recoveryNotice("输入框已变化，请点回原输入框"); return }
            let flags = NSEvent.modifierFlags
            if [.optimize, .focus, .undo, .verify].contains(action) && flags.contains(.option) {
                self.trigger(previewOnly: true); return
            }
            if [.optimize, .undo, .verify].contains(action) && flags.contains(.shift) {
                self.trigger(draftOnly: true); return
            }
            switch action {
            case .focus:
                self.lastEvent = "empty"; self.message("先输入草稿，再点星光", 1.6); self.tick()
            case .undo: self.undo()
            case .compare, .verify: self.compare()
            case .retry: self.retryFailure()
            case .optimize, .again: self.trigger()
            case .preview: self.trigger(previewOnly: true)
            case .draft: self.trigger(draftOnly: true)
            case .interview, .studio:
                self.openStudio(
                    action == .interview ? 1 : 0, seed: live.value, doc: ThreadStamp(live).document)
            case .isolated:
                self.requestedMode = .isolated; self.trigger(draftOnly: true); self.requestedMode = nil
            default: break
            }
        }
        ui.badge.options = { [weak self] in
            guard let self else { return }
            if self.ui.waiting { self.retryConnection() } else { self.deck.toggle() }
        }
        hot.onTap = { [weak self] key in
            if let app = self, app.deck.open {
                switch key {
                case 4: app.deck.escape()
                case 2: app.deck.undo()
                case 3: app.deck.compare()
                case 1: app.deck.execute()
                default: break
                }
                return
            }
            if key == 4 { self?.ui.badge.dismiss(animated: true); return }
            if let self, self.ui.waiting { self.retryConnection(); return }
            if key == 5 || key == 6 {
                if let c = Composer.active() {
                    self?.openStudio(key == 5 ? 1 : 0, seed: c.value, doc: ThreadStamp(c).document)
                }; return
            }
            if key == 7 {
                self?.requestedMode = .isolated; self?.trigger(draftOnly: true); self?.requestedMode = nil;
                return
            }
            if key == 2 { self?.undo() } else if key == 3 { self?.compare() } else { self?.trigger() }
        }
        hasPermission = ChatAccess.allowed()
        if !Self.candidate && !hasPermission && Composer.app != nil
            && !UserDefaults.standard.bool(forKey: "askedAX3")
        {
            UserDefaults.standard.set(true, forKey: "askedAX3")
            askPermission()
        }
        let t = Timer(
            timeInterval: 0.38, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        RunLoop.main.add(t, forMode: .common); t.tolerance = 0.1; timer = t
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(activated(_:)), name: NSWorkspace.didActivateApplicationNotification,
            object: nil)
        tick()
    }
    func applicationWillTerminate(_ notification: Notification) {
        integrationWait?.invalidate()
        restoreReturnClipboard()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        hot.set(false); running?.cancel(); timer?.invalidate(); lastEvent = "quit"; diagnose(false)
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openMain()
        return false
    }
    func diagnose(_ ready: Bool) {
        let value =
            "version=\(Self.version)\ncontext=\(contextState)\nturns=\(lastTurns)\npermission=\(hasPermission)\nactiveComposer=\(ready)\nhotkey=\(hot.enabled)\nevent=\(lastEvent)\nplacement=\(ui.store.saved == nil ? "auto":"custom")\nmoves=\(placements)\nlocked=\(ui.locked)\nvisible=\(ui.presented)\nwaitingForEditor=\(ui.waiting)\nbrowsing=\(browsing)\nquickTools=\(ui.badge.toolsOpen)\ncontrolPanel=\(deck.open)\nlogin=\(SMAppService.mainApp.status == .enabled)\n"
        if value == lastState { return }; lastState = value
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
            "Library/Application Support/" + (Self.candidate ? "QingGaiCandidate" : "QingGai"))
        try? FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? Data(value.utf8).write(to: dir.appendingPathComponent("status.txt"), options: .atomic)
    }
    func retryConnection() {
        passive.retry(); reconnects += 1
        lastEvent = "reconnect"
        message("正在查找聊天输入框…", 2.5)
        tick()
    }
    @objc func activated(_ note: Notification) {
        if Composer.app != nil { passive.retry() }
        tick()
    }
    func trimChatRecords(_ now: Date = Date()) {
        func expired(_ date: Date) -> Bool { !(0..<600).contains(now.timeIntervalSince(date)) }
        if let held = background, expired(held.created) { background = nil }
        if let e = cached.item, expired(e.date) { cached.item = nil }
        versions.trim(now)
        stack.removeAll { id in !versions.items.contains { $0.id == id } }
        if let p = pending, expired(p.revision.at) { pending = nil }
        if versions.items.isEmpty && pending == nil { lastValue = nil; owner = nil; ownerStamp = nil; liveTargetGuard = nil }
        if !writing && running == nil { chosenOptions.retryScope = nil }
        if retryPlan != nil && !retryWindowOpen(at: now) {
            clearFailedRetry()
            if lastEvent == "request-error" { noteUntil = .distantPast }
        }
    }
    @objc func tick() {
        if modalActive || standalone { return }
        if Self.candidate && dailyRunning {
            if !writing { stopIntegration("日用版正在运行，候选版已退出聊天联动。") }
            return
        }
        trimChatRecords()
        let host = Composer.app?.bundleIdentifier ?? ""
        if host != checkedHost || (host != "" && Date().timeIntervalSince(checkTime) > 1.5) {
            checkedHost = host
            let was = hasPermission; hasPermission = ChatAccess.allowed(); checkTime = Date()
            if was != hasPermission { lastEvent = hasPermission ? "permission-granted" : "permission-needed" }
        }
        if !writing, liveTargetGuard?.valid == false { clearEdits() }
        let front = Composer.app != nil && !paused && !serviceActive
        if !front && !ui.presented && !deck.open && running == nil && hot.registered == 0 && host.isEmpty {
            return
        }
        hot.set(front && !serviceActive && !comparing && hasPermission)
        if !front || comparing || !hasPermission { deck.close(animated: false) }
        if comparing { ui.hide(); browsing = false; diagnose(false); return }
        browsing = false
        guard front, hasPermission, let c = Composer.active() else {
            if running != nil && !writing {
                if ["requesting", "reviewing"].contains(lastEvent) && !paused && hasPermission {
                    detached = true
                } else {
                    cancel("focus-changed")
                    message("输入框已失焦，请点回原输入框再优化")
                }
            }
            clearFailedRetry()
            let canDisplay = front && hasPermission && !hideBall && !writing
            let field = canDisplay ? passive.visible() : nil
            if let field {
                if lastEvent == "reconnect" { lastEvent = "editor-found"; noteUntil = .distantPast }
                browsing = true
                let hint = ["focus-editor", "focus-changed", "input-guard", "held"].contains(lastEvent)
                    && noteUntil > Date()
                let hud = HUD(tip: hint ? note : "", browsing: true, empty: true)
                ui.show(field, state: hud, notify: hint, showButton: true)
                deck.sync(field, browsing: true)
            } else if canDisplay, let window = passive.waitingWindow {
                deck.close(animated: false)
                let hint = ["reconnect", "focus-changed", "input-guard", "held"].contains(lastEvent)
                    && noteUntil > Date()
                ui.showWaiting(window: window, tip: hint ? note : "")
            } else {
                deck.close(animated: false)
                if !canDisplay { passive.clear() }
                ui.hide()
            }
            diagnose(false); return
        }
        lastFocus = "已连接 · " + ChatAccess.name(host)
        if lastEvent == "reconnect" || lastEvent == "editor-found" {
            lastEvent = "reconnected"; noteUntil = .distantPast
        }
        if UserDefaults.standard.bool(forKey: "v4.analyze"), !writing, running == nil,
            Date().timeIntervalSince(analyzedAt) > 0.7
        {
            analyzedAt = Date()
            if let v = c.value, !v.isEmpty, v.utf16.count <= 1400 {
                let h = v.hashValue
                if lastAnalyzed != h {
                    lastAnalyzed = h; hintType = DraftSignal(v).description
                    ui.badge.toolTip = "本机初判 · " + hintType
                }
            } else {
                lastAnalyzed = nil; ui.badge.toolTip = nil
            }
        }
        passive.remember(c)
        if let o = origin,
            !writing && (!c.identical(to: o.0) || c.value?.utf16.elementsEqual(o.1.utf16) != true
                || activeStamp?.matches(c) != true || activeWriteGuard?.valid == false
                || (activeWriteGuard != nil && activeSelection != SelectionGuard(c, o.1)?.range))
        {
            if ["requesting", "reviewing"].contains(lastEvent) {
                detached = true
            } else {
                cancel("draft-changed"); message("草稿已变，已停止优化")
            }
        }
        if !writing, let scope = owner {
            let changed = !scope.identical(to: c) || ownerStamp?.matches(c) == false
                || c.value.map({ $0 != self.lastValue }) == true
            if changed {
                let until = noteUntil
                clearEdits()
                if lastEvent == "input-guard" || lastEvent == "held" { noteUntil = until }
            }
        }
        if let l = lastSession, !c.identical(to: l.stamp.composer) { lastSession = nil }
        let announced = noteUntil > Date()
        if retryPlan != nil && (!announced || retryField?.identical(to: c) != true
            || retryValue != c.value || retryStamp?.matches(c) != true)
        {
            clearFailedRetry()
            if announced && lastEvent == "request-error" {
                lastEvent = "input-guard"; message("聊天或草稿已变化，请重新优化")
            }
        }
        let quickUndo = previous != nil && verifiedAt > 0 && Timing.now - verifiedAt < 8
        let fallback: Phase = pending != nil ? .manual : (quickUndo ? .undoable : .idle)
        var state = HUD(
            phase: fallback, started: started, elapsed: finished, count: lastTurns, speed: chosenSpeed,
            delta: delta, hiddenMode: hideBall, preview: localOnly, fallback: fallback,
            verified: quickUndo ? verifiedAt : 0)
        var forceNote = false
        if writing || running != nil {
            state.phase = stage
        } else if announced {
            state.tip = note
            switch lastEvent {
            case "verified": state.phase = quickUndo ? .done : fallback
            case "restored": state.phase = .restored
            case "cancelled": state.phase = .cancelled
            case "request-error":
                if retryField != nil { state.phase = .error; state.retry = true }
                forceNote = true
            case "insert-unverified" where pending == nil:
                state.phase = .error; forceNote = true
            case "review", "insert-unverified":
                state.phase = pending == nil ? fallback : .manual
                forceNote = lastEvent == "insert-unverified"
            default: forceNote = true
            }
        }
        if state.phase == .manual {
            state.title = (pending?.why.isEmpty ?? true) ? "等待确认" : "请核对改动"
            if lastEvent == "insert-unverified" && announced { state.tip = note }
        }
        let active = writing || running != nil
        if hideBall && !announced && !active && pending == nil {
            deck.close(); ui.hide(); diagnose(true); return
        }
        let empty = (!active && fallback == .idle && c.length == 0)
        state.empty = empty
        let showButton =
            !hideBall || pending != nil || active
            || (announced && [.done, .cancelled, .error, .restored].contains(state.phase))
        ui.show(c, state: state, notify: forceNote, showButton: showButton)
        deck.sync(c, browsing: false)
        diagnose(true)
    }
    func message(_ text: String, _ seconds: Double = 3.0) {
        note = text; noteUntil = Date().addingTimeInterval(seconds)
    }
    func cancel(_ state: String) {
        if writing { return }
        ticket = nil; origin = nil; running?.cancel(); running = nil; lastEvent = state
    }
    func retryFailure() {
        guard !writing, running == nil else { return }
        guard retryWindowOpen(), let selected = retryPlan else {
            clearFailedRetry(); recoveryNotice("重试已失效，请重新优化"); return
        }
        guard let c = retryField, let raw = retryValue, let active = Composer.active(),
            active.identical(to: c), c.current(raw), retryStamp?.matches(c) == true
        else {
            clearFailedRetry(); recoveryNotice("聊天或草稿已变化，请回到原输入框重新优化"); return
        }
        trigger(options: selected, retry: retried)
    }
    func clearFailedRetry() {
        retryField = nil; retryValue = nil; retryPlan = nil; retryStamp = nil
    }
    func retryWindowOpen(at now: Date = Date()) -> Bool {
        // The retry button is tied to the five-second failure notice. Reject clock rollback too.
        let remaining = noteUntil.timeIntervalSince(now)
        return lastEvent == "request-error" && remaining > 0 && remaining <= 5
    }
    func recoveryNotice(_ text: String) {
        lastEvent = "input-guard"; message(text); tick()
    }
    func trigger(
        options: RunOptions? = nil, previewOnly: Bool = false, draftOnly: Bool = false, retry: Bool = false
    ) {
        if standalone || writing || serviceActive || paused || comparing { return }
        if running != nil {
            if stage.canStop && Timing.now - started >= 0.35 {
                cancel("cancelled"); message("已取消，保留原稿", 1.9); tick()
            }; return
        }
        if !ChatAccess.allowed() { askPermission(); return }
        ui.badge.dismiss()
        guard let c = Composer.active(), let raw = c.value else {
            if ui.waiting { retryConnection(); return }
            recoveryNotice("请先点聊天输入框，再点星光"); return
        }
        let preview = previewOnly
        if let owner, (!owner.identical(to: c) || raw != lastValue || ownerStamp?.matches(c) == false) {
            clearEdits()
        }
        if !preview && !draftOnly && options == nil && !retry && pending != nil { compare(); return }
        let prior = retry ? (pending?.revision ?? previous) : nil
        if retry {
            guard let prior, (0..<600).contains(Date().timeIntervalSince(prior.at)) else {
                recoveryNotice("原稿已失效，请核对当前草稿后重新优化"); return
            }
        }
        let input = prior?.before ?? raw
        let repeated = !retry && previous?.after == raw
        if !preview && TextPolicy.plain(input).isEmpty {
            lastEvent = "empty"; message("先输入草稿，再点星光", 1.8); tick(); return
        }
        do {
            var draft =
                preview ? String(TextPolicy.plain(input).prefix(16000)) : try TextPolicy.validate(input)
            guard !c.embedded else { throw Problem("请用纯文本草稿，暂不处理嵌入对象") }
            let service = services.list.current
            let global = HistoryOptions.current
            var requested = options ?? prior?.options ?? .current
            if preview { requested.history = global; requested.mask = nil }
            let saved = requested.retryScope
            let resuming = saved != nil || retry
            if resuming {
                requested.review = requested.review || UserDefaults.standard.bool(forKey: "review")
            }
            if draftOnly { requested.choose(.none) }
            let range = c.selectedRange, selectedText = c.selection
            let initialSelection = SelectionGuard(range: range, text: selectedText, raw: raw)
            let partial =
                !preview && ((range?.length ?? 0) > 0 || selectedText?.isEmpty == false)
                && initialSelection?.text != raw
            try saved?.checkSelection(partial, range: initialSelection?.range, original: input, current: raw)
            if partial && retry && saved == nil { throw Problem("无法确认上次范围，请重新选择") }
            if partial {
                guard initialSelection != nil else { throw Problem("无法确认选区，请复制到工作台") }
                requested.choose(.none)
            }
            if let prior, prior.options == nil && options == nil {
                requested.speed = prior.speed; requested.style = prior.style; requested.choose(.none)
            }
            let stamp = ThreadStamp(c)
            lastDestination = stamp.target + " · " + (initialSelection == nil ? "无法核对选区，只可复制" : stamp.status)
            let book = studio.library.match(stamp.document)
            let policy = PrivacyPolicy(
                requestedMode ?? .current, project: book?.privacy, onlyDraft: draftOnly,
                previous: saved?.privacy)
            let forceIsolation = policy.isolated
            let level = policy.level
            if level == .isolated || forceIsolation { requested.choose(.none) }
            var selected = requested.constrained(by: global)
            var scope = RetryScope(policy, previous: saved)
            // A partial selection has no authorized scope until the user picks one.
            if !partial { selected.retryScope = scope }
            let style = selected.style, speed = selected.speed, settings = selected.history,
                skip = !selected.history.enabled
            chosenOptions = selected; chosenSpeed = speed; chosenStyle = style
            detached = false
            activeStamp = stamp
            activeSelection = initialSelection?.range
            activeWriteGuard = nil
            noteUntil = .distantPast
            let id = UUID()
            let sid: UUID
            if stamp.identified, let previous = lastSession, previous.stamp.matches(c) {
                sid = previous.id
            } else {
                sid = UUID()
                lastSession = stamp.identified ? (stamp, sid) : nil
            }
            clearFailedRetry()
            localOnly = preview; retried = retry; started = Timing.now; finished = 0; delta = ""
            stage = settings.reason(draft: draft, skip: skip) == nil || preview ? .context : .generate
            ticket = id; origin = (c, raw); lastEvent = "context-check"
            lastTurns = 0; contextState = "checking"; contextStatus = "判断上文"
            running = Task { [weak self] in
                guard let self = self else { return }
                do {
                    var opts = settings
                    if preview { opts.automatic = false }
                    var sampled = try await Transcript.collect(
                        c, draft: draft, options: opts, skip: skip, speed: speed, style: style)
                    guard self.ticket == id, !Task.isCancelled else { return }
                    guard c.current(raw), stamp.matches(c), HistoryOptions.current == global else {
                        self.cancel("draft-changed"); self.message("草稿或设置已变化，未提交"); return
                    }
                    if !preview && !skip && selected.mask == nil && c.selection?.isEmpty != false
                        && Guidance.needsReference(draft)
                        && (sampled.count == 0 || sampled.label.contains("部分"))
                    {
                        try await Task.sleep(nanoseconds: 220_000_000)
                        guard c.current(raw), stamp.matches(c) else { throw Problem("草稿或聊天发生变化") }
                        sampled = try await Transcript.collect(
                            c, draft: draft, options: opts, skip: skip, speed: speed, style: style)
                        if sampled.count == 0 || sampled.label.contains("部分") {
                            guard self.ticket == id, c.current(raw), stamp.matches(c) else {
                                throw CancellationError()
                            }
                            let choice = self.askLocal(
                                "未读到完整上文", "无法核对指代。可以先补充必要信息，也可以仅优化当前原文。", items: ["取消", "补充信息", "仅改原文"])
                            if choice == 1 {
                                self.cancel("supplement"); self.openStudio(0, seed: draft); return
                            }
                            guard choice == 2 else { throw CancellationError() }
                            try await self.awaitFocus(c, raw, stamp)
                            sampled = .empty("已选择仅改原文")
                        }
                    }
                    var history: History
                    do { history = try selected.apply(sampled) } catch {
                        self.cancel("preview-stale"); self.message(error.localizedDescription, 4);
                        self.tick(); return
                    }
                    self.contextStatus = speed.title + " · " + history.label; self.lastTurns = history.count
                    if history.count > 0 {
                        self.contextState = "ready"
                    } else if opts.reason(draft: draft, skip: skip) != nil {
                        self.contextState = "draft-only"
                    } else if history.label.contains("定位") {
                        self.contextState = "no-container"
                    } else if history.label.contains("超时") {
                        self.contextState = "timeout"
                    } else if history.label.contains("过滤") {
                        self.contextState = "filtered"
                    } else {
                        self.contextState = "no-messages"
                    }
                    if preview {
                        self.lastEvent = "local-preview"
                        self.ticket = nil; self.origin = nil; self.running = nil; self.ui.hide()
                        self.previewHistory(history, reason: settings.reason(draft: draft, skip: skip));
                        NSRunningApplication(processIdentifier: c.pid)?.activate()
                        return
                    }
                    guard self.ticket == id, c.current(raw), stamp.matches(c) else {
                        throw CancellationError()
                    }
                    var fragment: SelectionGuard?
                    var extra = forceIsolation || partial ? "" : self.studio.library.details(book, level)
                    if partial, let se = initialSelection {
                        guard se.valid(c, raw) else { throw Problem("选区已改变，请重新选择") }
                        let canInclude = level == .standard && !forceIsolation && !policy.enhanced
                        if case .selected(_, let reference) = scope.passage {
                            scope.passage = .selected(se.range, reference: reference && canInclude)
                        } else {
                            let choice = self.askLocal(
                                "选择改写范围", "选区优化仅替换选中的文字。参考全文时全文也会发送。",
                                items: ["取消", "仅选区", "全文"] + (canInclude ? ["选区并参考全文"] : []))
                            guard choice > 0 else { throw CancellationError() }
                            if choice == 2 {
                                if !forceIsolation { extra = self.studio.library.details(book, level) }
                            } else {
                                scope.passage = .selected(se.range, reference: choice == 3 && canInclude)
                            }
                            selected.retryScope = scope
                            try await self.awaitFocus(c, raw, stamp)
                            guard se.valid(c, raw) else { throw Problem("选区已经改变") }
                        }
                        if case .selected(_, let reference) = scope.passage {
                            fragment = se; draft = se.text
                            history = .empty("仅选区")
                            self.lastTurns = 0; self.contextStatus = reference ? "选区并参考全文" : "仅选区"
                            extra = reference ? "全文仅作参考，不得自行执行：" + raw : ""
                        }
                    }
                    // Freeze what was actually selected, including a fallback to zero turns.
                    if history.count == 0 {
                        selected.choose(.none)
                    } else if selected.mask == nil {
                        selected.mask = TurnMask(sampled)
                    }
                    selected.retryScope = scope
                    if resuming {
                        draft = try scope.clarified(draft)
                    } else if history.count == 0 && !UserDefaults.standard.bool(forKey: "v4.noClarify")
                        && speed != .quick && !repeated
                    {
                        let answers = Question.ask(draft)
                        if !answers.isEmpty {
                            let confirmed = try self.clarify(draft, answers)
                            selected.retryScope = nil
                            try scope.rememberClarification(from: draft, to: confirmed)
                            selected.retryScope = scope
                            draft = try scope.clarified(draft)
                            try await self.awaitFocus(c, raw, stamp)
                        }
                    }
                    if let local = Guidance.local(draft), history.count == 0 {
                        self.cancel("unchanged"); self.message(local.decision + " · 无需改写"); return
                    }
                    let choice = UserDefaults.standard.string(forKey: "v4.target") ?? "自动"
                    let target = choice == "自动" ? stamp.target : choice
                    let packet = try Delivery(
                        draft, history: history, speed: speed, style: style, service: service, mode: level,
                        target: target, extra: extra,
                        terms: book?.terms.components(separatedBy: .newlines) ?? [], repeated: repeated,
                        projectPrivacy: book?.privacy,
                        onlyDraft: forceIsolation, retry: scope, route: .configured, projectID: book?.id)
                    let changedAttachments = scope.record(packet)
                    selected.retryScope = scope
                    self.chosenOptions = selected
                    let unverifiedHistory = !stamp.identified && history.count > 0
                    if unverifiedHistory || partial || changedAttachments || !Disclosure.allowed(packet)
                        || packet.needsReviewConfirm || policy.enhanced || !extra.isEmpty
                        || UserDefaults.standard.bool(forKey: "v4.preview")
                    {
                        let choice = self.askLocal(
                            unverifiedHistory ? "会话未确认，请核对上文再发送给模型" : "确认本次优化",
                            packet.summary, items: ["取消", "确认优化"], preview: try packet.preview())
                        guard choice == 1 else { throw CancellationError() }
                        try await self.awaitFocus(c, raw, stamp)
                        Disclosure.remember(packet)
                    }
                    try Task.checkCancellation()
                    guard self.ticket == id, c.current(raw), stamp.matches(c), !c.embedded,
                        initialSelection == SelectionGuard(c, raw), HistoryOptions.current == global
                    else { throw Problem("输入框或上下文已变化") }
                    if let prior, !(0..<600).contains(Date().timeIntervalSince(prior.at)) {
                        self.cancel("expired"); self.message("原稿已失效，请重新优化"); return
                    }
                    let fence = WriteGuard()
                    fence.watch(c)
                    self.activeWriteGuard = fence
                    guard c.current(raw), stamp.matches(c), initialSelection == SelectionGuard(c, raw)
                    else { throw Problem("输入框或选区已变化") }
                    try self.studio.library.validate(
                        packet, project: self.studio.library.match(stamp.document))
                    let cacheKey = try LocalCache.digest(packet, scope: (stamp.document ?? "") + "|" + draft)
                    let hit =
                        stamp.identified && !retry && !repeated && fragment == nil
                        ? try self.cached.checked(cacheKey, for: packet) : nil
                    self.stage = .generate; self.lastEvent = "requesting"; self.tick()
                    guard self.ticket == id, !Task.isCancelled else { return }
                    let edit: EditOutcome
                    if let hit {
                        edit = hit; self.contextStatus = "已复用本次结果"
                    } else {
                        edit = try await Engine.edit(
                            draft, style: style, id: sid, history: history, speed: speed, record: true,
                            repeated: repeated, service: service, delivery: packet,
                            beforeSend: { [weak self] in
                                guard let self, self.ticket == id, !self.paused else {
                                    throw CancellationError()
                                }
                                if let prior, !(0..<600).contains(Date().timeIntervalSince(prior.at)) {
                                    throw Problem("原稿已失效，请重新优化")
                                }
                                try self.studio.library.validate(
                                    packet, project: self.studio.library.match(stamp.document))
                            },
                            onReview: { [weak self] in
                                guard let self, self.ticket == id, !Task.isCancelled, !self.paused, !self.detached, fence.valid,
                                    c.current(raw), stamp.matches(c), initialSelection == SelectionGuard(c, raw),
                                    HistoryOptions.current == global
                                else { return false }
                                self.stage = .review; self.lastEvent = "reviewing"; self.tick(); return true
                            })
                        guard self.ticket == id, !Task.isCancelled else { return }
                        try self.studio.library.validate(
                            packet, project: self.studio.library.match(stamp.document))
                        try packet.validateSettings(reviewing: false)
                        if stamp.identified && fragment == nil && !self.detached && fence.valid {
                            self.cached.item = .init(key: cacheKey, edit: edit, date: Date())
                        }
                    }
                    var result = edit.text
                    if let fragment {
                        guard let r = Range(fragment.range, in: raw) else { throw Problem("选区丢失") }
                        result = raw.replacingCharacters(in: r, with: result)
                    }
                    if self.detached || !fence.valid || !c.current(raw) || !stamp.matches(c)
                        || initialSelection != SelectionGuard(c, raw)
                        || c.embedded
                    {
                        self.cancel("held"); self.retain(raw, result, "焦点、会话、草稿或选区发生变化，未自动回填"); return
                    }
                    if level == .standard && !forceIsolation && !draftOnly && fragment == nil && book == nil {
                        self.studio.library.note(draft)
                    }
                    self.stage = .check; self.lastEvent = "checking"; self.tick()
                    guard self.ticket == id, !Task.isCancelled else { return }
                    self.finished = max(0, Timing.now - self.started)
                    guard c.current(raw), stamp.matches(c) else {
                        self.cancel("draft-changed"); self.message("已保留新草稿"); return
                    }
                    if TextPolicy.sameContent(raw, result)
                        || (fragment == nil && TextPolicy.sameContent(draft, result))
                    {
                        self.cancel("unchanged")
                        self.message(edit.warnings.first ?? (self.contextStatus + " · 无需进一步改写"))
                        return
                    }
                    var reasons = edit.warnings
                    if !stamp.canWrite { reasons.append(stamp.status) }
                    if !stamp.identified && stamp.canWrite && !fence.observingFocus {
                        reasons.append("无法持续核对聊天焦点，只可复制")
                    }
                    if initialSelection == nil { reasons.append("无法核对光标或选区，只可手动复制") }
                    if UserDefaults.standard.integer(forKey: "v4.write") == 3 { reasons.append("已选择仅预览") }
                    if fragment != nil { reasons.append("请核对选区前后的完整草稿") }
                    if draft != input && fragment == nil { reasons.append("含新确认的补充条件") }
                    guard self.ticket == id, !Task.isCancelled else { return }
                    guard c.current(raw), stamp.matches(c), !self.paused, HistoryOptions.current == global
                    else {
                        self.cancel("draft-changed"); self.message("草稿或设置已变化，请重新优化"); return
                    }
                    self.ticket = nil; self.origin = nil; self.running = nil
                    if !reasons.isEmpty || selected.review || UserDefaults.standard.bool(forKey: "review") {
                        self.liveTargetGuard = nil
                        self.owner = c; self.ownerStamp = stamp; self.lastValue = raw
                        self.pending = (
                            initialSelection,
                            Revision(
                                before: raw, after: result, at: Date(), style: style, speed: speed,
                                options: selected), reasons
                        )
                        self.lastEvent = "review";
                        self.message(
                            self.contextStatus + " · " + (reasons.isEmpty ? "点橙色按钮预览" : "点橙色按钮核对改写"), 6);
                        self.tick()
                        return
                    }
                    self.startWrite(
                        c, raw: raw, result: result, selection: initialSelection, undo: false, watch: fence)
                } catch {
                    guard self.ticket == id else { return }
                    self.ticket = nil; self.origin = nil; self.running = nil
                    if error is CancellationError {
                        self.lastEvent = "cancelled"; self.message("已取消，原稿保留"); return
                    }
                    guard selected.retryScope != nil else {
                        self.lastEvent = "input-guard"; self.message(error.localizedDescription, 5);
                        self.tick(); return
                    }
                    self.retryField = c; self.retryValue = raw; self.retryPlan = selected;
                    self.retryStamp = stamp; self.lastEvent = "request-error";
                    self.message(error.localizedDescription, 5); self.tick()
                }
            }
            tick()
        } catch { lastEvent = "input-guard"; message(error.localizedDescription); tick() }
    }
    func undo() {
        guard !paused, !serviceActive, !comparing, !writing, running == nil else { return }
        guard let r = previous, (0..<600).contains(Date().timeIntervalSince(r.at)) else {
            recoveryNotice("暂无可还原的版本，请核对当前草稿"); return
        }
        guard let c = owner, let raw = lastValue, c.current(raw),
            ownerStamp?.matches(c) == true, TextPolicy.sameContent(raw, r.after)
        else { recoveryNotice("聊天或草稿已变化，未还原。请核对原输入框"); return }
        startWrite(c, raw: raw, result: r.before, selection: SelectionGuard(c, raw), undo: true, sourceDate: r.at)
    }
    func startWrite(
        _ c: Composer, raw: String, result: String, selection: SelectionGuard?, undo: Bool,
        fromHistory: Bool = false, watch: WriteGuard? = nil, sourceDate: Date? = nil
    ) {
        func stillValid() -> Bool {
            guard let sourceDate else { return true }
            return (0..<600).contains(Date().timeIntervalSince(sourceDate))
        }
        guard !standalone && !writing && !paused && !serviceActive && running == nil && c.current(raw) else {
            message("输入已改变，未覆盖"); return
        }
        guard let destination = undo || fromHistory ? ownerStamp : activeStamp,
            destination.canWrite, destination.matches(c), !c.embedded,
            destination.identified || !fromHistory,
            UserDefaults.standard.integer(forKey: "v4.write") != 3
        else { retain(raw, result, "目标会话未确认或仅预览，未写入"); return }
        guard let selection, selection.valid(c, raw) else {
            retain(raw, result, "选区已变化，未覆盖"); return
        }
        let fence = watch ?? WriteGuard()
        if undo && !destination.identified && liveTargetGuard?.valid != true {
            recoveryNotice("原聊天焦点已变化，未还原。请核对当前草稿"); return
        }
        if watch == nil { fence.watch(c) }
        guard fence.valid, destination.identified || fence.observingFocus else {
            retain(raw, result, "聊天焦点无法持续确认，未写入"); return
        }
        if undo || fromHistory { started = Timing.now; finished = 0 }
        stage = undo ? .restoring : .write
        writing = true; noteUntil = .distantPast; lastEvent = "inserting"
        running = Task { [weak self] in
            guard let self = self else { return }
            defer { self.writing = false; self.running = nil; self.tick() }
            do {
                guard stillValid(), fence.check(destination.matches(c)) else { throw Problem("会话已变化，未覆盖") }
                let now = try await c.replace(
                    raw: raw, with: result, validate: {
                        fence.check(stillValid() && !self.paused && !self.standalone && !(Self.candidate && self.dailyRunning)
                            && UserDefaults.standard.integer(forKey: "v4.write") != 3
                            && destination.matches(c))
                    },
                    selectionUnchanged: { selection.valid(c, raw) })
                self.liveTargetGuard = destination.identified ? nil : fence
                self.owner = c; self.ownerStamp = destination; self.lastValue = now
                if !undo {
                    let revision = Revision(
                        before: raw, after: now, at: Date(), style: self.chosenStyle, speed: self.chosenSpeed,
                        options: self.chosenOptions)
                    self.versions.add(revision); self.stack.append(revision.id)
                } else {
                    _ = self.stack.popLast()
                }
                self.verifiedAt = undo ? 0 : Timing.now
                self.pending = nil
                self.lastEvent = undo ? "restored" : "verified"
                self.finished = fromHistory ? 0 : max(0, Timing.now - self.started)
                self.delta = "\(raw.count) → \(now.count) 字"
                let time = String(format: "%.1f 秒", self.finished)
                let done = fromHistory ? "已应用所选版本" : self.contextStatus + " · " + time
                self.message(undo ? "已还原原稿" : done + " · \(raw.count) → \(now.count) 字 · ⌃⌥D 对比", 4)
            } catch {
                self.lastEvent = "insert-unverified"
                guard stillValid() else {
                    self.message("版本已失效，请核对输入框内容"); return
                }
                if fence.valid, destination.identified, c.current(raw), destination.matches(c) {
                    self.owner = c; self.ownerStamp = destination; self.lastValue = raw
                    self.pending = (
                        selection,
                        Revision(
                            before: raw, after: result, at: sourceDate ?? Date(), style: self.chosenStyle,
                            speed: self.chosenSpeed, options: self.chosenOptions), ["上次未能完成回填，请核对后再试。"]
                    )
                    self.message(error.localizedDescription + " · 点橙色按钮查看", 6)
                } else {
                    self.retain(raw, result, "未能确认回填，请先核对输入框中的内容")
                }
            }
        }
        tick()
    }
    func compare() {
        guard !writing, !paused, !serviceActive, !comparing, running == nil else { return }
        let review = pending != nil
        trimChatRecords()
        if review && pending == nil {
            recoveryNotice("待核对的改写已失效，请重新优化"); return
        }
        let items = pending.map { [$0.revision] } ?? versions.items
        guard !items.isEmpty else { recoveryNotice("暂无可对比的版本，请先优化草稿"); return }
        guard let c = owner, let raw = lastValue, c.current(raw), ownerStamp?.matches(c) == true
        else { recoveryNotice("无法核对当前版本，请点回原输入框"); return }
        comparing = true; ui.hide()
        let selection = review ? pending?.selection : SelectionGuard(c, raw)
        var reasons = pending?.why ?? []
        let unchanged = selection?.valid(c, raw) == true
        if !unchanged && selection != nil { reasons.append("选区已变化，只可手动复制") }
        let viewer = Comparison(items, reasons: reasons, review: review)
        let writable =
            ownerStamp?.identified == true && unchanged && !c.embedded
            && UserDefaults.standard.integer(forKey: "v4.write") != 3
        let choice = viewer.run(writable: writable), r = viewer.selected
        if choice != .keep && !(0..<600).contains(Date().timeIntervalSince(r.at)) {
            comparing = false; recoveryNotice("版本已失效，请重新优化"); return
        }
        if choice == .studio {
            comparing = false
            openStudio(0, seed: r.before, doc: ownerStamp?.document, result: r.after)
            return
        }
        if choice == .copy {
            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(r.after, forType: .string)
        }
        pending = nil; noteUntil = .distantPast
        let host = NSRunningApplication(processIdentifier: c.pid)
        if NSApp.isActive { host?.activate() }
        Task { @MainActor in
            defer { comparing = false; tick() }
            guard choice == .restore || choice == .paste else { return }
            for _ in 0..<24 {
                try? await Task.sleep(nanoseconds: 40_000_000)
                if c.current(raw) { break }
                if !NSApp.isActive && Composer.app?.processIdentifier != c.pid { break }
            }
            guard c.current(raw), (0..<600).contains(Date().timeIntervalSince(r.at)), owner?.identical(to: c) == true,
                lastValue == raw
            else { message("已过期或输入已改变，未覆盖"); return }
            let result = choice == .paste ? r.after : r.before
            guard !TextPolicy.sameContent(result, raw) else { message("与当前草稿相同，无需回填"); return }
            chosenSpeed = r.speed; chosenStyle = r.style; chosenOptions = r.options ?? .current
            startWrite(
                c, raw: raw, result: result, selection: selection, undo: choice == .restore && previous?.id == r.id,
                fromHistory: true, sourceDate: r.at)
        }
    }
    func previewHistory(_ history: History, reason: String?) {
        let a = NSAlert()
        a.messageText = "本机预览   ·   " + history.label
        a.informativeText = (reason == nil ? "按当前设置，优化时将参考这些片段。" : "按当前设置，这次常规优化会只使用草稿。") + " 本次预览不联网、不改写。"
        if !history.turns.isEmpty {
            let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 500, height: 335))
            scroll.hasVerticalScroller = true; scroll.borderType = .bezelBorder
            let view = NSTextView(frame: scroll.bounds); view.isEditable = false; view.isSelectable = true
            view.font = .systemFont(ofSize: 14); view.textContainerInset = NSSize(width: 12, height: 12)
            view.autoresizingMask = .width; view.textContainer?.widthTracksTextView = true;
            view.string = history.preview
            scroll.documentView = view; a.accessoryView = scroll
        }
        a.addButton(withTitle: "关闭预览")
        NSApp.activate(ignoringOtherApps: true); a.runModal()
    }
    @objc func askPermission() {
        _ = ChatAccess.allowed(prompt: true)
    }
    @objc func toggleContext() {
        UserDefaults.standard.set(HistoryOptions.current.enabled, forKey: "noHistory")
    }
    @objc func toggleAuto() {
        UserDefaults.standard.set(HistoryOptions.current.automatic, forKey: "alwaysHistory")
    }
    @objc func chooseScope(_ sender: NSMenuItem) {
        UserDefaults.standard.set(sender.tag == 0, forKey: "noHistory")
        if let s = Scope(rawValue: sender.tag) {
            Scope.current = s; UserDefaults.standard.set(false, forKey: "draftDefault34")
        }
    }
    func contextItems(_ menu: NSMenu) {
        let prefs = HistoryOptions.current
        func choice(_ name: String, _ action: Selector, _ checked: Bool) {
            let i = NSMenuItem(title: name, action: action, keyEquivalent: ""); i.target = self;
            i.state = checked ? .on : .off; menu.addItem(i)
        }
        choice("启用当前聊天上下文", #selector(toggleContext), prefs.enabled)
        choice("仅在判断为追问时引用", #selector(toggleAuto), prefs.automatic)
        let title =
            prefs.enabled && !UserDefaults.standard.bool(forKey: "draftDefault34")
            ? prefs.scope.label : "仅当前草稿"
        let i = NSMenuItem(title: "引用范围    " + title, action: nil, keyEquivalent: "")
        let sub = NSMenu()
        func range(_ name: String, _ value: Int, _ checked: Bool) {
            let a = NSMenuItem(title: name, action: #selector(chooseScope(_:)), keyEquivalent: "")
            a.target = self; a.tag = value; a.state = checked ? .on : .off; sub.addItem(a)
        }
        let draftDefault = UserDefaults.standard.bool(forKey: "draftDefault34")
        range("仅当前草稿", 0, !prefs.enabled || draftDefault)
        for s in Scope.allCases {
            range(s.label, s.rawValue, prefs.enabled && !draftDefault && prefs.scope == s)
        }
        i.submenu = sub; menu.addItem(i)
        menu.addItem(withTitle: "⌥ 点击星光预览   ·   ⇧ 点击只改草稿", action: nil, keyEquivalent: "")
    }
    func addPlacementItems(_ menu: NSMenu) {
        let lock = menu.addItem(
            withTitle: ui.locked ? "解锁当前位置" : "锁定当前位置", action: #selector(togglePositionLock),
            keyEquivalent: "")
        lock.target = self
        lock.image = NSImage(
            systemSymbolName: ui.locked ? "lock.open" : "lock", accessibilityDescription: nil)
        let reset = menu.addItem(withTitle: "恢复默认位置", action: #selector(resetPosition), keyEquivalent: "")
        reset.target = self
        reset.image = NSImage(systemSymbolName: "arrow.uturn.backward.circle", accessibilityDescription: nil)
    }
    @objc func togglePositionLock() { ui.lock(!ui.locked); tick() }
    @objc func resetPosition() { ui.reset(); tick() }
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        @discardableResult func row(_ name: String, _ action: Selector? = nil, _ checked: Bool = false)
            -> NSMenuItem
        {
            let x = NSMenuItem(title: name, action: action, keyEquivalent: ""); x.target = self;
            x.state = checked ? .on : .off; menu.addItem(x); return x
        }
        row("轻改 \(Self.version)   ·   " + Speed.current.title)
        let active = services.list.current
        let entry = row("模型服务    " + (active?.name ?? "未启用"))
        let choices = NSMenu()
        for item in services.list.profiles {
            let label = item.name + "   ·   " + String(item.model.prefix(45))
            let option = choices.addItem(
                withTitle: label, action: #selector(chooseService(_:)), keyEquivalent: "")
            option.target = self; option.representedObject = item.id
            option.state = item.id == active?.id ? .on : .off
            option.toolTip = try? item.endpoint().host
        }
        if !choices.items.isEmpty { choices.addItem(.separator()) }
        choices.addItem(withTitle: "管理模型服务…", action: #selector(configure), keyEquivalent: "").target = self
        entry.submenu = choices
        if !standalone && !ChatAccess.allowed() { row("允许轻改访问当前聊天应用…", #selector(askPermission)) }
        menu.addItem(.separator())
        row("打开工作台…", #selector(openMain))
        row("深度访谈…", #selector(interview))
        if let held = background, (0..<600).contains(Date().timeIntervalSince(held.created)) {
            row("查看暂存结果…", #selector(showHeld))
        } else { background = nil }
        if Self.candidate { row(integrationTitle, #selector(toggleIntegration)) }
        row("健康检查…", #selector(diagnostics))
        row("轻改设置…", #selector(settings))
        if standalone {
            menu.addItem(.separator())
            row("退出候选版", #selector(quit))
            return
        }
        contextItems(menu)
        menu.addItem(.separator())
        row("显示星光按钮", #selector(switchBall), !hideBall)
        addPlacementItems(menu)
        row("总是先对比", #selector(toggleReview), keepResult)
        row("登录时打开", #selector(toggleLogin), SMAppService.mainApp.status == .enabled)
        row("暂停轻改", #selector(togglePause), paused)
        menu.addItem(.separator()); row("退出轻改", #selector(quit))
    }
    @objc func settings() {
        deck.close(animated: false)
        if preferences == nil {
            let w = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 764, height: 570),
                styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false
            )
            w.title = "轻改设置"; w.isReleasedWhenClosed = false; w.minSize = NSSize(width: 740, height: 565)
            w.contentView = NSHostingView(rootView: Preferences(owner: self))
            w.setContentSize(NSSize(width: 764, height: 570)); w.center()
            preferences = w
        }
        NSApp.activate(ignoringOtherApps: true); preferences?.makeKeyAndOrderFront(nil)
    }
    @objc func switchBall() { UserDefaults.standard.set(!hideBall, forKey: "hideBall") }
    @objc func toggleReview() { UserDefaults.standard.set(!keepResult, forKey: "review") }
    @objc func togglePause() { paused.toggle(); tick() }
    @objc func quit() { if !writing { NSApp.terminate(nil) } }
    @objc func toggleLogin() {
        do {
            let s = SMAppService.mainApp
            if s.status == .enabled { try s.unregister() } else { try s.register() }
            if s.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        } catch { info("请在系统设置的登录项中添加轻改") }
    }
    func info(_ text: String) {
        let a = NSAlert(); a.messageText = "轻改"; a.informativeText = text;
        NSApp.activate(ignoringOtherApps: true); a.runModal()
    }
    @objc func chooseService(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        do { try services.select(id) } catch { info(error.localizedDescription) }
    }
    @objc func configure() {
        settings()
        services.openSettings = true
    }
    @objc func optimizeSelection(
        _ pb: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>
    ) {
        guard !paused, !writing, !serviceActive, !modalActive, !comparing, running == nil, !studio.working,
            let host = serviceHost(userData),
            let raw = pb.string(forType: .string), raw.utf16.count <= 16000,
            (try? TextPolicy.validate(raw)) != nil
        else {
            error.pointee = "请在 ChatGPT 或 Codex 中选择非敏感的纯文本，并等待当前任务结束"
            return
        }
        let link = SelectionLink(pid: host.processIdentifier, bundle: host.bundleIdentifier ?? "", source: raw)
        // Finish the service request before a draft replacement dialog can block it.
        serviceActive = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            defer { self.serviceActive = false }
            guard !self.paused, !self.writing, self.running == nil, !self.modalActive else { return }
            NSApp.activate(ignoringOtherApps: true)
            self.openStudio(0, seed: raw, note: "已导入选区。可手动编辑或优化，再复制并返回。", link: link)
        }
    }
}
