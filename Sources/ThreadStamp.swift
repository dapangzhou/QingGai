import AppKit

// Only document attributes of the owning window and nearest web area qualify.
// Never infer an identity from titles, message contents, sidebars, or arbitrary links.
struct ConversationRoute: Equatable {
    private let sources: [String?]
    let key: String?
    static let desktopShell = "app://-/index.html"
    private let shell: Bool

    // An unreadable, conflicting or explicit address never falls back to a live target.
    func allowsLiveTarget(_ mode: ChatMode?) -> Bool {
        shell && mode != nil && (sources[0] == nil || sources[0] == "") && sources[2] == nil
    }

    // A new, unsent chat has no server ID. Only the lifetime of the dedicated
    // home composer can qualify, never a generic editor in an existing thread.
    func allowsNewDraft(mode: ChatMode?, home: Bool, transcript: Bool, editor: Bool) -> Bool {
        allowsLiveTarget(mode) && home && !transcript && editor
    }

    init(host: String, window: String?, webURL: String?, webDocument: String?, mode: ChatMode? = nil) {
        sources = [window, webURL, webDocument]
        shell = host == "com.openai.codex" && webURL == Self.desktopShell
        // The desktop web view reports its shell, even when AXDocument
        // independently identifies the conversation. Preserve raw sources for equality.
        let present =
            shell
            ? [window == "" ? nil : window, webDocument].compactMap { $0 }
            : sources.compactMap { $0 }
        // Accept a ChatGPT address in the unified host only with a positive mode match.
        // Keep distinct namespaces even for an identical UUID.
        let unifiedChat = host == "com.openai.codex" && (mode == .chat || mode == .work)
        let format = unifiedChat ? "com.openai.chat" : host
        let ids = present.compactMap { Self.parse($0, for: format) }
        // A stale window document and a web area in transition must not outvote each other.
        guard ids.count == present.count, Set(ids).count == 1, let id = ids.first,
            !(host == "com.openai.chat" && mode == .codex)
        else { key = nil; return }
        let prefix = mode == .work ? "/work/" : "/"
        key = unifiedChat ? host + prefix + id : id
    }

    // If transcript classes change, only an explicit composer inside an identified
    // web document can substitute. A window title or window document alone cannot.
    func confirmed(transcript: Bool, webComposer: Bool) -> String? {
        guard
            transcript
                || (webComposer && sources.dropFirst().contains { $0 != nil && $0 != Self.desktopShell })
        else { return nil }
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
    // Keep the exact observed workspace label distinct across focus and route checks.
    case chat = "ChatGPT", work = "ChatGPT 工作", codex = "Codex"
    var target: String { self == .work ? ChatMode.chat.rawValue : rawValue }

    static func parse(_ label: String) -> ChatMode? {
        for prefix in ["切换模式，当前模式：", "Switch mode, current mode:", "Switch mode, current mode is "] {
            if label.hasPrefix(prefix) {
                return ChatMode(
                    rawValue: String(label.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces))
            }
        }
        return nil
    }

    static func detect(_ c: Composer, web: AXUIElement?) -> ChatMode? {
        guard let host = NSRunningApplication(processIdentifier: c.pid)?.bundleIdentifier else { return nil }
        if host == "com.openai.chat" { return .chat }
        guard host == "com.openai.codex", let web else { return nil }
        return switchMode(in: web)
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
        func modeButton(_ group: AXUIElement) -> ChatMode? {
            for button in leading(group, 6) where AX.attr(button, "AXRole") as? String == "AXPopUpButton" {
                for attr in ["AXDescription", "AXTitle", "AXHelp"] {
                    if let label = AX.attr(button, attr) as? String, let mode = parse(label) { return mode }
                }
            }
            return nil
        }
        // Chromium exposes layout groups that flattened accessibility trees omit.
        // Follow the header only. Never walk history rows or the conversation body.
        var remaining = 24
        func navigation(_ node: AXUIElement, depth: Int) -> ChatMode? {
            guard depth <= 10, remaining > 0 else { return nil }
            remaining -= 1
            let classes = AX.classes(node)
            if classes.contains("sidebar-navigation") {
                guard let foreground = leading(node, 1).first,
                    AX.classes(foreground).contains("sidebar-foreground"),
                    let header = leading(foreground, 1).first,
                    AX.attr(header, "AXRole") as? String == "AXGroup"
                else { return nil }
                return modeButton(header)
            }
            guard !classes.contains("sidebar-item"), !classes.contains("thread-scroll-container"),
                !classes.contains("group/home-composer-layout") else { return nil }
            for child in leading(node, 3) where AX.attr(child, "AXRole") as? String == "AXGroup" {
                if let mode = navigation(child, depth: depth + 1) { return mode }
            }
            return nil
        }
        for group in leading(web, 6) where AX.attr(group, "AXRole") as? String == "AXGroup" {
            if let mode = modeButton(group) ?? navigation(group, depth: 1) { return mode }
        }
        return nil
    }
}

// The unified desktop shell remounts the transcript and its composer on navigation.
// This is a short-lived write target only. Never derive a document ID, project
// binding, cache key or permission to reuse a result from these UI objects.
struct LiveTranscript<Node: Equatable>: Equatable {
    let footer, content, list, turns, heading, bubble: Node
    let separator: Node?
    let thumbnails: [Node]

