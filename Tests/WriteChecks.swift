import AppKit

// Two independent native editors with identical text. Only the AX transport is
// simulated. No application activation, key events, general clipboard or network.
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
    var payload: String?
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
        payload = value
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
        let segmentStart = count
        check(SelectionGuard(range: NSRange(location: 0, length: 1), text: "e", raw: "e\u{301}") == nil, "不截断组合字符")
        check(SelectionGuard(range: NSRange(location: 0, length: 2), text: "👩", raw: "👩‍💻") == nil, "不截断组合表情")
        func blocked(_ left: String, _ middle: String, _ right: String, _ term: String) -> Bool {
            let range = NSRange(location: left.utf16.count, length: middle.utf16.count)
            return (try? SelectionGuard.checkProject([term], in: left + middle + right, selection: range)) == nil
        }
        check(blocked("头部Ａ", "bＣ", "尾部", "abc"), "项目保护词宽度与大小写")
        check(blocked("甲\r\n", "乙", "丙", "甲乙"), "项目保护词跨换行")
        check(blocked("甲", "乙", "\u{200b}丙", "乙丙"), "项目保护词跨零宽空格")
        check(blocked("甲甲", "甲", "丙", "甲甲"), "项目保护词跨重叠文本")
        check(blocked("🐋🐋", "🐋", "尾部", "🐋🐋"), "补充平面重叠词")
        check(!blocked("甲乙", "丙丁", "甲乙", "甲乙"), "项目保护词仅在未选中部分")
        let middle = " \r\n改我🌙\n "
        let prefix = "前文🌙é", suffix = "后文" + middle
        let raw = prefix + middle + suffix
        let span = NSRange(location: prefix.utf16.count, length: middle.utf16.count)
        guard let passage = SelectionGuard(range: span, text: middle, raw: raw) else {
            preconditionFailure("选区模拟失败")
        }
        let combined = try passage.replacing(in: raw, with: "优化片段🐋")
        let payload = " \r\n优化片段🐋\n "
        check(try passage.inserted(in: raw, result: combined).text.utf16.elementsEqual(payload.utf16), "精确提取替换片段")
        for bad in ["另一个前缀" + payload + suffix, prefix + payload + "新后文", "短", prefix + suffix,
                    "前文🌙e\u{301}" + payload + suffix, prefix + "\u{301}" + payload + suffix] {
            check((try? passage.inserted(in: raw, result: bad)) == nil, "拒绝越界或改变旁文的结果")
        }
        let segment = Fixture()
        segment.a.string = raw; segment.a.setSelectedRange(span)
        check(try await segment.replaceDirect(
            raw: raw, with: combined, passage: passage, validate: { true },
            selectionUnchanged: { segment.selectedRange == span }), "直接写入原选区")
        check(segment.payload == payload && segment.writes == 1 && segment.current(combined), "直写不传旁文")
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let prefs = UserDefaults.standard, domain = UserDefaults.argumentDomain
        let saved = prefs.volatileDomain(forName: domain)
        defer { prefs.setVolatileDomain(saved, forName: domain) }
        prefs.setVolatileDomain(["v4.write": 1, "blockedTerms3": ""], forName: domain)
        for scenario in ["选区", "全文", "换框", "改字", "选中第二处同文", "附件", "剪贴板变化", "旁文变化"] {
            let field = Fixture()
            let whole = scenario == "全文"
            let original = whole ? NSRange(location: 0, length: 0) : span
            field.a.string = raw; field.a.setSelectedRange(original)
            board.clearContents(); board.setString("原有内容", forType: .string)
            let backup = try ClipboardSnapshot(board: board)
            var keys = [CGKeyCode](), pasted: String?
            let answer: Void? = try? await field.paste(
                raw: raw, with: scenario == "旁文变化" ? combined + "增写" : combined,
                passage: whole ? nil : passage, backup: backup, projectTerms: { whole ? [] : ["前文"] }, command: { key in
                    keys.append(key)
                    switch key {
                    case 0: _ = field.selectForWrite(raw.utf16.count)
                    case 9:
                        pasted = board.string(forType: .string)
                        _ = field.setText(pasted ?? "", selected: true)
                    default: preconditionFailure("只允许全选和粘贴")
                    }
                }, validate: {
                    if backup.stillOurs {
                        switch scenario {
                        case "换框": field.active = field.b
                        case "改字": field.a.string += "续写"
                        case "选中第二处同文":
                            field.a.setSelectedRange((raw as NSString).range(of: middle, options: .backwards))
                        case "附件": field.embedded = true
                        case "剪贴板变化": board.clearContents(); board.setString("手动新复制", forType: .string)
                        default: break
                        }
                    }
                    return true
                }, selectionUnchanged: { field.selectedRange == original })
            backup.restore()
            if whole || scenario == "选区" {
                check(answer != nil && keys == (whole ? [0, 9] : [9]), "粘贴次数 " + scenario)
                check(pasted == (whole ? combined : payload), "临时剪贴板的内容 " + scenario)
                check(field.current(combined) && field.writes == 1, "回读合并全文 " + scenario)
            } else {
                check(answer == nil && keys.isEmpty && field.writes == 0, "变更后停止回填 " + scenario)
                check(field.a.string == raw + (scenario == "改字" ? "续写" : ""), "保留现稿 " + scenario)
            }
            check(board.string(forType: .string) == (scenario == "剪贴板变化" ? "手动新复制" : "原有内容"), "恢复 " + scenario)
            check(field.b.string == field.source, "保留其他输入框 " + scenario)
        }
        for scenario in ["整稿撤销", "隐私优先", "仅预览", "保护词新增", "项目词在旁文", "粘贴前改隐私", "粘贴前改项目"] {
            let field = Fixture()
            field.a.string = combined
            field.a.setSelectedRange(NSRange(location: 0, length: combined.utf16.count))
            let mode = scenario == "隐私优先" ? 2 : (scenario == "仅预览" ? 3 : 1)
            prefs.setVolatileDomain(["v4.write": mode, "blockedTerms3": scenario == "保护词新增" ? "前文" : ""], forName: domain)
            board.clearContents(); board.setString("原有内容", forType: .string)
            let beforeCount = board.changeCount
            let backup = try ClipboardSnapshot(board: board)
            var commands = [CGKeyCode]()
            let answer: Void? = try? await field.paste(
                raw: combined, with: raw, passage: nil, backup: backup, projectTerms: {
                    scenario == "项目词在旁文" || (scenario == "粘贴前改项目" && backup.stillOurs) ? ["前文"] : []
                }, command: { key in
                    commands.append(key)
                    if key == 9 { _ = field.setText(board.string(forType: .string) ?? "", selected: true) }
                }, validate: {
                    if scenario == "粘贴前改隐私" && backup.stillOurs {
                        prefs.setVolatileDomain(["v4.write": 2, "blockedTerms3": ""], forName: domain)
                    }
                    return true
                }, selectionUnchanged: { true })
            backup.restore()
            let allowed = scenario == "整稿撤销"
            check((answer != nil) == allowed && commands == (allowed ? [9] : []), "撤销模式 " + scenario)
            check(field.current(allowed ? raw : combined), "撤销核对全文 " + scenario)
            check(board.string(forType: .string) == "原有内容", "撤销恢复独立剪贴板 " + scenario)
            if !allowed && !scenario.hasPrefix("粘贴前") {
                check(board.changeCount == beforeCount, "撤销前拒绝借用剪贴板 " + scenario)
            }
        }
        prefs.setVolatileDomain(saved, forName: domain)
        print("PASS 项目保护词、选区直写和独立剪贴板回填", count - segmentStart)
        let beforeUndo = count
        let owner = QingGai()
        owner.standalone = true
        let twice = Fixture()
        let first = "第一版🌙，只写周日。"
        let second = "第二版🌙，只写周日。"
        for result in [first, second] {
            let raw = twice.a.string
            twice.original = twice.a.selectedRange()
            check(try await twice.run(raw, result), "确认写入后记录撤销")
            let revision = Revision(before: raw, after: result, at: Date(), style: .smart, speed: .smart)
            owner.recordWrite(revision)
            check(owner.previous?.id == revision.id && owner.stack == [revision.id], "只保留最近一次撤销")
            check(owner.versions.items.map(\.id) == [revision.id], "上一轮不再出现在聊天版本中")
        }
        guard let undo = owner.previous else { preconditionFailure("缺少最近一次撤销") }
        check(undo.before == first && undo.after == second, "连续改写的撤销目标是上一版")
        twice.original = twice.a.selectedRange()
        check(try await twice.run(undo.after, undo.before), "写回上一版")
        owner.recordWrite(nil)
        check(owner.previous == nil && owner.stack.isEmpty && owner.versions.items.isEmpty, "撤销后清空")
        owner.undo()
        check(owner.running == nil && !owner.writing && owner.previous == nil, "重复撤销不发起写入")
        check(twice.a.string.utf16.elementsEqual(first.utf16) && twice.writes == 3, "第二次撤销不再退回初稿")
        check(twice.b.string == twice.source, "未触碰同文的另一输入框")
        for reason in ["移开焦点后切回", "移动选区", "继续打字", "切换会话"] {
            let field = Fixture()
            field.a.string = undo.after
            field.original = NSRange(location: undo.after.utf16.count, length: 0)
            field.a.setSelectedRange(field.original)
            field.onSelect = { [unowned field] in
                switch reason {
                case "移开焦点后切回":
                    field.active = field.b
                    field.fence.check(field.active === field.a)
                    field.active = field.a
                case "移动选区": field.a.setSelectedRange(NSRange(location: 0, length: 1))
                case "继续打字": field.a.string += "续写"
                default: field.currentThread = UUID()
                }
            }
            let restored = try? await field.run(undo.after, undo.before)
            check(restored != true && field.writes == 0, "停止过期撤销 " + reason)
            check(field.a.string == second + (reason == "继续打字" ? "续写" : ""), "保留现稿 " + reason)
            check(field.b.string == field.source, "不写入其他目标 " + reason)
        }
        print("PASS 连续两次优化、单步撤销和写入前变化", count - beforeUndo)
        // A delayed synthetic completion and two real offscreen text editors.
        // This exercises the route and write guards, not host AX notifications.
        let beforeMatrix = count
        for mode in [ChatMode.chat, .work, .codex] {
            for fresh in [true, false] {
                let destination = mode == .codex ? thread : "https://chatgpt.com/c/" + uuid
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
