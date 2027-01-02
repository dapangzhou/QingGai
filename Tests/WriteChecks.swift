import AppKit

// Two independent native editors with identical text. Only the AX transport is
// simulated. No application activation, key events, system clipboard or network.
@MainActor private final class Fixture: DirectEditor {
    let a = NSTextView(), b = NSTextView()
    let source = "相同草稿🌙"
    var active: NSTextView
    var supportsSelectionWrite = true, supportsValueWrite = false
    var embedded = false
    var onSelect: (() -> Void)?
    var afterWrite: (() -> Void)?
    var writeResult: AXError = .success
    var writes = 0
    let fence = WriteGuard()
    let thread = UUID()
    var currentThread: UUID
    var original: NSRange
    init() {
        active = a
        currentThread = thread
        original = NSRange(location: source.utf16.count, length: 0)
        for field in [a, b] {
            field.string = source
            field.setSelectedRange(original)
        }
    }
    var selectedRange: NSRange? { active.selectedRange() }
    var selection: String? { (active.string as NSString).substring(with: active.selectedRange()) }
    func current(_ raw: String) -> Bool { active === a && a.string.utf16.elementsEqual(raw.utf16) }
    func selectForWrite(_ length: Int) -> AXError {
        active.setSelectedRange(NSRange(location: 0, length: length))
        onSelect?()
        return .success
    }
    func setText(_ value: String, selected: Bool) -> AXError {
        writes += 1
        guard writeResult == .success else { return writeResult }
        if selected {
            active.insertText(value, replacementRange: active.selectedRange())
        } else {
            active.string = value
        }
        afterWrite?()
        return .success
    }
    func run(_ raw: String? = nil, _ result: String = "已优化✨") async throws -> Bool {
        try await replaceDirect(
            raw: raw ?? source, with: result,
            validate: { self.fence.check(self.active === self.a && self.thread == self.currentThread) },
            selectionUnchanged: { self.original == self.selectedRange })
    }
}

