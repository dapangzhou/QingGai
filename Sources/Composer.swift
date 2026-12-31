import AppKit
import ApplicationServices

enum AX {
    static func attr(_ e: AXUIElement, _ key: String) -> CFTypeRef? {
        var result: CFTypeRef?
        AXUIElementCopyAttributeValue(e, key as CFString, &result)
        return result
    }
    static func element(_ e: AXUIElement, _ key: String) -> AXUIElement? {
        guard let t = attr(e, key), CFGetTypeID(t) == AXUIElementGetTypeID() else { return nil }
        return (t as! AXUIElement)
    }
    static func frame(_ e: AXUIElement) -> CGRect? {
        var p = CGPoint.zero; var s = CGSize.zero
        guard let pos = attr(e, "AXPosition"), let size = attr(e, "AXSize"),
            CFGetTypeID(pos) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID(),
            AXValueGetValue(pos as! AXValue, .cgPoint, &p), AXValueGetValue(size as! AXValue, .cgSize, &s)
        else { return nil }
        return CGRect(origin: p, size: s)
    }
    static func classes(_ e: AXUIElement) -> [String] { attr(e, "AXDOMClassList") as? [String] ?? [] }
}

// A renderer can be recreated while the host PID and macOS window stay the same.
struct RendererRecovery {
    private var next = 0.0
    private var delay = 1.0
    private(set) var waiting = false
    mutating func check(now: Double, shell: Bool) -> Bool {
        guard shell else { self = Self(); return false }
        waiting = true
        guard now >= next else { return false }
        next = now + delay
        delay = min(16, delay * 2)
        return true
    }
}

// Only the plain, empty native wrapper qualifies. Never turn a window into an editor.
struct CodexShell {
    private var groups = 0
    private var plain = true
    mutating func visit(_ role: String) {
        switch role {
        case "AXGroup": groups += 1
        case "AXWindow", "AXButton": break
        default: plain = false
        }
    }
    func matches(complete: Bool, bounds: CGRect) -> Bool {
        complete && plain && (1...12).contains(groups) && bounds.width >= 420 && bounds.height >= 300
    }
}