    static func capture(
        field: Node, container: Node, parent: (Node) -> Node?,
        classes: (Node) -> [String], role: (Node) -> String?,
        leading: (Node, Int) -> [Node]
    ) -> Self? {
        let names = classes(container)
        guard names.contains("thread-scroll-container"), names.contains("peer/transcript"),
            role(field) == "AXTextArea", classes(field).contains("ProseMirror"),
            let body = parent(field), classes(body).contains(where: { $0.hasPrefix("ComposerLayoutBody-") })
        else { return nil }
        // Exclude inline editors and detached footers. Bound every AX read,
        // including the turn list which may contain thousands of elements.
        let roots = leading(container, 4)
        guard roots.count == 3, let content = roots.first, let footer = roots.last,
            classes(content).contains(where: { $0.hasPrefix("transcriptContent-") }),
            classes(footer).contains(where: { $0.hasPrefix("footer-") }),
            let layout = parent(container), classes(layout).contains("group/thread-scroll-layout")
        else { return nil }
        var cursor = body
        for _ in 0..<10 {
            guard let next = parent(cursor), role(next) == "AXGroup", next != container else { return nil }
            cursor = next
            if cursor == footer { break }
        }
        guard cursor == footer else { return nil }
        let lists = leading(content, 2)
        guard lists.count == 1, let list = lists.first, role(list) == "AXGroup" else { return nil }
        let groups = leading(list, 2)
        guard groups.count == 1, let turns = groups.first, role(turns) == "AXGroup" else { return nil }
        // Some older threads start with an accessibility separator. Pin it too.
        // A first message with screenshots has thumbnail buttons between the
        // heading and the text. Pin each one, without opening or reading it.
        let first = leading(turns, 7)
        let separator = first.first.flatMap { role($0) == "AXSplitter" ? $0 : nil }
        var nodes = first.dropFirst(separator == nil ? 0 : 1)
        guard let heading = nodes.popFirst(), role(heading) == "AXHeading",
            classes(heading).contains("sr-only") else { return nil }
        var thumbnails = [Node]()
        while let item = nodes.first, role(item) == "AXPopUpButton" {
            let css = classes(item)
            guard thumbnails.count < 4, css.contains("size-20"), css.contains("cursor-interaction"),
                css.contains("rounded-lg"), css.contains("border-strong") else { return nil }
            thumbnails.append(item)
            nodes = nodes.dropFirst()
        }
        guard let bubble = nodes.first, role(bubble) == "AXGroup", classes(bubble).contains("bg-user-message")
        else { return nil }
        return Self(
            footer: footer, content: content, list: list, turns: turns, heading: heading, bubble: bubble,
            separator: separator, thumbnails: thumbnails)
    }
}

struct ThreadStamp {
    let composer: Composer
    private let mode: ChatMode?
    var target: String { mode?.target ?? "通用" }
    private let container: AXUIElement?
    private let route: ConversationRoute
    private let web: AXUIElement?
    private let home: AXUIElement?
    private let live: LiveTranscript<AXUIElement>?
    let document: String?
    var canWrite: Bool { identified || home != nil || live != nil }
    var identified: Bool { document != nil }
    var status: String {
        if live != nil { return "已锁定本次历史聊天输入框" }
        if home != nil { return "已锁定当前新聊天输入框" }
        if identified && container == nil { return "输入框与网页会话地址已匹配" }
        if container == nil { return "未找到可核实的会话容器，只可复制" }
        return identified ? "会话标识已匹配" : "无法确认会话，只可复制"
    }
    init(_ c: Composer) {
        composer = c
        web = Self.webArea(c)
        mode = ChatMode.detect(c, web: web)
        container = Transcript.container(c.field)
        route = Self.route(c, web: web, mode: mode)
        let layout = Self.homeLayout(c)
        home =
            route.allowsNewDraft(
                mode: mode, home: layout != nil, transcript: container != nil, editor: Self.isEditor(c))
            ? layout : nil
        live = layout == nil && route.allowsLiveTarget(mode) ? Self.liveTarget(c, container) : nil
        document =
            layout == nil
            ? route.confirmed(
                transcript: container != nil,
                webComposer: web != nil && mode != nil && Self.isPrompt(c)) : nil
    }

