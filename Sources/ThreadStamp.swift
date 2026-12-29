import AppKit

// Only document attributes of the owning window and nearest web area qualify.
// Never infer an identity from titles, message contents, sidebars, or arbitrary links.
struct ConversationRoute: Equatable {
    private let sources: [String?]
    let key: String?

    init(host: String, window: String?, webURL: String?, webDocument: String?, mode: ChatMode? = nil) {
        sources = [window, webURL, webDocument]
        let present = sources.compactMap { $0 }
        // Accept a ChatGPT address in the unified host only with a positive mode match.
        // Keep distinct namespaces even for an identical UUID.
        let unifiedChat = host == "com.openai.codex" && mode == .chat
        let format = unifiedChat ? "com.openai.chat" : host
        let ids = present.compactMap { Self.parse($0, for: format) }
        // A stale window document and a web area in transition must not outvote each other.
        guard ids.count == present.count, Set(ids).count == 1, let id = ids.first,
            !(host == "com.openai.chat" && mode == .codex)
        else { key = nil; return }
        key = unifiedChat ? host + "/" + id : id
    }

    // If transcript classes change, only an explicit composer inside an identified
    // web document can substitute. A window title or window document alone cannot.
    func confirmed(transcript: Bool, webComposer: Bool) -> String? {
        guard transcript || (webComposer && sources.dropFirst().contains { $0 != nil }) else { return nil }
        return key
    }

    private static func parse(_ address: String, for host: String) -> String? {
        guard let parts = URLComponents(string: address, encodingInvalidCharacters: false),
            parts.user == nil, parts.password == nil, parts.port == nil, parts.fragment == nil,
            parts.query == nil, !address.contains("%"), !address.contains("\\")
        else { return nil }
        let path = parts.percentEncodedPath.split(separator: "/", omittingEmptySubsequences: false)
        guard path.first == "", let tail = path.last, let uuid = UUID(uuidString: String(tail)),
            uuid.uuidString.lowercased() == tail.lowercased(),
            uuid.uuidString != "00000000-0000-0000-0000-000000000000"
        else { return nil }
        switch (host, parts.scheme, parts.host) {
        case ("com.openai.chat", "https", "chatgpt.com"),
            ("com.openai.chat", "https", "chat.openai.com"):
            guard path.count == 3, path[1] == "c" else { return nil }
        case ("com.openai.chat", "chatgpt", "conversation"),
            ("com.openai.codex", "codex", "threads"):
            guard path.count == 2 else { return nil }
        default: return nil
        }
        return host + "/" + uuid.uuidString
    }
}

// Mode selects the address format and rewrite target. It never identifies a conversation by itself.
enum ChatMode: String {
    case chat = "ChatGPT", codex = "Codex"

    static func parse(_ label: String) -> ChatMode? {
        for prefix in ["切换模式，当前模式：", "Switch mode, current mode:", "Switch mode, current mode is "] {
            if label.hasPrefix(prefix) {
                return ChatMode(
                    rawValue: String(label.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces))
            }
        }
        return nil
    }

    static func detect(_ c: Composer) -> ChatMode? {
        guard let host = NSRunningApplication(processIdentifier: c.pid)?.bundleIdentifier else { return nil }
        if host == "com.openai.chat" { return .chat }
        guard host == "com.openai.codex" else { return nil }
        var node = AX.element(c.field, "AXParent")
        for _ in 0..<20 {
            guard let current = node, !CFEqual(current, c.window) else { break }
            if AX.attr(current, "AXRole") as? String == "AXWebArea" {
                return switchMode(in: current)
            }
            node = AX.element(current, "AXParent")
        }
        return nil
    }

    private static func switchMode(in web: AXUIElement) -> ChatMode? {
        // Only inspect the leading navigation controls. Never search message text.
        func leading(_ e: AXUIElement, _ limit: Int) -> [AXUIElement] {
            var values: CFArray?
            guard
                AXUIElementCopyAttributeValues(e, kAXChildrenAttribute as CFString, 0, limit, &values)
                    == .success
            else { return [] }
            return values as? [AXUIElement] ?? []
        }
        for group in leading(web, 6) where AX.attr(group, "AXRole") as? String == "AXGroup" {
            for button in leading(group, 6) where AX.attr(button, "AXRole") as? String == "AXPopUpButton" {
                for attr in ["AXDescription", "AXTitle", "AXHelp"] {
                    if let label = AX.attr(button, attr) as? String, let mode = parse(label) { return mode }
                }
            }
        }
        return nil
    }
}

struct ThreadStamp {
    let composer: Composer
    private let mode: ChatMode?
    var target: String { mode?.rawValue ?? "通用" }
    private let container: AXUIElement?
    private let route: ConversationRoute
    private let web: AXUIElement?
    let document: String?
    var identified: Bool { document != nil }
    var status: String {
        if identified && container == nil { return "输入框与网页会话地址已匹配" }
        if container == nil { return "未找到可核实的会话容器，只可复制" }
        return identified ? "会话标识已匹配" : "无法确认会话，只可复制"
    }
    init(_ c: Composer) {
        composer = c
        mode = ChatMode.detect(c)
        container = Transcript.container(c.field)
        web = Self.webArea(c)
        route = Self.route(c, web: web, mode: mode)
        document = route.confirmed(
            transcript: container != nil,
            webComposer: web != nil && mode != nil && Self.isPrompt(c))
    }

    private static func isPrompt(_ c: Composer) -> Bool {
        AX.attr(c.field, "AXRole") as? String == "AXTextArea"
            && AX.attr(c.field, "AXDOMIdentifier") as? String == "prompt-textarea"
    }

    private static func webArea(_ c: Composer) -> AXUIElement? {
        var node = AX.element(c.field, "AXParent")
        for _ in 0..<20 {
            guard let current = node, !CFEqual(current, c.window),
                let role = AX.attr(current, "AXRole") as? String,
                !["AXWindow", "AXSheet", "AXDialog"].contains(role)
            else { break }
            if role == "AXWebArea" { return current }
            node = AX.element(current, "AXParent")
        }
        return nil
    }

    private static func route(_ c: Composer, web: AXUIElement?, mode: ChatMode?) -> ConversationRoute {
        func address(_ element: AXUIElement, _ name: String) -> String? {
            guard let value = AX.attr(element, name) else { return nil }
            return (value as? URL)?.absoluteString ?? (value as? String) ?? ""
        }
        let webURL = web.flatMap { address($0, "AXURL") }
        let webDocument = web.flatMap { address($0, "AXDocument") }
        return ConversationRoute(
            host: NSRunningApplication(processIdentifier: c.pid)?.bundleIdentifier ?? "",
            window: address(c.window, "AXDocument"), webURL: webURL, webDocument: webDocument, mode: mode)
    }
    // Layout continuity allows local preview. It never grants write access on its own.
    func matches(_ c: Composer) -> Bool {
        guard c.identical(to: composer) else { return false }
        let current = Transcript.container(c.field)
        switch (container, current) {
        case (nil, nil): break
        case let (before?, after?) where CFEqual(before, after): break
        default: return false
        }
        let currentWeb = Self.webArea(c)
        switch (web, currentWeb) {
        case (nil, nil): break
        case let (before?, after?) where CFEqual(before, after): break
        default: return false
        }
        if container == nil && identified && !Self.isPrompt(c) { return false }
        return route == Self.route(c, web: currentWeb, mode: mode) && mode == ChatMode.detect(c)
    }
}