struct Composer {
    let pid: pid_t
    let window: AXUIElement
    let field: AXUIElement
    let frame: CGRect
    let winFrame: CGRect
    static let hosts: Set<String> = ["com.openai.codex", "com.openai.chat"]
    static var app: NSRunningApplication? {
        guard let a = NSWorkspace.shared.frontmostApplication, hosts.contains(a.bundleIdentifier ?? "") else {
            return nil
        }
        return a
    }
    @MainActor static var preparedPID: pid_t = -1
    static func prepare(_ root: AXUIElement, recoveringShell: Bool = false) {
        let manual = AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        // After login the unified client may expose only its native window. Request
        // the web tree from this process only, and never toggle an existing AX session.
        guard recoveringShell, manual == .attributeUnsupported || manual == .notImplemented else { return }
        let key = "AXEnhancedUserInterface"
        var writable = DarwinBoolean(false)
        guard AXUIElementIsAttributeSettable(root, key as CFString, &writable) == .success,
            writable.boolValue, AX.attr(root, key) as? Bool == false
        else { return }
        // The setter can report failure even when applied. Normal editor detection
        // on a later tick is the only signal that the connection actually succeeded.
        AXUIElementSetAttributeValue(root, key as CFString, kCFBooleanTrue)
    }
    @MainActor static func active() -> Composer? {
        guard let host = app, ChatAccess.allowed() else { return nil }
        let pid = host.processIdentifier, root = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(root, 0.22)
        if preparedPID != pid {
            preparedPID = pid
            if host.bundleIdentifier == "com.openai.codex" {
                prepare(root)
            }
        }
        guard let w = AX.element(root, "AXFocusedWindow"), let f = AX.element(root, "AXFocusedUIElement"),
            let role = AX.attr(f, "AXRole") as? String, ["AXTextArea", "AXTextField"].contains(role),
            (AX.attr(f, "AXSubrole") as? String) != "AXSecureTextField",
            let rect = AX.frame(f), rect.width > 105, rect.height > 12, let win = AX.frame(w),
            win.intersects(rect)
        else { return nil }
        if let fw = AX.element(f, "AXWindow"), !CFEqual(w, fw) { return nil }
        let classes = AX.classes(f)
        let dom = AX.attr(f, "AXDOMIdentifier") as? String ?? ""
        let label =
            ((AX.attr(f, "AXPlaceholderValue") as? String ?? "") + " "
            + (AX.attr(f, "AXDescription") as? String ?? "")).lowercased()
        let textHint = [
            "随心输入", "询问任何问题", "询问 chatgpt", "ask chatgpt", "给 chatgpt", "问问 chatgpt", "ask anything", "message chatgpt", "输入消息", "发送消息",
            "和 codex 一起工作",
        ].contains(where: label.contains)
        var inside = false
        var parent = AX.element(f, "AXParent")
        for _ in 0..<5 {
            guard let p = parent else { break }
            if AX.classes(p).contains(where: { $0.lowercased().contains("composer") }) {
                inside = true; break
            }
            parent = AX.element(p, "AXParent")
        }
        guard
            dom == "prompt-textarea"
                || (classes.contains("ProseMirror") && (inside || textHint || rect.width > 240))
                || (role == "AXTextArea" && (textHint || inside))
        else { return nil }
        return Composer(pid: pid, window: w, field: f, frame: rect, winFrame: win)
    }
    var value: String? { AX.attr(field, "AXValue") as? String }
    var selectedRange: NSRange? {
        guard let v = AX.attr(field, "AXSelectedTextRange"), CFGetTypeID(v) == AXValueGetTypeID() else {
            return nil
        }
        var r = CFRange()
        guard AXValueGetValue(v as! AXValue, .cfRange, &r), r.location >= 0, r.length >= 0 else { return nil }
        return NSRange(location: r.location, length: r.length)
    }
    var selection: String? { AX.attr(field, "AXSelectedText") as? String }
    var length: Int? { (AX.attr(field, "AXNumberOfCharacters") as? NSNumber)?.intValue }
    var embedded: Bool {
        var remaining = 150
        func scan(_ e: AXUIElement, depth: Int) -> Bool {
            guard remaining > 0, depth < 6 else { return false }
            let children = AX.attr(e, "AXChildren") as? [AXUIElement] ?? []
            for c in children {
                remaining -= 1
                if remaining < 0 { break }
                let role = AX.attr(c, "AXRole") as? String ?? ""
                if ["AXImage", "AXButton", "AXPopUpButton", "AXCheckBox", "AXToken"].contains(role) {
                    return true
                }
                if role == "AXGroup" {
                    if AX.classes(c).contains(where: {
                        $0.lowercased().contains("mention") || $0.lowercased().contains("chip")
                    }) || scan(c, depth: depth + 1) {
                        return true
                    }
                }
            }
            return false
        }
        return scan(field, depth: 0)
    }
    func identical(to other: Composer) -> Bool {
        pid == other.pid && CFEqual(window, other.window) && CFEqual(field, other.field)
    }
    @MainActor func current(_ raw: String) -> Bool {
        guard let t = Composer.active(), identical(to: t), let s = t.value else { return false }
        return s.utf16.elementsEqual(raw.utf16)
    }
    // Only Select All and Paste are emitted, to the originating ChatGPT process.
    private func command(_ code: CGKeyCode) throws {
        guard code == 0 || code == 9, Composer.app?.processIdentifier == pid, ChatAccess.allowed() else {
            throw Problem("焦点已变，原稿已保留")
        }
        let src = CGEventSource(stateID: .privateState)
        guard let down = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: true),
            let up = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: false)
        else { throw Problem("无法插入结果") }
        down.flags = [.maskCommand]; up.flags = [.maskCommand]
        down.postToPid(pid); up.postToPid(pid)
    }
    func writable(_ name: String) -> Bool {
        var flag = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(field, name as CFString, &flag) == .success && flag.boolValue
    }
    var supportsSelectionWrite: Bool {
        // Chromium advertises a writable AXSelectedText for ProseMirror, but
        // reports success without committing the edit. Decide before mutating it.
        AX.attr(field, "AXRole") as? String == "AXTextArea"
            && !AX.classes(field).contains("ProseMirror") && writable("AXSelectedText")
    }
    var supportsValueWrite: Bool {
        AX.attr(field, "AXRole") as? String == "AXTextArea" && AX.classes(field).isEmpty
            && AX.attr(field, "AXDOMIdentifier") as? String != "prompt-textarea" && writable("AXValue")
    }
    func selectForWrite(_ length: Int) -> AXError {
        var span = CFRange(location: 0, length: length)
        guard writable("AXSelectedTextRange"), let value = AXValueCreate(.cfRange, &span)
        else { return .attributeUnsupported }
        return AXUIElementSetAttributeValue(field, "AXSelectedTextRange" as CFString, value)
    }
    func setText(_ value: String, selected: Bool) -> AXError {
        AXUIElementSetAttributeValue(field, (selected ? "AXSelectedText" : "AXValue") as CFString, value as CFString)
    }
    @MainActor func replace(
        raw: String, with text: String, validate: () -> Bool, selectionUnchanged: () -> Bool
    ) async throws -> String {
        try Task.checkCancellation()
        guard current(raw), !embedded else { throw Problem("输入框或原稿已变化，未覆盖") }
        let mode = UserDefaults.standard.integer(forKey: "v4.write")
        guard mode != 3, validate() else { throw Problem("仅预览或目标未经验证") }
        if mode != 1, try await replaceDirect(
            raw: raw, with: text, validate: validate, selectionUnchanged: selectionUnchanged)
        { return text }
        guard mode != 2 else { throw Problem("隐私优先，未借用剪贴板，请手动复制") }
        let backup = try ClipboardSnapshot()
        guard validate(), current(raw), selectionUnchanged() else { throw Problem("回填目标已改变") }
        if !fullySelected(raw) { try command(0) }
        var selected = false
        for _ in 0..<12 {
            try await Task.sleep(nanoseconds: 25_000_000)
            guard current(raw), validate() else { throw Problem("草稿或会话已变，未覆盖") }
            if fullySelected(raw) {
                selected = true; break
            }
        }
        guard selected, current(raw), validate(), fullySelected(raw) else {
            throw Problem("无法核对选区，请手动粘贴")
        }
        try Task.checkCancellation()
        try backup.place(text)
        defer { backup.restore() }
        guard validate(), !embedded, current(raw), fullySelected(raw), backup.stillOurs else {
            throw Problem("编辑状态已变，已停止回填")
        }
        try command(9)
        var updated: String?
        for i in 0..<16 {
            try? await Task.sleep(nanoseconds: 55_000_000)
            guard validate(), let c = Composer.active(), identical(to: c) else { updated = nil; break }
            if let now = c.value, now.utf16.elementsEqual(text.utf16) {
                updated = now; if i >= 5 { break }
            } else {
                updated = nil
            }
        }
        guard let result = updated, validate() else { throw Problem("未确认回填，请检查输入框") }
        return result
    }
}

