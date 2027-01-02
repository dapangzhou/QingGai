import AppKit
import ApplicationServices

// AX ranges are UTF-16 offsets. A caret is a real snapshot, distinct from missing AX data.
struct SelectionGuard: Equatable {
    let range: NSRange
    let text: String
    // Swift String equality considers different Unicode encodings equivalent.
    // AX ranges, history and undo all belong to the exact UTF-16 snapshot.
    static func sameDraft(_ lhs: String?, _ rhs: String?) -> Bool {
        guard let lhs, let rhs else { return lhs == nil && rhs == nil }
        return lhs.utf16.elementsEqual(rhs.utf16)
    }
    // Range(_:in:) alone can split a combining sequence or a joined emoji.
    private static func characters(_ range: NSRange, in raw: String) -> Range<String.Index>? {
        guard range.location >= 0, range.length >= 0,
            range.location <= raw.utf16.count, range.length <= raw.utf16.count - range.location,
            let span = Range(range, in: raw),
            span.lowerBound.samePosition(in: raw) != nil, span.upperBound.samePosition(in: raw) != nil
        else { return nil }
        return span
    }
    init?(_ c: Composer, _ raw: String) {
        self.init(range: c.selectedRange, text: c.selection, raw: raw)
    }
    init?(range: NSRange?, text: String?, raw: String) {
        guard let range, let span = Self.characters(range, in: raw), raw[span].utf16.elementsEqual((text ?? "").utf16)
        else { return nil }
        self.range = range
        self.text = text ?? ""
    }
    // Delivery sees only the passage. Match both boundaries locally, using the
    // same spelling variants as Privacy.restricted, without attaching surrounding text.
    func validateSource(_ raw: String, terms: [String]) throws {
        _ = try TextPolicy.validate(raw)
        try Self.checkProject(terms, in: raw, selection: range)
    }
    static func checkProject(_ terms: [String], in raw: String, selection: NSRange) throws {
        guard !terms.isEmpty else { return }
        guard let span = characters(selection, in: raw) else { throw Problem("无法核对选区") }
        func matches(_ text: String, _ selected: NSRange) -> Bool {
            let source = text as NSString
            for term in terms where !term.isEmpty {
                var start = 0
                while start < NSMaxRange(selected) {
                    let hit = source.range(
                        of: term, options: [.caseInsensitive, .widthInsensitive],
                        range: NSRange(location: start, length: source.length - start))
                    if hit.location >= NSMaxRange(selected) { break }
                    if NSMaxRange(hit) > selected.location { return true }
                    // Overlapping occurrences can straddle the selection boundary.
                    start = hit.location + 1
                }
            }
            return false
        }
        func clean(_ value: Substring) -> String {
            value.replacingOccurrences(of: "\r\n", with: "").replacingOccurrences(of: "\r", with: "")
                .replacingOccurrences(of: "\u{200b}", with: "").replacingOccurrences(of: "\n", with: "")
        }
        let prefix = clean(raw[..<span.lowerBound]), part = clean(raw[span])
        let range = NSRange(location: prefix.utf16.count, length: part.utf16.count)
        if matches(raw, selection) || matches(prefix + part + clean(raw[span.upperBound...]), range) {
            throw Problem("选区涉及项目保护词，已保留原稿")
        }
    }
    // The model sees trimmed input. Keep its surrounding separators in the editor.
    func replacing(in raw: String, with replacement: String, terms: [String] = []) throws -> String {
        guard let span = Self.characters(range, in: raw), raw[span].utf16.elementsEqual(text.utf16),
            !TextPolicy.plain(text).isEmpty, !TextPolicy.plain(replacement).isEmpty
        else { throw Problem("无法核对选区或结果，未改动原稿") }
        if TextPolicy.sameContent(text, replacement) { return raw }
        let ws = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{200b}\u{feff}"))
        let gap: (Character) -> Bool = { $0.unicodeScalars.allSatisfy { ws.contains($0) } }
        let prefix = text.prefix(while: gap), suffix = text.reversed().prefix(while: gap).reversed()
        let result = raw.replacingCharacters(in: span, with: String(prefix) + TextPolicy.plain(replacement) + String(suffix))
        // Check the actual editor length before trimming or normalizing line endings.
        guard result.utf16.count <= 16000 else { throw Problem("合并后的草稿超出长度限制，已保留原稿") }
        _ = try TextPolicy.validate(result)
        let inserted = try inserted(in: raw, result: result)
        try Self.checkProject(terms, in: result, selection: inserted.range)
        return result
    }
    // Clipboard and AXSelectedText must receive the exact replacement, including
    // its separators, never the unchanged text on either side of the selection.
    func inserted(in raw: String, result: String) throws -> (range: NSRange, text: String) {
        let count = result.utf16.count - (raw.utf16.count - range.length)
        let inserted = NSRange(location: range.location, length: count)
        guard range.length > 0, count > 0, let old = Self.characters(range, in: raw),
            raw[old].utf16.elementsEqual(text.utf16), let new = Self.characters(inserted, in: result),
            raw[..<old.lowerBound].utf16.elementsEqual(result[..<new.lowerBound].utf16),
            raw[old.upperBound...].utf16.elementsEqual(result[new.upperBound...].utf16)
        else { throw Problem("无法核对选区或结果，未改动原稿") }
        return (inserted, String(result[new]))
    }
    @MainActor func valid(_ c: Composer, _ raw: String) -> Bool {
        c.current(raw) && SelectionGuard(c, raw) == self && !c.embedded
    }
}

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
        raw: String, with text: String, passage: SelectionGuard?, projectTerms: () -> [String],
        validate: () -> Bool, selectionUnchanged: () -> Bool
    ) async throws -> String {
        try Task.checkCancellation()
        guard current(raw), !embedded else { throw Problem("输入框或原稿已变化，未覆盖") }
        let mode = UserDefaults.standard.integer(forKey: "v4.write")
        guard mode != 3, validate() else { throw Problem("仅预览或目标未经验证") }
        if mode != 1, try await replaceDirect(
            raw: raw, with: text, passage: passage, validate: validate, selectionUnchanged: selectionUnchanged)
        { return text }
        guard mode != 2, ClipboardSnapshot.enabled else { throw ClipboardSnapshot.Restricted() }
        let backup = try ClipboardSnapshot()
        defer { backup.restore() }
        try await paste(
            raw: raw, with: text, passage: passage, backup: backup, projectTerms: projectTerms, command: command,
            validate: validate, selectionUnchanged: selectionUnchanged)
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

    // A changed or unreadable partial selection must never fall back to Select All.
    // The caller retains the clipboard snapshot until the full draft is read back.
    func paste(
        raw: String, with text: String, passage: SelectionGuard?, backup: ClipboardSnapshot,
        projectTerms: () -> [String], command: (CGKeyCode) throws -> Void,
        validate: () -> Bool, selectionUnchanged: () -> Bool
    ) async throws {
        try Task.checkCancellation()
        guard validate(), current(raw), !embedded, selectionUnchanged() else { throw Problem("回填目标已改变") }
        let payload = try passage?.inserted(in: raw, result: text).text ?? text
        // Undo can restore an entire draft, including project words that were
        // outside the original selection. Never put those on the clipboard.
        func requireAllowed() throws {
            guard ClipboardSnapshot.enabled, !Privacy.secret(payload),
                !Privacy.restricted(payload), !Privacy.restricted(payload, terms: projectTerms())
            else { throw ClipboardSnapshot.Restricted() }
        }
        try requireAllowed()
        if passage == nil && !fullySelected(raw) {
            try command(0)
            for _ in 0..<12 {
                try await Task.sleep(nanoseconds: 25_000_000)
                guard current(raw), validate() else { throw Problem("草稿或会话已变，未覆盖") }
                if fullySelected(raw) { break }
            }
        }
        func ready() -> Bool {
            guard validate(), !embedded, current(raw) else { return false }
            guard let passage else { return fullySelected(raw) }
            return selectionUnchanged() && selectedRange == passage.range
                && selection?.utf16.elementsEqual(passage.text.utf16) == true
        }
        guard ready() else { throw Problem("无法核对选区，请手动粘贴") }
        try Task.checkCancellation()
        try requireAllowed()
        try backup.place(payload)
        guard ready(), backup.stillOurs else { throw Problem("编辑状态已变，已停止回填") }
        try requireAllowed()
        guard backup.stillOurs else { throw Problem("剪贴板已变化，已停止回填") }
        try command(9)
    }

    // False permits the compatibility path only when nothing has been changed.
    func replaceDirect(
        raw: String, with text: String, passage: SelectionGuard? = nil,
        validate: () -> Bool, selectionUnchanged: () -> Bool
    ) async throws -> Bool {
        try Task.checkCancellation()
        guard validate(), current(raw), !embedded, selectionUnchanged() else { throw Problem("目标已变化") }
        let payload = try passage?.inserted(in: raw, result: text).text
        let canSelect = supportsSelectionWrite
        var selected = canSelect && (passage != nil || fullySelected(raw))
        var moved = false
        if !selected && !supportsValueWrite {
            guard passage == nil, canSelect, selectedRange?.length == 0, !raw.isEmpty else { return false }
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
        guard validate(), !embedded, current(raw), moved || selectionUnchanged()
        else { throw Problem("输入框或选区已变化，未回填") }
        if let passage {
            guard selectedRange == passage.range, selection?.utf16.elementsEqual(passage.text.utf16) == true
            else { throw Problem("选区已变化，未回填") }
        } else if selected && !fullySelected(raw) { throw Problem("全文选区已变化，未回填") }
        let rc = setText(selected ? (payload ?? text) : text, selected: selected)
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
    static var enabled: Bool { [0, 1].contains(UserDefaults.standard.integer(forKey: "v4.write")) }
    struct Restricted: Error {}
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
