import AppKit
import SwiftUI
import CryptoKit
@main @MainActor enum StudioChecks {
    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let defaults = UserDefaults.standard
        let saved = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        defer { defaults.setVolatileDomain(saved, forName: UserDefaults.argumentDomain) }
        defaults.setVolatileDomain(
            ["v4.route.backup": ModelService.legacy.id.uuidString], forName: UserDefaults.argumentDomain)
        let owner = QingGai(), m = owner.studio
        let rect = CGRect(x: 0, y: 0, width: 850, height: 655)
        let window = NSWindow(
            contentRect: rect, styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        let sample = "我想去杭州玩两天，想多散步，别太赶。"
        let output = "请帮我规划两天的杭州行程。以步行游览为主，留出休息时间。\n请按片区安排每天的游览顺序，标明相邻地点之间的大致交通时间。"
        let path = URL(fileURLWithPath: CommandLine.arguments[1])
        for (key, page) in [
            ("studio", 0), ("compare", 0), ("summary", 0), ("questions", 1), ("memory", 2), ("history", 3),
            ("bench", 5), ("selection", 0), ("direct", 0),
        ] {
            m.reset(sample, result: output, tab: page)
            precondition(m.link == nil)
            if key == "selection" {
                m.link = SelectionLink(pid: 5, bundle: "com.openai.codex", source: sample)
            }
            m.display = key == "compare" ? 1 : key == "summary" ? 2 : 0
            if key == "direct" {
                m.reset(sample)
                let edit = EditOutcome(text: output, warnings: ["字数变化"], decision: "示例")
                m.showResult(edit, raw: sample, source: .draft)
                precondition(m.fillDraft(edit, original: sample, id: m.scope, focused: true, review: false, preview: false))
                precondition(m.canUndoDraft && !m.showsResult)
            }
            let host = NSHostingView(rootView: StudioView(owner))
            window.contentView = host
            window.appearance = NSAppearance(named: page == 1 || key == "summary" ? .darkAqua : .aqua)
            host.frame = rect; host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.14))
            guard let bitmap = host.bitmapImageRepForCachingDisplay(in: rect) else { fatalError("render") }
            host.cacheDisplay(in: rect, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])!.write(
                to: path.appendingPathComponent(key + ".png"))
            precondition(
                host.bounds.size == rect.size && host.fittingSize.height >= 510, "bad viewport " + key)
            // The scroll view intentionally reports the full document as its ideal size.
            func checkScroll(_ v: NSView) {
                if let sc = v as? NSScrollView, let document = sc.documentView, sc.bounds.width > 500 {
                    precondition(
                        document.bounds.width <= sc.contentView.bounds.width + 1, "horizontal overflow " + key
                    )
                }
                v.subviews.forEach { checkScroll($0) }
            }
            checkScroll(host)
            print("PASS", key, host.fittingSize)
            window.contentView = nil
        }
        // The following model fixtures have no active editor. A hosted view may
        // survive NSWindow teardown until the next AppKit run loop turn.
        m.draftEditor = nil
        m.reset(sample)
        m.link = SelectionLink(pid: 5, bundle: "com.openai.codex", source: sample)
        m.references = History(turns: [.init(user: "隐藏问题", assistant: "隐藏回答")], label: "测试")
        m.prepare(preview: true, override: .legacy)
        precondition(m.policy.isolated && m.pending?.history.count == 0 && m.pending?.guide.preferences == false)
        precondition(m.viewPreview && !m.previewText.contains("隐藏问题") && !m.previewText.contains("隐藏回答"))
        m.reset(sample)
        precondition(m.pending == nil && m.link == nil && !m.viewPreview)
        print("PASS 选区强制隔离及重置")
        let id = m.scope
        func fill(_ output: String, warning: Bool = false, focused: Bool = true, review: Bool = false,
                  preview: Bool = false) -> Bool {
            m.fillDraft(EditOutcome(text: output, warnings: warning ? ["核对"] : [], decision: "测试"),
                original: sample, id: id, focused: focused, review: review, preview: preview)
        }
        precondition(!fill(sample) && !fill("", warning: true) && !fill(output, focused: false))
        precondition(!fill(output, review: true) && !fill(output, preview: true))
        precondition(fill(output, warning: true) && m.draft == output && !fill("重复点击"))
        precondition(m.starUndo?.matches(id, draft: output, now: Date().addingTimeInterval(601)) == false)
        m.undoStar()
        precondition(m.draft == sample && m.starUndo == nil)
        precondition(fill(output))
        m.draft = "用户后来输入的内容"
        m.undoStar()
        precondition(m.draft == "用户后来输入的内容")
        m.reset(sample)
        precondition(!fill(output) && m.starUndo == nil)
        print("PASS 有文字提示仍回填，支持撤销，过期、改稿、失焦、换稿时停止")
        m.answers["目标"] = "手动录入"
        m.changeProject(nil)
        precondition(
            m.answers.isEmpty && m.text.isEmpty && m.references.turns.isEmpty && m.draft.isEmpty
                && m.original.isEmpty && m.previewText.isEmpty && m.pending == nil)
        let key = SymmetricKey(size: .bits256)
        var book = LocalLibrary()
        book.books = [Notebook(title: "演示项目", note: sample)]
        book.history = [SavedText(text: output, draft: sample, kind: "自动", expires: Date.distantPast)]
        let bytes = try SafeFile.seal(book, key: key)
        var read = try SafeFile.unseal(bytes, key: key); read.purge()
        precondition(read.books.first?.note == sample && read.history.isEmpty)
        let delivery = try Delivery("演示", speed: .quick, style: .smart, service: .legacy)
        let a = try LocalCache.digest(delivery, scope: "1"), b = try LocalCache.digest(delivery, scope: "2")
        var cache = LocalCache(
            item: .init(key: a, edit: .init(text: sample, warnings: [], decision: "模拟"), date: Date()))
        precondition(
            cache.get(a)?.text == sample && cache.get(b) == nil
                && cache.get(a, at: Date().addingTimeInterval(601)) == nil)
        print("PASS 本机资料加密回读、期限清除、项目隔离与缓存过期")
        m.reset("当前草稿🌙", result: "当前结果🌙")
        m.log = ["旧稿二", "旧稿一"].map { StudioVersion(text: $0, base: "旧稿", original: "旧稿", note: "") }
        m.original = "旧稿一"; m.base = "旧稿二"
        m.starUndo = DraftUndo(scope: m.scope, before: "旧稿一", after: m.draft)
        let entry = SavedText(text: "主动保存的内容", draft: "手动原稿", kind: "手动")
        let stored = LocalLibrary(
            books: [Notebook(title: "测试项目", note: "项目要求", saves: [entry])],
            preferences: ["模拟偏好"], history: [entry])
        m.library.loadFixture(stored)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let snapshot = try encoder.encode(m.library.data)
        let revision = Revision(before: "旧聊天", after: "修订", at: Date(), style: .smart, speed: .smart)
        owner.versions.add(revision); owner.stack = [revision.id]
        owner.pending = (nil, revision, ["核对"]); owner.retryValue = sample
        owner.background = HeldResult(before: sample, after: output, reason: "切换")
        m.cache.item = .init(key: a, edit: .init(text: output, warnings: [], decision: "模拟"), date: Date())
        owner.cached = m.cache
        m.working = true
        precondition(!owner.clearTemporaryRecords() && owner.previous != nil && m.log.count == 2)
        m.working = false
        precondition(owner.clearTemporaryRecords() && owner.previous == nil && owner.versions.items.isEmpty)
        precondition(owner.pending == nil && owner.retryValue == nil && owner.background == nil)
        precondition(owner.cached.item == nil && m.cache.item == nil && m.log.isEmpty && m.starUndo == nil)
        m.page = 1; m.page = 0; m.undoStar()
        let after = try encoder.encode(m.library.data)
        precondition(m.draft == "当前草稿🌙" && m.text == "当前结果🌙" && m.original == m.draft && m.base == m.draft)
        precondition(snapshot == after && m.log.isEmpty)
        print("PASS 清除临时记录，忙时拒绝，保留当前稿件及已保存资料")
        var sampleA = ModelSample(name: "甲"), sampleB = ModelSample(name: "乙")
        for value in [sample, output] {
            sampleA.add(.init(text: value, warnings: [], decision: "模拟"), original: sample, seconds: 1)
            sampleB.add(.init(text: "专名被替换", warnings: [], decision: "模拟"), original: sample, seconds: 1)
        }
        precondition(sampleA.changed == 1 && sampleA.unchanged == 1 && sampleB.changed == 2)
        precondition(
            ModelSample.summary([sampleA, sampleB]).isEmpty && ModelSample.summary([sampleA]).isEmpty)
        sampleA.add(.init(text: output, warnings: ["核对"], decision: "模拟"), original: sample, seconds: 2)
        sampleB.add(.init(text: output, warnings: [], decision: "模拟"), original: sample, seconds: 1)
        precondition(ModelSample.summary([sampleA, sampleB]).contains("较快　乙"))
        sampleA.add(nil, original: sample, seconds: 42); sampleB.add(nil, original: sample, seconds: 1)
        precondition(
            sampleA.total == 4 && sampleA.failed == 1 && sampleA.flagged == 1 && sampleA.average == 11.5)
        precondition(ModelSample.summary([sampleA, sampleB]).isEmpty)
        print("PASS 模型评测分类、耗时、并列、错误与超时均不推荐模型")
        for text in ["请解释 PPT 是什么意思。", "检查报价，不代表我是买方。"] {
            m.reset(text); m.speed = .smart; m.prepare(override: .legacy)
            precondition(m.viewPreview && m.pending != nil)
        }
        m.reset("帮我买一台电脑。"); m.speed = .smart; m.prepare(override: .legacy)
        precondition(m.page == 0 && m.viewPreview && m.pending != nil)
        m.cancelPreview()
        m.prepare(override: .legacy, star: { _ in fatalError("应停在预览") })
        precondition(m.viewPreview && m.starPreview && m.page == 0 && m.answers.isEmpty)
        m.cancelPreview(); m.page = 1
        precondition(m.questions.contains { $0.title == "可接受的价格范围？" })
        print("PASS 普通入口与星光不自动澄清，主动访谈仍可选预算")
    }
}