// The native implementation and in-process AppKit tests share every decision
// between the original selection check and the final readback.
@MainActor protocol DirectEditor {
    var supportsSelectionWrite: Bool { get }
    var supportsValueWrite: Bool { get }
    var selectedRange: NSRange? { get }
    var selection: String? { get }
    var embedded: Bool { get }
    func current(_ raw: String) -> Bool
    func selectForWrite(_ length: Int) -> AXError
    func setText(_ value: String, selected: Bool) -> AXError
}

extension Composer: DirectEditor {}

extension DirectEditor {
    func fullySelected(_ raw: String) -> Bool {
        selectedRange == NSRange(location: 0, length: raw.utf16.count)
            && selection?.utf16.elementsEqual(raw.utf16) == true
    }

    // False permits the compatibility path only when nothing has been changed.
    func replaceDirect(
        raw: String, with text: String, validate: () -> Bool, selectionUnchanged: () -> Bool
    ) async throws -> Bool {
        try Task.checkCancellation()
        guard validate(), current(raw), !embedded, selectionUnchanged() else { throw Problem("目标已变化") }
        let canSelect = supportsSelectionWrite
        var selected = canSelect && fullySelected(raw)
        var moved = false
        if !selected && !supportsValueWrite {
            guard canSelect, selectedRange?.length == 0, !raw.isEmpty else { return false }
            guard current(raw), selectionUnchanged(), validate() else { throw Problem("选区已变化") }
            let rc = selectForWrite(raw.utf16.count)
            if rc == .attributeUnsupported || rc == .notImplemented { return false }
            guard rc == .success else { throw Problem("未能确认选区，已停止") }
            moved = true
            for _ in 0..<12 {
                try await Task.sleep(nanoseconds: 25_000_000)
                guard validate(), current(raw), !embedded else { throw Problem("会话或草稿已变化") }
                if fullySelected(raw) { selected = true; break }
            }
            guard selected else { throw Problem("未能核对全文选区") }
        }
        try Task.checkCancellation()
        guard validate(), !embedded, current(raw), moved || selectionUnchanged(),
            !selected || fullySelected(raw)
        else { throw Problem("输入框或选区已变化，未回填") }
        let rc = setText(text, selected: selected)
        if !moved && (rc == .attributeUnsupported || rc == .notImplemented) { return false }
        guard rc == .success else { throw Problem("未确认直接写入，已停止，请检查输入框") }
        // A transient successful read must not hide a switch or renderer rollback.
        for _ in 0..<4 {
            try await Task.sleep(nanoseconds: 80_000_000)
            guard validate() else { throw Problem("写入期间会话变化，请检查原输入框") }
        }
        guard current(text), validate() else { throw Problem("无法核对直接写入，请检查输入框") }
        return true
    }
}

