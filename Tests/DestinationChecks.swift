import AppKit

// Synthetic AX metadata and a private pasteboard. No general clipboard or network.
@main enum DestinationChecks {
    @MainActor static func main() throws {
        var count = 0
        func check(_ condition: Bool, _ label: String) {
            precondition(condition, label)
            count += 1
        }
        let chat = "com.openai.chat", codex = "com.openai.codex"
        let a = UUID().uuidString, b = UUID().uuidString
        let web = "https://chatgpt.com/c/" + a
        let native = "chatgpt://conversation/" + a.lowercased()
        let thread = "codex://threads/" + a
        // Reusing a field, shell and the exact same draft does not permit a
        // remounted historical conversation to inherit an in-flight result.
        let shell = ConversationRoute.desktopShell
        func liveRoute(_ window: String?, _ document: String? = nil, _ url: String? = shell,
            _ mode: ChatMode? = .chat, _ host: String = codex) -> Bool {
            ConversationRoute(host: host, window: window, webURL: url, webDocument: document, mode: mode)
                .allowsLiveTarget(mode)
        }
        check(liveRoute("") && liveRoute(nil, nil, shell, .codex), "unified shell")
        check(!liveRoute(nil, nil, nil) && !liveRoute(nil, nil, shell, nil), "unknown address or mode")
        check(!liveRoute(nil, nil, shell, .chat, chat), "different app")
        check(!liveRoute(web) && !liveRoute(thread) && !liveRoute(nil, web), "never replace explicit route")
        check(!liveRoute("unknown") && !liveRoute(nil, "") && !liveRoute(web, thread), "conflict or unreadable")
        func history(_ change: String = "", _ replacement: String? = nil, images: Int = 0) -> LiveTranscript<String>? {
            let css = [
                "field": "ProseMirror", "body": "ComposerLayoutBody-1", "footer": "footer-1",
                "scroll": "thread-scroll-container peer/transcript", "layout": "group/thread-scroll-layout",
                "content": "transcriptContent-1", "heading": "sr-only", "bubble": "bg-user-message",
                "thumb": "size-20 cursor-interaction rounded-lg border-strong"
            ]
            let parents = ["field": "body", "body": "footer", "scroll": "layout"]
            let children = ["scroll": ["content", "gap", "footer"], "content": ["list"],
                "list": ["turns"], "turns": ["heading"] + Array(repeating: "thumb", count: images) + ["bubble", "rest"]]
            func name(_ node: String) -> String { node == change ? (replacement ?? node) : node }
            func base(_ node: String) -> String { node == replacement ? change : node }
            return LiveTranscript.capture(
                field: "field", container: "scroll",
                parent: { change == "inline" && $0 == "body" ? "scroll" : parents[base($0)].map(name) },
                classes: { node in
                    if replacement == nil && change == node { return [] }
                    return (css[base(node)] ?? "").components(separatedBy: " ")
                },
                role: { ["field": "AXTextArea", "heading": "AXHeading", "divider": "AXSplitter",
                    "thumb": "AXPopUpButton"][base($0)] ?? "AXGroup" },
                leading: { node, limit in
                    var items = children[base(node)] ?? []
                    if change == "extra" && node == "scroll" { items.append("other") }
                    if node == "turns" && ["divider", "unknown", "double"].contains(change) {
                        items.insert(change == "unknown" ? "other" : "divider", at: 0)
                        if change == "double" { items.insert("divider", at: 0) }
                    }
                    if change == "loading" && node == "turns" { items = [] }
                    return items.prefix(limit).map(name)
                })
        }
        let anchor = history()
        check(anchor != nil && anchor == history(), "stable original transcript")
        for node in ["content", "list", "turns", "heading", "bubble", "footer"] {
            let changed = history(node, "replacement")
            check(changed != nil && changed != anchor, "reject remounted " + node)
        }
        for node in ["field", "body", "footer", "scroll", "layout", "content", "heading", "bubble",
            "inline", "extra", "loading"] {
            check(history(node) == nil, "reject unknown structure " + node)
        }
        check(history("divider") != nil && history("divider") != anchor, "pin separator")
        let pictured = history(images: 1)
        check(pictured?.thumbnails == ["thumb"] && pictured != anchor, "pin first screenshot")
        check(history("divider", images: 4)?.thumbnails.count == 4, "screenshots after separator")
        check(history("thumb", "newButton", images: 1) != pictured, "remounted screenshot invalidates target")
        check(history("thumb", images: 1) == nil, "reject unrelated popup")
        check(history("bubble", images: 1) == nil, "screenshot alone cannot identify message")
        check(history(images: 5) == nil, "bound thumbnail scan")
        check(history("unknown") == nil && history("double") == nil, "unexpected prefixes")
        let liveGuard = WriteGuard()
        check(!liveGuard.check(anchor == history("bubble", "second")), "same window, changed message node")
        check(!liveGuard.check(anchor == history()), "switch back stays invalid")
        func route(_ window: String?, _ url: String? = nil, _ doc: String? = nil, host: String? = nil)
            -> ConversationRoute
        {
            ConversationRoute(host: host ?? chat, window: window, webURL: url, webDocument: doc)
        }
        check(route(nil).key == nil, "missing")
        check(route(web).key != nil, "window")
        check(route(nil, web).key == route(web).key, "web area")
        check(route(nil, nil, native).key == route(web).key, "web document")
        check(route(native, web).key == route(web).key, "agreement")
        check(route(native, web) != route(native), "lost source")
        check(route(native, web.replacingOccurrences(of: a, with: b)).key == nil, "conflict")
        check(route(native, web, "").key == nil, "unreadable")
        check(route(nil, thread, host: codex).key != nil, "Codex")
        check(route(thread, host: codex).key != route(web).key, "host scope")
        check(route(web, host: codex).key == nil && route(thread).key == nil, "wrong host")
        check(route(web, host: "other").key == nil, "unsupported")
        for raw in [
            "https://chatgpt.com/?next=/c/" + a, web + "?next=/c/" + b, web + "#fragment",
            "https://chatgpt.com.evil.invalid/c/" + a, "https://user@chatgpt.com/c/" + a,
            "https://chatgpt.com:555/c/" + a, "https://chatgpt.com/c/abcdef",
            "https://chatgpt.com/c/00000000-0000-0000-0000-000000000000",
            "http://chatgpt.com/c/" + a, "https://chatgpt.com/%63/" + a, "file:///tmp/c/" + a,
            "https://chatgpt.com/share/" + a, web + "/edit", web + "/../c/" + b, a, "about:blank",
        ] {
            check(route(raw).key == nil && route(web, raw).key == nil, "unsupported document")
        }
        func unified(_ value: String?, _ mode: ChatMode?, _ url: String? = nil) -> String? {
            ConversationRoute(host: codex, window: value, webURL: url, webDocument: nil, mode: mode).key
        }
        check(unified(web, .chat) != nil && unified(web, .chat) == unified(native, .chat), "unified ChatGPT")
        check(unified(web, .work) != nil && unified(web, .work) == unified(native, .work), "work mode chat")
        check(unified(web, .chat) != unified(web, .work), "distinct work and personal chat identities")
        check(unified(thread, .work) == nil, "work mode rejects Codex route")
        check(unified(thread, .codex) != nil && unified(thread, .chat) == nil, "stale Codex route")
        check(unified(web, .codex) == nil && unified(web, nil) == nil, "mode required")
        check(unified(web, .chat) != unified(thread, .codex), "same UUID different modes")
        check(unified(web, .chat) != route(web).key, "separate installations")
        check(unified(nil, .chat) == nil && unified(web, .chat, thread) == nil, "ambiguous destination")
        check(route(nil, web).confirmed(transcript: false, webComposer: true) != nil, "exact prompt web ID")
        check(route(web).confirmed(transcript: false, webComposer: true) == nil, "window alone")
        check(route(nil, web).confirmed(transcript: false, webComposer: false) == nil, "unknown editor")
        check(route(nil, nil).confirmed(transcript: true, webComposer: true) == nil, "no identity")
        check(
            route(web, "about:blank").confirmed(transcript: true, webComposer: true) == nil,
            "loading document")
        check(
            route(web, web.replacingOccurrences(of: a, with: b)).confirmed(
                transcript: false, webComposer: true) == nil, "switched chat")
        let draft = "甲🌙甲"
        func snapshot(_ i: Int, _ n: Int, _ value: String?) -> SelectionGuard? {
            SelectionGuard(range: NSRange(location: i, length: n), text: value, raw: draft)
        }
        check(snapshot(1, 2, "🌙") != nil, "valid UTF-16")
        check(snapshot(1, 1, "🌙") == nil, "split surrogate")
        check(snapshot(0, 1, "甲") != snapshot(3, 1, "甲"), "same text different selection")
        check(snapshot(0, 0, nil) != snapshot(1, 0, nil), "caret moved")
        check(snapshot(0, 4, draft) != snapshot(0, 0, ""), "full selection cleared")
        check(snapshot(0, 4, draft) != nil, "full selection")
        check(snapshot(0, 1, nil) == nil && snapshot(0, 1, "乙") == nil, "invalid text")
        check(snapshot(Int.max, 1, "") == nil && snapshot(1, Int.max, "") == nil, "overflow")
        check(SelectionGuard(range: nil, text: "", raw: draft) == nil, "missing range")
        check(ChatMode.parse("切换模式，当前模式：ChatGPT") == .chat, "chat mode")
        check(ChatMode.parse("切换模式，当前模式：ChatGPT 工作") == .work, "work mode")
        check(ChatMode.work.target == "ChatGPT" && ChatMode.work != .chat, "work uses chat rules only")
        check(ChatMode.parse("切换模式，当前模式：Codex") == .codex, "codex mode")
        check(ChatMode.parse("Switch mode, current mode: ChatGPT") == .chat, "English")
        for unknown in ["ChatGPT 工作", "切换模式，当前模式：ChatGPT 工作区", "切换模式，当前模式：ChatGPT 工作 副本", "Codex", "询问 ChatGPT", "切换模式，当前模式：Codex Pro", "选择模型", ""] {
            check(ChatMode.parse(unknown) == nil, "unknown mode")
        }
        let link = SelectionLink(pid: 8, bundle: codex, source: "原稿", now: 100)
        func permitted(_ output: String, pid: pid_t = 8, app: String = "com.openai.codex", now: Double = 101)
            -> Bool
        {
            (try? link.validate(output, pid: pid, bundle: app, at: now)) != nil
        }
        check(permitted("甲🌙\n乙", now: 699), "edited")
        check(!permitted("原稿") && !permitted("  "), "empty or unchanged")
        check(!permitted("新稿", pid: 9) && !permitted("新稿", app: chat), "wrong host")
        check(!permitted("新稿", now: 700) && !permitted("新稿", now: 99), "clock")
        check(!permitted(String(repeating: "🌙", count: 8001)), "length")
        check(!permitted("图片\u{fffc}"), "embedded content")

        let scope = UUID()
        let ticket = SelectionReturn(scope: scope, raw: "草稿", clipboard: 27)
        func canReturn(
            _ draft: String = "草稿", changed: Bool = false, result: String = "改写",
            warning: Bool = false, clipboard: Int = 27, focused: Bool = true,
            review: Bool = false, mode: Int = 0
        ) -> Bool {
            let output = EditOutcome(text: result, warnings: warning ? ["风险"] : [], decision: "测试")
            return ticket.allowed(
                scope: changed ? UUID() : scope, draft: draft, output: output,
                clipboard: clipboard, focused: focused, review: review, writeMode: mode)
        }
        check(canReturn() && canReturn(mode: 1), "explicit return")
        check(!canReturn("新稿") && !canReturn(changed: true), "stale draft or different workspace")
        check(!canReturn(result: "草稿") && !canReturn(warning: true), "unchanged or risk")
        check(!canReturn(clipboard: 28) && !canReturn(focused: false), "user moved on")
        check(!canReturn(review: true) && !canReturn(mode: 2) && !canReturn(mode: 3), "privacy and review")
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        board.setString("原有剪贴板", forType: .string)
        let copy = try ClipboardSnapshot(board: board)
        try copy.place("新稿🌙")
        check(board.string(forType: .string) == "新稿🌙", "temporary copy")
        copy.restore()
        check(board.string(forType: .string) == "原有剪贴板", "restored")
        let second = try ClipboardSnapshot(board: board)
        try second.place("另一版")
        board.clearContents()
        board.setString("新复制的内容", forType: .string)
        second.restore()
        check(board.string(forType: .string) == "新复制的内容", "newer copy wins")
        let third = try ClipboardSnapshot(board: board)
        board.clearContents()
        check((try? third.place("冲突")) == nil, "race before copy")
        print("PASS 会话地址与选区、模式、临时剪贴板", count)
    }
}