    private static func liveTarget(_ c: Composer, _ container: AXUIElement?) -> LiveTranscript<AXUIElement>? {
        guard let container else { return nil }
        return LiveTranscript.capture(
            field: c.field, container: container, parent: { AX.element($0, "AXParent") },
            classes: AX.classes, role: { AX.attr($0, "AXRole") as? String },
            leading: { node, limit in
                var values: CFArray?
                guard AXUIElementCopyAttributeValues(node, kAXChildrenAttribute as CFString, 0, limit, &values)
                    == .success else { return [] }
                return values as? [AXUIElement] ?? []
            })
    }

    private static func isEditor(_ c: Composer) -> Bool {
        AX.attr(c.field, "AXRole") as? String == "AXTextArea"
            && (isPrompt(c) || AX.classes(c.field).contains("ProseMirror"))
    }

    private static func homeLayout(_ c: Composer) -> AXUIElement? {
        var cursor = c.field
        for _ in 0..<36 {
            guard let parent = AX.element(cursor, "AXParent"),
                let role = AX.attr(parent, "AXRole") as? String,
                !["AXWebArea", "AXWindow", "AXSheet", "AXDialog"].contains(role)
            else { return nil }
            let classes = AX.classes(parent)
            if classes.contains("group/home-composer-layout") { return parent }
            if classes.contains("sidebar-navigation") || classes.contains("group/sidebar") { return nil }
            cursor = parent
        }
        return nil
    }

    private static func isPrompt(_ c: Composer) -> Bool {
        AX.attr(c.field, "AXRole") as? String == "AXTextArea"
            && AX.attr(c.field, "AXDOMIdentifier") as? String == "prompt-textarea"
    }

    private static func webArea(_ c: Composer) -> AXUIElement? {
        var node = AX.element(c.field, "AXParent")
        for _ in 0..<36 {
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
            return (value as? URL)?.absoluteString ?? (value as? String) ?? "unknown"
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
        if let home {
            guard let fresh = Self.homeLayout(c), CFEqual(home, fresh), Self.isEditor(c) else { return false }
        }
        if (identified || live != nil) && Self.homeLayout(c) != nil { return false }
        if let live, Self.liveTarget(c, current) != live { return false }
        if container == nil && identified && !Self.isPrompt(c) { return false }
        return route == Self.route(c, web: currentWeb, mode: mode)
            && mode == ChatMode.detect(c, web: currentWeb)
    }
}