@MainActor final class ClipboardSnapshot {
    private let board: NSPasteboard
    private var before = 0, ownCount = -1
    private var saved: [[NSPasteboard.PasteboardType: Data]] = []
    init(board: NSPasteboard = .general) throws {
        self.board = board
        before = board.changeCount
        var size = 0
        for item in board.pasteboardItems ?? [] {
            var values: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if type.rawValue.lowercased().contains("concealed") { throw Problem("剪贴板中有隐私内容，未改动") }
                guard let d = item.data(forType: type) else { throw Problem("剪贴板无法备份，未改动") }
                size += d.count
                guard size <= 32 * 1024 * 1024 else { throw Problem("剪贴板内容过大，未改动") }
                values[type] = d
            }
            saved.append(values)
        }
    }
    var stillOurs: Bool { board.changeCount == ownCount }
    func place(_ s: String) throws {
        guard board.changeCount == before else { throw Problem("剪贴板刚刚变化，未改动") }
        let item = NSPasteboardItem()
        item.setString(s, forType: .string)
        item.setData(Data(), forType: .init("org.nspasteboard.TransientType"))
        board.clearContents()
        let ok = board.writeObjects([item]); ownCount = board.changeCount
        if !ok { restore(); throw Problem("未能写入剪贴板") }
    }
    func restore() {
        guard stillOurs else { return }
        board.clearContents()
        let objects = saved.map { dict -> NSPasteboardItem in
            let i = NSPasteboardItem(); for (t, d) in dict { i.setData(d, forType: t) }; return i
        }
        if !objects.isEmpty { board.writeObjects(objects) }
    }
}

enum ChatAccess {
    static var installed: [String] {
        Composer.hosts.sorted().filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }
    }
    // The current ChatGPT desktop app also hosts Codex under the same bundle ID.
    static func name(_ host: String) -> String {
        host == "com.openai.chat" ? "ChatGPT（经典版）" : "ChatGPT / Codex"
    }

    static func allowed(prompt: Bool = false, host: String? = nil) -> Bool {
        var options: [String: Any] = ["AXTrustedCheckOptionPrompt": prompt]
        if #available(macOS 27.3, *) {
            // The string matches the 27.3 SDK constant. Referencing the symbol directly
            // prevents compiling with older SDKs even inside this availability check.
            options["AXTrustedCheckOptionTargetBundleIdentifier"] =
                host ?? Composer.app?.bundleIdentifier ?? "com.openai.codex"
        }
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }
}

