import Foundation

// Synthetic AX metadata only. No apps, clipboard, user defaults or network.
@main enum DestinationChecks {
    static func main() {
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
        print("PASS 会话地址与选区", count)
    }
}
