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
            "v4.privacy": 0, "v4.routing": 0, "v4.preview": true, "v4.single": false, "v4.noClarify": false,
            "v4.route.review": reviewer.id.uuidString, "v4.route.backup": reviewer.id.uuidString,
            "disableProfile3": false, Profile.general.key: "句子尽量简短", "blockedTerms3": "",
            "noHistory": false, "historyScope": 3, "alwaysHistory": true, "v4.days": 0, "v4.learn": false,
            "v4.stream": false, "approach3": 0,
        ]
        configure()
        let owner = QingGai()
        try verifyPreview(owner.studio)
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