// For display only. Never use a passive target for reading drafts, model requests or paste.
// Inspect element roles and layout, excluding replies, sidebars, secondary editors and dialogs.
@MainActor final class PassiveComposer {
    private var cached: Composer?
    private var lastWindow: AXUIElement?
    private var nextScan = 0.0
    private var recovery = RendererRecovery()
    private(set) var waitingWindow: CGRect?
    private var observer: AXObserver?
    // Some Codex builds reject AXManualAccessibility. Subscribe to focus changes
    // while the native shell is empty so the host can resume its accessibility tree.
    private func watch(_ root: AXUIElement, pid: pid_t) {
        guard observer == nil else { return }
        var created: AXObserver?
        let callback: AXObserverCallback = { _, _, _, context in
            guard let context else { return }
            MainActor.assumeIsolated {
                let scanner = Unmanaged<PassiveComposer>.fromOpaque(context).takeUnretainedValue()
                scanner.nextScan = 0
            }
        }
        guard AXObserverCreate(pid, callback, &created) == .success, let created,
            AXObserverAddNotification(
                created, root, kAXFocusedUIElementChangedNotification as CFString,
                Unmanaged.passUnretained(self).toOpaque()) == .success
        else { return }
        observer = created
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
    }
    private func stopWatching() {
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
            self.observer = nil
        }
    }
    deinit {
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
    }
    func remember(_ c: Composer) {
        stopWatching(); cached = c; lastWindow = c.window; waitingWindow = nil
        recovery = RendererRecovery(); nextScan = 0
    }
    func clear() {
        stopWatching(); cached = nil; lastWindow = nil; nextScan = 0; waitingWindow = nil
        recovery = RendererRecovery()
    }
    func retry() { nextScan = 0; recovery = RendererRecovery(); Composer.preparedPID = -1 }

    // Read-only hit testing avoids walking an entire long thread. Only accept a real
    // composer in this window. No coordinate clicks, draft reads or focus changes.
    private func locate(
        _ root: AXUIElement, pid: pid_t, window: AXUIElement, bounds: CGRect,
        deadline: Double
    ) -> Composer? {
        for inset in [105.0, 145.0, 76.0] {
            guard ProcessInfo.processInfo.systemUptime < deadline else { break }
            var hit: AXUIElement?
            guard
                AXUIElementCopyElementAtPosition(
                    root, Float(bounds.midX + bounds.width * 0.1),
                    Float(bounds.maxY - inset), &hit) == .success, var node = hit
            else { continue }
            for _ in 0..<5 {
                guard ProcessInfo.processInfo.systemUptime < deadline,
                    let role = AX.attr(node, "AXRole") as? String
                else { break }
                if role == "AXTextArea" || role == "AXTextField" {
                    if let owner = AX.element(node, "AXWindow"), CFEqual(owner, window),
                        let c = layout(node, pid: pid, window: window, bounds: bounds, known: false)
                    {
                        return c
                    }
                    break
                }
                guard ["AXStaticText", "AXGroup", "AXParagraph"].contains(role),
                    let parent = AX.element(node, "AXParent")
                else { break }
                node = parent
            }
        }
        return nil
    }
    private func layout(_ field: AXUIElement, pid: pid_t, window: AXUIElement, bounds: CGRect, known: Bool)
        -> Composer?
    {
        guard let role = AX.attr(field, "AXRole") as? String, role == "AXTextArea" || role == "AXTextField",
            (AX.attr(field, "AXSubrole") as? String) != "AXSecureTextField",
            let rect = AX.frame(field), rect.width > 105, rect.height > 12, rect.intersects(bounds)
        else { return nil }
        if let fw = AX.element(field, "AXWindow"), !CFEqual(window, fw) { return nil }
        if !known {
            let id = AX.attr(field, "AXDOMIdentifier") as? String
            if id != "prompt-textarea" {
                var node = field, found = false
                for _ in 0..<7 {
                    guard let parent = AX.element(node, "AXParent") else { break }
                    if AX.classes(parent).contains(where: { $0.lowercased().contains("composer") }) {
                        found = true; break
                    }
                    node = parent
                }
                if !found { return nil }
            }
        }
        return Composer(pid: pid, window: window, field: field, frame: rect, winFrame: bounds)
    }
    func visible() -> Composer? {
        waitingWindow = nil
        guard let host = Composer.app, ChatAccess.allowed() else { clear(); return nil }
        let pid = host.processIdentifier, root = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(root, 0.10)
        guard let w = AX.element(root, "AXFocusedWindow"), let bounds = AX.frame(w),
            (AX.attr(w, "AXMinimized") as? Bool) != true,
            (AX.attr(w, "AXSheets") as? [AXUIElement] ?? []).isEmpty
        else { return nil }
        if let old = lastWindow, !CFEqual(old, w) { clear() }
        lastWindow = w
        let focused = AX.element(root, "AXFocusedUIElement")
        if let f = focused, (AX.attr(f, "AXSubrole") as? String) == "AXSecureTextField" {
            return nil
        }
        if let old = cached, pid == old.pid, CFEqual(w, old.window),
            let c = layout(old.field, pid: pid, window: w, bounds: bounds, known: true)
        {
            cached = c; return c
        }
        cached = nil
        let start = ProcessInfo.processInfo.systemUptime
        let codex = host.bundleIdentifier == "com.openai.codex"
        let focusRole = focused.flatMap { AX.attr($0, "AXRole") as? String }
        let neutral = focused == nil || focusRole == "AXWindow" || focusRole == "AXGroup"
        let eligible =
            codex && neutral && (AX.attr(w, "AXSubrole") as? String) == "AXStandardWindow"
            && (AX.attr(w, "AXModal") as? Bool) != true
        if start < nextScan {
            if eligible && recovery.waiting { waitingWindow = bounds }
            return nil
        }
        nextScan = start + 1.4
        if codex, let c = locate(root, pid: pid, window: w, bounds: bounds, deadline: start + 0.025) {
            remember(c); return c
        }
        var shell = CodexShell(), complete = true
        var queue: [AXUIElement] = [w]
        let skip: Set<String> = [
            "AXButton", "AXMenu", "AXMenuItem", "AXImage", "AXStaticText", "AXHeading", "AXToolbar",
            "AXDialog", "AXSheet", "AXLink", "AXSearchField", "AXScrollBar", "AXNavigationArea", "AXTabGroup",
        ]
        let keys = ["AXRole", "AXDOMClassList", "AXChildren"] as CFArray
        for _ in 0..<170 {
            guard ProcessInfo.processInfo.systemUptime - start < 0.095, let item = queue.popLast() else {
                break
            }
            var result: CFArray?
            guard
                AXUIElementCopyMultipleAttributeValues(
                    item, keys, AXCopyMultipleAttributeOptions(rawValue: 0), &result) == .success,
                let values = result as? [Any], values.count == 3, let role = values[0] as? String
            else { complete = false; continue }
            shell.visit(role)
            if skip.contains(role) { continue }
            if role == "AXTextArea" || role == "AXTextField" {
                if let c = layout(item, pid: pid, window: w, bounds: bounds, known: false) {
                    remember(c); return c
                }
                continue
            }
            let classes = values[1] as? [String] ?? []
            if classes.contains(where: {
                $0.contains("sidebar") || $0.contains("user-message") || $0.hasPrefix("MarkdownRoot")
                    || $0.contains("assistant-message") || $0.contains("popover") || $0 == "hidden"
                    || $0 == "invisible"
            }) {
                complete = false; continue
            }
            if let children = values[2] as? [AXUIElement] {
                if children.count > 30 { complete = false }
                queue.append(contentsOf: children.suffix(30))
            }
        }
        let empty = eligible && shell.matches(complete: complete && queue.isEmpty, bounds: bounds)
        if recovery.check(now: start, shell: empty) {
            watch(root, pid: pid)
            Composer.prepare(root, recoveringShell: true)
        }
        if !empty { stopWatching() }
        if empty { waitingWindow = bounds; nextScan = start + 0.65 }
        return nil
    }
}