@main enum WriteChecks {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        var count = 0
        func check(_ ok: Bool, _ name: String) {
            precondition(ok, name)
            count += 1
        }
        let shell = ConversationRoute.desktopShell
        let uuid = UUID().uuidString
        let thread = "codex://threads/" + uuid
        func route(
            _ win: String? = "", _ web: String? = shell, _ doc: String? = nil,
            _ host: String = "com.openai.codex"
        ) -> ConversationRoute {
            ConversationRoute(host: host, window: win, webURL: web, webDocument: doc, mode: .codex)
        }
        func newDraft(
            _ r: ConversationRoute, _ mode: ChatMode? = .codex, _ home: Bool = true,
            _ transcript: Bool = false, _ editor: Bool = true
        ) -> Bool {
            r.allowsNewDraft(mode: mode, home: home, transcript: transcript, editor: editor)
        }
        check(newDraft(route()) && newDraft(route(), .chat), "home layout in both modes")
        check(route().key == nil, "no shared project or cache key")
        check(!newDraft(route("", shell, "")), "unexpected web document")
        check(!newDraft(route("unknown")), "unexpected window document")
        check(!newDraft(route(), nil), "unrecognized mode")
        check(!newDraft(route(), .chat, false), "ordinary editor")
        check(!newDraft(route(), .codex, true, true), "existing conversation")
        check(!newDraft(route(), .chat, true, false, false), "unconfirmed field")
        check(!newDraft(route("", shell, nil, "com.openai.chat")), "wrong app")
        check(!newDraft(route(nil, nil)) && !newDraft(route("", shell + "?q=1")), "unknown address")
        check(!newDraft(route(thread)) && !newDraft(route(nil, shell, thread)), "mixed home and thread")
        check(route(thread).confirmed(transcript: false, webComposer: true) == nil, "shell is not a thread")
        check(route("", shell, thread).key != nil, "independent web document")
        check(
            route(thread, shell, "codex://threads/" + UUID().uuidString).key == nil, "conflicting documents")
        let normal = Fixture()
        check(try await normal.run(), "caret to full selection")
        check(normal.a.string == "已优化✨" && normal.b.string == normal.source, "only the first editor")
        normal.original = normal.a.selectedRange()
        check(try await normal.run("已优化✨", normal.source), "undo")
        check(normal.a.string == normal.source && normal.writes == 2, "exact restore")
        let full = Fixture()
        full.original = NSRange(location: 0, length: full.source.utf16.count)
        full.a.setSelectedRange(full.original)
        full.onSelect = { preconditionFailure("already selected") }
        check(try await full.run(), "whole draft already selected")
        let native = Fixture()
        native.supportsSelectionWrite = false
        native.supportsValueWrite = true
        check(try await native.run(), "native AXValue")
        let unsupported = Fixture()
        unsupported.supportsSelectionWrite = false
        check(try await !unsupported.run() && unsupported.writes == 0, "unsupported before mutation")
        for scenario in ["window", "thread", "return", "mode", "selection", "draft", "embedded", "failure"] {
            let x = Fixture()
            x.onSelect = { [unowned x] in
                switch scenario {
                case "window": x.active = x.b
                case "thread": x.currentThread = UUID()
                case "return":
                    x.active = x.b
                    x.fence.check(x.active === x.a)
                    x.active = x.a
                case "mode": x.fence.invalidate()
                case "selection": x.a.setSelectedRange(NSRange(location: 1, length: 0))
                case "draft": x.a.string += "保留"
                case "embedded": x.embedded = true
                default: x.writeResult = .cannotComplete
                }
            }
            let answer = try? await x.run()
            check(answer == nil && x.writes == (scenario == "failure" ? 1 : 0), scenario)
            check(
                x.a.string == x.source + (scenario == "draft" ? "保留" : "") && x.b.string == x.source,
                "both originals " + scenario)
        }
        let rollback = Fixture()
        rollback.afterWrite = { [unowned rollback] in rollback.a.string = rollback.source }
        let rolled = try? await rollback.run()
        check(rolled == nil && rollback.writes == 1, "rollback, no retry")
        let switched = Fixture()
        switched.afterWrite = { [unowned switched] in switched.active = switched.b }
        let moved = try? await switched.run()
        check(
            moved == nil && switched.writes == 1 && switched.b.string == switched.source, "switch on readback"
        )
        print("PASS 星光直写、同稿跨窗口与会话、切回、选区、撤销和回读", count)
        // A delayed synthetic completion and two real offscreen text editors.
        // This exercises the route and write guards, not host AX notifications.
        let beforeMatrix = count
        for mode in [ChatMode.chat, .codex] {
            for fresh in [true, false] {
                let destination = mode == .chat ? "https://chatgpt.com/c/" + uuid : thread
                let origin = ConversationRoute(
                    host: "com.openai.codex", window: fresh ? "" : destination,
                    webURL: shell, webDocument: nil, mode: mode)
                let resolved =
                    fresh
                    ? origin.allowsNewDraft(mode: mode, home: true, transcript: false, editor: true)
                    : origin.confirmed(transcript: true, webComposer: true) != nil
                check(resolved, mode.rawValue + " 新建或历史")
                for scenario in ["stable", "away", "back", "typing", "range", "attachment"] {
                    let field = Fixture()
                    let reply = try await Engine.pipeline(
                        field.source, style: .smart, history: .empty(""), speed: .quick
                    ) { _ in
                        try await Task.sleep(nanoseconds: 15_000_000)
                        switch scenario {
                        case "away": field.active = field.b
                        case "back":
                            field.active = field.b
                            field.fence.check(field.active === field.a)
                            field.active = field.a
                        case "typing": field.a.string += "续写"
                        case "range": field.a.setSelectedRange(NSRange(location: 0, length: 2))
                        case "attachment": field.embedded = true
                        default: break
                        }
                        return "请整理相同草稿🌙"
                    }
                    check(reply.warnings.isEmpty && reply.text != field.source, "模拟回包可用")
                    let inserted = try? await field.run(field.source, reply.text)
                    if scenario == "stable" {
                        check(inserted == true && field.writes == 1 && field.a.string == reply.text, "只写一次")
                        field.original = field.a.selectedRange()
                        check(try await field.run(reply.text, field.source), "撤销本次回填")
                        check(
                            field.a.string.utf16.elementsEqual(field.source.utf16) && field.writes == 2,
                            "逐字撤销")
                    } else {
                        check(inserted != true && field.writes == 0, "禁止写入 " + scenario)
                        check(field.a.string == field.source + (scenario == "typing" ? "续写" : ""), "保留文字")
                    }
                    check(field.b.string == field.source, "不碰另一输入框")
                }
            }
        }
        print("PASS ChatGPT / Codex 新建和历史布局，延迟回包、切换、打字、选区、嵌入对象和撤销", count - beforeMatrix)
    }
}
