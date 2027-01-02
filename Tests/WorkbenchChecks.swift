import AppKit
import SwiftUI

#if !QINGGAI_TEST
    #error("This fixture runs only with the offline edit path")
#endif

// In-memory, synthetic records only. No clipboard access, keychain access, live editor or network.
@main @MainActor enum WorkbenchChecks {
    static var count = 0, failures = 0
    static func expect(_ condition: Bool, _ label: String) {
        count += 1
        if !condition { failures += 1; print("FAIL", label) }
    }
    static var settings: [String: Any] = [:]
    static func configure(_ changes: [String: Any] = [:]) {
        let args = settings.merging(changes) { _, new in new }
        UserDefaults.standard.setVolatileDomain(args, forName: UserDefaults.argumentDomain)
    }
    static let draft = "帮我选购一台电脑。"
    static let budget = "可接受的价格范围？"
    static let topic = "这次最想得到什么？"
    static let sample = "请比较两种方案，只看价格，别替我选。"
    static let response = "请只按价格比较两种方案，不要替我做出选择。"
    static let context = History(turns: [.init(user: "只说明主要差异", assistant: "已记录这条要求")], label: "测试")

    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let d = UserDefaults.standard, domain = UserDefaults.argumentDomain
        let old = d.volatileDomain(forName: domain)
        defer { d.setVolatileDomain(old, forName: domain) }
        var service = ModelService(.custom), reviewer = ModelService(.custom)
        service.address = "http://127.0.0.1:12345/v1"; service.model = "demo"
        reviewer.address = "http://127.0.0.1:23456/v1"; reviewer.model = "review"
        let list = ServiceList(profiles: [service, reviewer], selected: service.id)
        settings = [
            ServiceList.key: try JSONEncoder().encode(list), "review": false, "v4.write": 0, "v4.mask": false,
            "v4.privacy": 0, "v4.routing": 0, "v4.preview": true, "v4.single": false,
            "v4.route.review": reviewer.id.uuidString, "v4.route.backup": reviewer.id.uuidString,
            "disableProfile3": false, Profile.general.key: "句子尽量简短", "blockedTerms3": "",
            "noHistory": false, "historyScope": 3, "alwaysHistory": true, "v4.days": 0, "v4.learn": false,
            "v4.stream": false, "approach3": 0,
        ]
        configure()
        let owner = QingGai()
        try verifyPreview(owner.studio)
        try verifyDirectEditing(owner)
        verifyAdoption(owner.studio)
        verifySummary(owner.studio)
        try layout(owner)
        print("工作台来源、核对、采用、预览和布局", count, "项，失败", failures)
        if failures > 0 { exit(1) }
    }
    static func verifyPreview(_ m: StudioModel) throws {
        let book = Notebook(title: "演示资料", note: "先列差异")
        let data = LocalLibrary(books: [book], preferences: ["具体说明不确定项"])
        let source = "请润色这段话“材料只留本机”，联系 demo@example.org。"
        func packet(_ mode: PrivacyLevel, speed: Speed = .deep, link: Bool = false) throws -> Delivery {
            m.reset(source, history: context); m.mode = mode; m.speed = speed; m.target = "Codex"
            m.library.loadFixture(data); m.library.selected = book.id
            if link { m.link = SelectionLink(pid: 5, bundle: "com.openai.codex", source: source) }
            m.prepare(preview: true)
            guard m.viewPreview, let p = m.pending else { throw Problem("没有预览 " + m.notice) }
            return p
        }
        let p = try packet(.standard)
        let summary = DeliveryOverview(p, selection: false)
        expect(summary.route == "127.0.0.1:12345  /  demo" && p.guide.target == "Codex", "接收模型和目标环境分开")
        expect(
            p.cap == 2 && summary.review?.contains("23456") == true
                && summary.review?.contains("review") == true, "复核接收方")
        expect(!summary.profile.isEmpty && summary.supplement.contains("先列差异"), "显示实际偏好与项目要求")
        expect(summary.material && !summary.body.contains("材料只留本机") && summary.body.contains("⟦QG"), "原文占位")
        expect(!m.previewText.contains("材料只留本机") && !m.previewText.contains("Authorization"), "完整预览核对")
        let request = try p.request(UUID(), key: "")
        guard let data = request.httpBody,
            let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let prompts = obj["messages"] as? [[String: String]], let raw = prompts.last?["content"],
            let body = try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any],
            let history = body["earlier_turns"] as? [[String: String]], let sys = prompts.first?["content"]
        else { throw Problem("无法核对虚构报文") }
        expect(body["current_draft"] as? String == summary.body, "概览正文等于请求正文")
        expect(
            history.first?["user"] == context.turns.first?.user
                && history.first?["assistant"] == context.turns.first?.assistant, "上文对应")
        expect(sys.contains(summary.supplement) && sys.contains(summary.profile), "只显示实际发送的附加资料")
        m.references = .empty("已排除"); m.cancelPreview()
        expect(!m.viewPreview && m.pending == nil && m.previewText.isEmpty && m.draft == source, "排除上文不发送")
        m.prepare(preview: true)
        expect(m.pending?.history.count == 0 && !m.previewText.contains("已记录这条要求"), "排除后再次预览")
        let e = try packet(.enhanced)
        let hidden = DeliveryOverview(e, selection: false)
        expect(
            e.envelope.masked && !hidden.body.contains("demo@example.org") && hidden.body.contains("⟪隐私"),
            "不还原隐私")
        expect(
            hidden.supplement.isEmpty && hidden.profile.isEmpty && hidden.context.contains("无偏好"), "脱敏指令不冒充偏好"
        )
        let selected = try packet(.standard, speed: .quick, link: true)
        let overview = DeliveryOverview(selected, selection: true)
        expect(
            overview.context.contains("选区") && overview.privacy.contains("完全隔离")
                && selected.history.count == 0, "选区隔离")
        expect(
            overview.review == nil && selected.cap == 1 && overview.profile.isEmpty
                && overview.supplement.isEmpty, "极速无复核")
        expect(m.returningFromDraft && m.pending != nil, "普通选区预览允许选择返回")
        m.cancelPreview()
        m.showResult(
            .init(text: response, warnings: [], decision: "示例"), raw: source, source: .draft, packet: selected
        )
        m.revise(original: false)
        expect(m.viewPreview && !m.returningFromDraft, "版本调整不自动返回")
        m.cancelPreview()
        let old = SelectionLink(pid: 5, bundle: "com.openai.codex", source: "é", now: 2)
        let same = SelectionLink(pid: 5, bundle: "com.openai.codex", source: "é", now: 2)
        expect(old.identifies(same) && !old.identifies(nil), "选区来源身份")
        expect(
            !old.identifies(.init(pid: 5, bundle: "com.openai.codex", source: "e\u{301}", now: 2)), "选区字节更新")
        expect(!old.identifies(.init(pid: 5, bundle: "com.openai.codex", source: "é", now: 3)), "新选区时刻")
        expect((try? old.validate("新稿", pid: 5, bundle: "com.openai.codex", at: 601)) != nil, "599 秒")
        expect((try? old.validate("新稿", pid: 5, bundle: "com.openai.codex", at: 602)) == nil, "600 秒")
        m.reset(); m.library.loadFixture(LocalLibrary())
    }
    static func verifyDirectEditing(_ owner: QingGai) throws {
        // This is the real macOS draft view, hosted offscreen. Only the key-window
        // predicate passed to fillDraft is synthetic. No AX, clipboard or model access.
        let m = owner.studio
        let prefix = "甲🌕，保留前文", suffix = "后文也保留。"
        let middle = "  " + draft + "\n"
        let whole = prefix + middle + suffix
        let selected = (whole as NSString).range(of: middle)
        let result = "请对比几款电脑。"
        let merged = prefix + "  " + result + "\n" + suffix
        let edit = EditOutcome(text: result, warnings: ["检查否定条件"], decision: "初稿")
        m.reset(whole, history: context); m.mode = .standard; m.speed = .smart; m.target = "通用"
        let book = Notebook(title: "演示项目", note: "只限当前项目")
        m.library.loadFixture(.init(books: [book], preferences: ["资料偏好"]))
        m.library.selected = book.id
        m.direction = "不应发送本方向"
        m.answers[budget] = "4200 元"
        let host = NSHostingView(rootView: StudioView(owner))
        let rect = NSRect(x: 0, y: 0, width: 850, height: 655)
        let window = NSWindow(
            contentRect: rect, styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.contentView = host; host.frame = rect
        func settle() {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.08))
        }
        settle()
        guard let view = m.draftEditor else { throw Problem("工作台未挂接原生草稿区") }
        defer {
            window.contentView = nil
            m.draftEditor = nil
            m.reset(); m.library.loadFixture(LocalLibrary()); configure()
        }
        expect(view.string == whole && view.isEditable && !view.isRichText, "工作台原生纯文本草稿")
        view.setSelectedRange(selected)
        let initial = m.draftID
        owner.editorStar()
        guard m.viewPreview, m.starPreview, let packet = m.pending,
            let target = m.pendingTarget
        else { throw Problem("选区首次授权未预览 " + m.notice) }
        expect(target.fragment == draft && target.matches(m), "UTF-16 选区与编辑器匹配")
        expect(packet.privacy.isolated && packet.history.count == 0 && packet.supplemental.isEmpty
            && !packet.guide.preferences, "工作台选区只提交片段")
        expect(packet.envelope.body == draft && !m.previewText.contains(prefix) && !m.previewText.contains(suffix)
            && !m.previewText.contains("不应发送本方向") && !m.previewText.contains("4200")
            && !m.previewText.contains("只限当前项目"), "预览不泄露旁文、补充或项目")
        let key = try LocalCache.digest(packet, scope: m.scope.uuidString + "|" + draft)
        m.cache.item = .init(key: key, edit: edit, date: Date())
        var fills = 0
        m.run(packet) { answer in
            if m.fillDraft(answer, original: whole, id: m.scope, focused: true,
                review: false, preview: false, capture: target)
            { fills += 1 }
        }
        settle()
        expect(fills == 1 && m.draft == merged && view.string == merged, "带提示的选区仅覆盖原处")
        expect(m.original == draft && m.base == draft && m.text == result && m.canUndoDraft
            && !m.showsResult && m.isFilled && !m.canAdopt, "回填只显示一次且可撤销")
        expect(m.direction == "不应发送本方向" && m.answers[budget] == "4200 元", "不清除未发送的补充")
        m.library.selected = nil
        expect(!m.canUndoDraft, "撤销不能应用到其他项目")
        m.library.selected = book.id
        m.undoStar(); settle()
        expect(view.string == whole && m.draftID == initial && view.selectedRange() == selected
            && !m.showsResult && !m.canUndoDraft, "撤销恢复完整草稿和原选区")
        let once = try DraftTarget(m)
        view.setSelectedRange(NSRange(location: 0, length: 0))
        expect(!once.matches(m) && !m.fillDraft(edit, original: whole, id: m.scope, focused: true,
            review: false, preview: false, capture: once), "选区变化阻止直写")
        view.setSelectedRange(selected)
        expect(!once.matches(m), "移开后选回同一片段不能复用旧授权")
        let fresh = try DraftTarget(m)
        m.library.selected = nil
        expect(!fresh.matches(m), "换项目不回填")
        m.library.selected = book.id
        view.setSelectedRange(NSRange(location: selected.location, length: 2))
        expect((try? DraftTarget(m)) == nil, "空白选区不会扩大到全文")
        view.setSelectedRange(selected)
        owner.editorStar()
        guard let stale = m.pending else { throw Problem("缺少旧选区预览") }
        view.setSelectedRange(NSRange(location: 0, length: 0))
        m.run(stale) { _ in fills += 1 }
        expect(fills == 1 && !m.working && m.pending == nil && m.draft == whole, "预览后改选区不发送")

        m.reset(whole); settle()
        view.setSelectedRange(selected)
        configure(["v4.write": 3])
        owner.editorStar()
        guard let preview = m.pending else { throw Problem("缺少仅预览选区请求") }
        let clean = EditOutcome(text: result, warnings: [], decision: "初稿")
        m.cache.item = .init(
            key: try LocalCache.digest(preview, scope: m.scope.uuidString + "|" + draft),
            edit: clean, date: Date())
        owner.runStar(preview)
        expect(m.showsResult && m.currentFragment && m.text == result && m.draft == whole,
            "仅预览中当前选区结果不是旧稿")
        configure()
        m.adoptResult(m.resultID)
        expect(!m.resultIsCurrent && !m.canAdopt && m.draft == whole && m.starUndo == nil,
            "退出仅预览也不能把选区结果覆盖到全文")
        m.showResult(clean, raw: whole, source: .draft)
        expect(!m.currentFragment && m.resultIsCurrent, "整稿结果不继承选区标记")
        guard let previous = m.log.first else { throw Problem("未保存先前选区结果") }
        m.restoreVersion(previous.id)
        expect(m.currentFragment && !m.canAdopt, "恢复选区版本保留来源且不能覆盖全文")
        m.draft += "新文字"
        expect(!m.currentFragment && !m.canAdopt, "改稿后旧选区结果失效")

        let leading = " \t\r\n\r\n\u{200b}", trailing = "\u{feff}\n\n　"
        let combined = "👩🏽‍💻e\u{301}\r\n整理笔记。🌙"
        let segment = leading + combined + trailing
        for full in [false, true] {
            let left = full ? "" : prefix, right = full ? "" : suffix
            let input = left + segment + right
            m.reset(input, history: context); settle()
            let range = NSRange(location: left.utf16.count, length: segment.utf16.count)
            view.setSelectedRange(range)
            let target = try DraftTarget(m)
            expect(target.fragment == TextPolicy.plain(combined), "多行选区保护组合字符")
            owner.editorStar()
            guard let p = m.pending else { throw Problem("缺少多行选区预览 " + m.notice) }
            expect(p.privacy.isolated && p.history.count == 0 && !p.guide.preferences,
                "全选和部分选择均不带上文或偏好")
            m.cancelPreview()
            let answer = EditOutcome(text: "  \n" + result + "\t", warnings: [], decision: "初稿")
            expect(m.fillDraft(answer, original: input, id: m.scope, focused: true,
                review: false, preview: false, capture: target), "多行选区可回填")
            settle()
            let expected = left + leading + result + trailing + right
            expect(view.string.utf16.elementsEqual(expected.utf16), "保留首尾空白、CRLF、空段和零宽分隔符")
            m.undoStar(); settle()
            expect(view.string.utf16.elementsEqual(input.utf16) && view.selectedRange() == range,
                "撤销保留原始组合字符与分隔符")
        }
        let edited = try DraftTarget(m), original = m.draft
        m.draft += "继续编辑"
        expect(!m.fillDraft(edit, original: original, id: m.scope, focused: true, review: false,
            preview: false, capture: edited) && m.draft.hasSuffix("继续编辑"), "输入新文字后拒绝旧回包")
        m.draft = original; settle()
        expect(!edited.matches(m), "改回同一内容也不能回填旧结果")

        // Use real offscreen selections. Local checks see the surrounding text,
        // but a valid selection continues to send just the requested fragment.
        for kind in ["跨项目词", "跨全局词", "凭据片段", "旁文附件", "选区外项目词", "确认期间新增保护词",
                     "合并项目词", "合并全局词", "合并超长", "合并截断字符"] {
            let left = kind == "凭据片段" ? "演示密码：" : "演示🐋"
            let right = kind == "旁文附件" ? "末尾\u{fffc}" : "末尾玫瑰"
            let input = left + draft + right
            var project = book
            if kind == "跨项目词" { project.terms = "🐋帮我" }
            if kind == "合并项目词" { project.terms = "🐋请对比" }
            if kind == "选区外项目词" { project.terms = "末尾玫瑰" }
            configure(["blockedTerms3": kind == "跨全局词" ? "🐋帮我" : (kind == "合并全局词" ? "🐋请对比" : "")])
            m.reset(input); m.library.loadFixture(.init(books: [project])); m.library.selected = project.id
            settle()
            view.setSelectedRange(NSRange(location: left.utf16.count, length: draft.utf16.count))
            owner.editorStar()
            if ["跨项目词", "跨全局词", "凭据片段", "旁文附件"].contains(kind) {
                expect(m.pending == nil && !m.working && !m.viewPreview && m.draft == input, "拒绝提交 " + kind)
                m.cancelPreview()
                continue
            }
            guard let prepared = m.pending, let captured = m.pendingTarget else {
                throw Problem("未生成选区预览 " + kind + m.notice)
            }
            expect(prepared.envelope.body == draft && !m.previewText.contains(right), "只取选区 " + kind)
            m.cancelPreview()
            if kind == "确认期间新增保护词" {
                configure(["blockedTerms3": "🐋帮我"])
                expect((try? m.validate(prepared, source: .draft, raw: draft, capture: captured)) == nil, kind)
            } else {
                let output = kind == "合并超长" ? String(repeating: "甲", count: 15999)
                    : (kind == "合并截断字符" ? "\u{301}" + result : result)
                let changed = m.fillDraft(
                    .init(text: output, warnings: [], decision: "初稿"), original: input, id: m.scope,
                    focused: true, review: false, preview: false, capture: captured)
                let valid = kind == "选区外项目词"
                expect(changed == valid && m.draft == (valid ? left + output + right : input)
                    && m.canUndoDraft == valid, "选区合并保护 " + kind)
            }
        }
        configure()
        m.reset(sample)
        settle()
        let first = EditOutcome(text: response, warnings: ["否定"], decision: "初稿")
        let next = EditOutcome(text: "比较两种方案的价格，别替我选。", warnings: [], decision: "复核")
        for answer in [first, next] {
            let raw = m.draft
            let target = try DraftTarget(m)
            m.showResult(answer, raw: raw, source: .draft)
            expect(m.fillDraft(answer, original: raw, id: m.scope, focused: true, review: false,
                preview: false, capture: target), "连续优化直接覆盖")
            settle()
            expect(m.draft == answer.text && !m.showsResult && m.canUndoDraft && !m.canAdopt,
                "直接优化后只显示草稿")
        }
        m.undoStar(); settle()
        expect(m.draft == first.text && !m.showsResult && !m.canUndoDraft, "连续优化只撤销最近一次")
        m.undoStar(); expect(m.draft == first.text, "第二次撤销无效")

        // A known pair of models does not need a repeated disclosure, except when
        // the request adds project data, uses enhanced privacy or changes scope.
        m.reset(draft); m.library.loadFixture(LocalLibrary()); settle()
        owner.editorStar()
        guard let known = m.pending, known.needsReviewConfirm else { throw Problem("缺少复核配置") }
        m.cancelPreview()
        let acknowledged: [String: Any] = ["v4.preview": false, Disclosure.signature(known): true]
        configure(acknowledged)
        expect(!Disclosure.requiresConfirmation(known), "已确认的复核组合不再反复弹窗")
        m.cache.item = .init(
            key: try LocalCache.digest(known, scope: m.scope.uuidString + "|" + m.assembled),
            edit: edit, date: Date())
        owner.editorStar()
        expect(!m.viewPreview && m.pending == nil && m.text == result && m.draft == draft
            && !m.canUndoDraft && m.page == 0 && m.notice.contains("原稿已保留"), "普通优化无多余步骤，离屏拒写")
        // The submitted text includes the direction. Returning the bare draft still
        // means no change, and losing focus must leave the same request ready to retry.
        for step in ["原文", "失焦", "主动预览"] {
            m.reset(draft); settle()
            m.direction = "按预算对比"
            m.answer(budget, "4200 元")
            let request = m.assembled
            m.prepare(preview: true)
            guard let packet = m.pending else { throw Problem("缺少带调整要求的预览") }
            let candidate = step == "原文" ? draft : result
            m.cache.item = .init(
                key: try LocalCache.digest(packet, scope: m.scope.uuidString + "|" + request),
                edit: .init(text: candidate, warnings: [], decision: "初稿"), date: Date())
            if step == "主动预览" {
                m.run(packet)
                expect(m.showsResult && m.direction.isEmpty, "主动预览生成改写后清空本次方向")
            } else {
                m.cancelPreview()
                owner.editorStar()
                expect(m.assembled == request && m.direction == "按预算对比"
                    && m.notice.contains("原稿已保留"), step + "未回填时保留调整要求")
            }
            expect((step == "原文" ? !m.hasResult : m.text == candidate)
                && m.draft == draft && m.answers[budget] == "4200 元"
                && m.starUndo == nil && m.pending == nil && !m.viewPreview && !m.working,
                step + "保留草稿和访谈且不新增撤销动作")
        }
        m.mode = .enhanced
        owner.editorStar()
        expect(m.viewPreview && !m.working, "隐私增强仍确认")
        m.cancelPreview(); m.mode = .standard
        m.library.loadFixture(.init(books: [book])); m.library.selected = book.id
        owner.editorStar()
        expect(m.viewPreview && m.pending?.supplemental.contains("只限当前项目") == true, "附加项目仍确认")
        m.cancelPreview()
    }
    static func verifyAdoption(_ m: StudioModel) {
        m.reset()
        m.importDraft(nil)
        expect(m.draft.isEmpty && m.pending == nil, "无文字时保持空稿")
        m.importDraft("  \n")
        expect(m.draft.isEmpty, "忽略空白")
        m.importDraft(draft)
        expect(m.draft == draft && !m.working && !m.viewPreview, "显式粘贴只导入")
        m.importDraft("其他文字")
        expect(m.draft == draft, "防止粘贴覆盖")
        m.answer(topic, "比较选择")
        m.answer("比较时最看重什么？", "成本")
        expect(m.confirmedQuestions.count == 2 && m.assembled.contains("成本"), "有效访谈回答")
        m.answer(topic, "制定计划")
        expect(m.confirmedQuestions.count == 1 && !m.assembled.contains("成本"), "切换分支移除无效回答")
        m.answer(topic, "比较选择")
        expect(!m.assembled.contains("成本"), "切回分支不恢复历史回答")
        m.answer(topic, "")
        m.answer(budget, "4200 元")
        let first = m.assembled, id = m.draftID
        let safe = EditOutcome(text: "请比较 4200 元预算内的电脑。", warnings: [], decision: "初稿")
        m.showResult(safe, raw: first, source: .draft)
        let safeID = m.resultID
        expect(m.resultIsCurrent && m.canAdopt && m.draft == draft, "同源可采用")
        configure(["review": true]); expect(!m.canAdopt, "总是核对时不采用")
        configure(["v4.write": 3]); expect(!m.canAdopt, "仅预览时不采用")
        configure(["blockedTerms3": "4200"]); expect(!m.canAdopt, "保护词变化")
        configure()
        m.direction = "更自然"; expect(!m.canAdopt, "保留新方向")
        m.direction = ""; m.working = true
        expect(!m.canAdopt, "工作中不采用")
        m.working = false; m.viewPreview = true; expect(!m.canAdopt, "预览中不采用")
        m.viewPreview = false
        m.answer(budget, "3600 元"); m.adoptResult(safeID)
        expect(!m.resultIsCurrent && !m.canAdopt && m.draft == draft && m.assembled.contains("3600"), "不同预算")
        m.answer(budget, "4200 元")
        m.adoptResult(UUID()); expect(m.draft == draft && m.starUndo == nil, "过期采用按钮")
        m.adoptResult(safeID)
        expect(m.draft == safe.text && m.isFilled && m.answers.isEmpty && m.canUndoDraft, "采用只改本机草稿")
        m.answer(topic, "比较选择"); expect(!m.canUndoDraft, "新回答锁定撤销")
        m.answer(topic, ""); expect(m.canUndoDraft, "清空选项允许撤销")
        m.undoStar()
        expect(m.assembled == first && m.draftID == id && m.starUndo == nil && m.canAdopt, "恢复预算和草稿身份")
        m.text = ""
        expect(m.hasResult && m.resultWasEdited && !m.canAdopt, "清空后仍可编辑")
        m.text = "请比较 8000 元预算内的电脑。"
        expect(m.resultWasEdited && !m.canAdopt, "修改结果后不自动采用")
        m.showResult(
            .init(text: "请对比 8000 元预算内的电脑。", warnings: [], decision: "初稿"), raw: m.text, source: .result)
        expect(m.reviewSource && !m.canAdopt, "从手改稿继续调整不可覆盖初始条件")
        let derived = m.text
        m.showResult(safe, raw: first, source: .original)
        expect(!m.reviewSource && m.canAdopt, "用原稿重新生成后解除手改标记")
        m.restoreVersion(m.log.first { $0.text == derived }!.id)
        expect(m.reviewSource && !m.canAdopt, "核对状态随版本保留")
        m.showResult(
            .init(text: safe.text, warnings: ["核对价格"], decision: "初稿待核对"), raw: first, source: .draft)
        m.notice = "已复制到剪贴板"
        expect(!m.canAdopt && m.resultNote.contains("核对价格"), "操作提示不吞风险")
        m.showResult(safe, raw: m.text, source: .result)
        expect(!m.canAdopt && m.reviewSource, "从有提醒的结果继续修改")
        m.showResult(safe, raw: first, source: .draft)
        m.direction = "发给小林"
        m.draft = "整理笔记。"
        expect(
            !m.assembled.contains("小林") && !m.assembled.contains("4200") && !m.resultIsCurrent, "跨稿清理方向和补充")
        m.draft = draft; m.answer(budget, "4200 元")
        expect(!m.canAdopt, "同字新稿不能沿用旧授权")
        m.reset(draft); expect(!m.needsReplacement(draft, result: ""), "同稿无附加信息")
        m.answer(budget, "4200 元")
        expect(m.needsReplacement(draft, result: ""), "同稿有回答不能直接替换")
        m.reset(draft, result: safe.text)
        m.attachHeldNote("请核对来源")
        m.notice = "已复制到剪贴板"
        expect(m.resultNote == "请核对来源", "暂存结果的原因与操作提示分开")
        expect(!m.canAdopt && !m.resultWasEdited, "已存版本无模型核对信息")
        m.text += "更多"
        expect(m.resultWasEdited, "手改已存版本")
        m.clearTemporaryRecords()
        expect(
            m.outcome == nil && m.log.isEmpty && !m.canUndoChange && m.resultNote.isEmpty && !m.canAdopt,
            "清除临时版本")
    }
    static func verifySummary(_ m: StudioModel) {
        let before = "保留第一段。\n保留第二段。", after = before + "\n新增甲。\n新增乙。"
        m.reset(before)
        m.showResult(.init(text: after, warnings: [], decision: "初稿"), raw: before, source: .draft)
        let diff = Changes.review(before, after)
        let id = m.resultID
        expect(diff.edits.count == 2, "独立两段")
        m.restoreChange(diff.edits[0], review: diff, id: id)
        expect(
            m.draft == before && m.text == before + "\n新增乙。" && m.canUndoChange && m.resultWasEdited, "只撤一处")
        m.restoreChange(diff.edits[1], review: diff, id: id)
        expect(m.text.hasSuffix("新增乙。"), "过期按钮不覆盖")
        m.undoChange()
        expect(!m.canUndoChange && m.text == after && !m.resultWasEdited, "恢复改动")
        m.restoreChange(diff.edits[1], review: diff, id: id)
        m.text += "手工补充"
        m.undoChange()
        expect(m.text.hasSuffix("手工补充") && !m.canUndoChange, "不撤销手工编辑")
        m.reset(before, result: after); m.restoreChange(diff.edits[0], review: diff, id: id)
        expect(m.text == after && !m.canUndoChange, "跨稿不还原")
        let many = String(repeating: "\n一", count: 300)
        m.reset("甲", result: "甲" + many)
        let grouped = Changes.review(m.base, m.text)
        if let edit = grouped.edits.first(where: \.isCoarse) {
            m.restoreChange(edit, review: grouped, id: m.resultID)
            expect(!m.canUndoChange && m.text == "甲" + many, "合并区段不得一键覆盖")
        } else {
            expect(false, "应出现合并区段")
        }
    }
    static func layout(_ owner: QingGai) throws {
        let m = owner.studio
        let path = URL(fileURLWithPath: CommandLine.arguments[1])
        let output = EditOutcome(text: response, warnings: [], decision: "初稿")
        let size = CGSize(width: 850, height: 655), small = CGSize(width: 705, height: 510)
        func paint<V: View>(_ name: String, _ body: V, _ size: CGSize, dark: Bool = false) throws {
            let rect = CGRect(origin: .zero, size: size)
            let window = NSWindow(
                contentRect: rect, styleMask: [.titled, .closable, .resizable],
                backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let host = NSHostingView(rootView: body)
            window.contentView = host; host.frame = rect; host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.30))
            guard let bitmap = host.bitmapImageRepForCachingDisplay(in: rect) else {
                throw Problem("无法渲染 " + name)
            }
            host.cacheDisplay(in: rect, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])!.write(
                to: path.appendingPathComponent(name + ".png"))
            expect(host.bounds.size == size, "窗口尺寸 " + name)
            var overflow: [String] = []
            func inspect(_ view: NSView) {
                if let sc = view as? NSScrollView, let doc = sc.documentView, sc.bounds.width > 250,
                    doc.bounds.width > sc.contentView.bounds.width + 1
                {
                    overflow.append("\(doc.bounds.width)>\(sc.contentView.bounds.width)")
                }
                view.subviews.forEach { inspect($0) }
            }
            inspect(host)
            expect(overflow.isEmpty, "横向溢出 " + name + " " + overflow.joined(separator: ","))
            print("VIEW", name, host.fittingSize)
            window.contentView = nil
        }
        m.reset(); m.mode = .standard; m.speed = .smart; m.target = "通用"
        try paint("empty", StudioView(owner), size)
        m.reset(sample)
        m.showResult(output, raw: sample, source: .draft)
        try paint("ready", StudioView(owner), size)
        try paint("compact", StudioView(owner), small, dark: true)
        m.adoptResult(m.resultID)
        try paint("adopted", StudioView(owner), small)
        m.undoStar()
        m.reset("请按原计划安排两天行程，保留午休。\n预算 600 元。")
        m.showResult(
            .init(
                text: "请按原计划安排三天行程，保留午休。\n预算 900 元。",
                warnings: ["请检查原有条件　两天、600 元", "请确认新增条件　三天、900 元"], decision: "初稿待核对"),
            raw: m.draft, source: .draft)
        try paint("warning", StudioView(owner), size)
        m.display = 2
        try paint("changes", StudioView(owner), size, dark: true)
        let review = Changes.review(m.base, m.text)
        m.restoreChange(review.edits[0], review: review, id: m.resultID)
        try paint("undo", StudioView(owner), small)
        m.draft = "另一项任务。"; m.display = 0
        try paint("stale", StudioView(owner), small, dark: true)
        m.reset(draft); m.answer("最主要的用途？", "日常使用"); m.answer(budget, "4200 元")
        m.showResult(
            .init(text: "请比较预算 4200 元以内、适合日常使用的电脑。", warnings: [], decision: "初稿"),
            raw: m.assembled, source: .draft)
        m.direction = "更自然"
        try paint("answers", StudioView(owner), small)
        m.reset(sample, result: response)
        m.link = .init(pid: 5, bundle: "com.openai.codex", source: sample)
        try paint("selection", StudioView(owner), small, dark: true)
        m.reset(sample, history: context)
        m.library.loadFixture(LocalLibrary(preferences: ["按原稿顺序整理"]))
        m.prepare(preview: true)
        guard let packet = m.pending else { throw Problem(m.notice) }
        let preview = DeliveryOverview(packet, selection: false)
        try paint(
            "preview",
            PayloadSheet(
                text: m.previewText, overview: preview, dismiss: {}, accept: {},
                excludeHistory: {}), CGSize(width: 610, height: 460))
        let full = PayloadSheet(
            text: m.previewText, overview: preview, dismiss: {}, accept: {}, excludeHistory: {}, full: true)
        try paint("full", full, CGSize(width: 610, height: 460), dark: true)
        m.cancelPreview()
        m.reset(sample)
        m.link = .init(pid: 5, bundle: "com.openai.codex", source: sample)
        m.prepare(preview: true)
        guard let linked = m.pending else { throw Problem(m.notice) }
        try paint(
            "return",
            PayloadSheet(
                text: m.previewText, overview: .init(linked, selection: true),
                dismiss: {}, accept: {}, returnAction: {}), CGSize(width: 610, height: 460))
        m.cancelPreview()
        let rows = [
            SavedText(text: response, draft: sample, kind: "手动保存"),
            SavedText(text: "请比较 4200 元预算内适合日常使用的电脑。", draft: draft, kind: "访谈"),
        ]
        m.reset(tab: 3); m.library.loadFixture(.init(history: rows))
        try paint("records", StudioView(owner), size)
        try paint("records-small", StudioView(owner), small, dark: true)
        m.reset(tab: 5)
        try paint("models-small", StudioView(owner), small)
        m.reset(tab: 2)
        try paint("project-small", StudioView(owner), small)
    }
}
