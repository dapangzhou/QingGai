import AppKit
import SwiftUI
import CryptoKit
@main @MainActor enum StudioChecks {
    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let owner = QingGai(), m = owner.studio
        let rect = CGRect(x: 0, y: 0, width: 850, height: 655)
        let window = NSWindow(
            contentRect: rect, styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        let sample = "我想去杭州玩两天，想多散步，别太赶。"
        let output = "请帮我规划两天的杭州行程。以步行游览为主，留出休息时间。\n请按片区安排每天的游览顺序，标明相邻地点之间的大致交通时间。"
        let path = URL(fileURLWithPath: CommandLine.arguments[1])
        for (key, page) in [
            ("studio", 0), ("compare", 0), ("summary", 0), ("questions", 1), ("memory", 2), ("history", 3),
            ("bench", 5), ("selection", 0), ("clarify", 0),
        ] {
            m.reset(sample, result: output, tab: page)
            precondition(m.link == nil)
            if key == "selection" {
                m.link = SelectionLink(pid: 5, bundle: "com.openai.codex", source: sample)
            }
            m.display = key == "compare" ? 1 : key == "summary" ? 2 : 0
            if key == "clarify" { m.reset("帮我选购一台电脑"); m.prepare(); precondition(m.quick.count == 2) }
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
        precondition(!fill(sample) && !fill(output, warning: true) && !fill(output, focused: false))
        precondition(!fill(output, review: true) && !fill(output, preview: true))
        precondition(fill(output) && m.draft == output && !fill("重复点击"))
        precondition(m.starUndo?.matches(id, draft: output, now: Date().addingTimeInterval(601)) == false)
        m.undoStar()
        precondition(m.draft == sample && m.starUndo == nil)
        precondition(fill(output))
        m.draft = "用户后来输入的内容"
        m.undoStar()
        precondition(m.draft == "用户后来输入的内容")
        m.reset(sample)
        precondition(!fill(output) && m.starUndo == nil)
        print("PASS 星光回填、撤销、过期、改稿、失焦、换稿与风险拦截")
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
    }
}
