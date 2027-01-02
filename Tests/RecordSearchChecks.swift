import AppKit
import SwiftUI

// Synthetic rows only. Never unlock, modify or save a LibraryStore in these tests.
@main @MainActor enum RecordSearchChecks {
    private struct Fixture: Decodable {
        struct Row: Decodable { let kind, draft, text: String }
        struct Query: Decodable { let q: String; let ids: [Int] }
        let records: [Row]
        let queries: [Query]
    }

    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let url = URL(fileURLWithPath: "Tests/RecordSearch.json")
        let fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
        precondition(fixture.records.count == 14 && fixture.queries.count == 31)
        let items = fixture.records.map { SavedText(text: $0.text, draft: $0.draft, kind: $0.kind) }
        func check(_ q: String, _ expected: [Int], kind: String? = nil) {
            let matches = RecordSearch.filter(items, query: q, kind: kind)
            precondition(matches.map(\.id) == expected.map { items[$0].id }, "unexpected results for \(q)")
        }
        for query in fixture.queries { check(query.q, query.ids) }
        check("星云 27", [1], kind: "润色结果")
        check("ＡＬｐｈａ", [6, 13], kind: "自动快照")
        check("润色 变更日志 响应", [1])
        check(" ", [0, 3, 7], kind: "手动保存")
        check("２７", [], kind: "润色")
        check("1，2，3", [])
        check("Ｃ＋＋", [])
        check("星云", [], kind: "不存在")
        let pair = SavedText(text: "乙", draft: "甲", kind: "原稿")
        precondition(RecordSearch.filter([pair], query: "甲乙").isEmpty)
        precondition(RecordSearch.filter([pair], query: "甲\u{A0}乙").count == 1)
        precondition(RecordSearch.filter([], query: " ").isEmpty)
        print("PASS 本机记录搜索 14 条虚构数据、31 组检索预期、类别与字面标点边界")
        indexedSearch(items)
        removal()
        opening()
        layout(items)
    }

    private static func indexedSearch(_ items: [SavedText]) {
        let library = LibraryStore(), index = RecordSearch.Index()
        let future = Date().addingTimeInterval(3600)
        let extra = SavedText(text: "Ａ９", draft: "过期前", kind: "临时", expires: future)
        let a = Notebook(title: "甲", saves: items + [extra])
        var sameID = items[0]; sameID.text = "另一个项目的记录"; sameID.draft = "另一个草稿"
        let b = Notebook(title: "乙", saves: [sameID])
        var local = LocalLibrary(books: [a, b], history: [sameID])
        library.loadFixture(local); library.selected = a.id
        let first = index.page(in: library)
        precondition(first.filter(query: "  ", kind: nil).count == items.count + 1 && first.prepared == 0)
        precondition(first.filter(query: "星云", kind: "手动保存").count == 1 && first.prepared == 3)
        let second = index.page(in: library)
        precondition(second.prepared == 3)
        precondition(second.filter(query: "ＡＰＩ", kind: nil).count == 2 && second.prepared == items.count + 1)
        local.books[1].note = "另一个项目发生变化"
        library.loadFixture(local)
        precondition(index.page(in: library).prepared == items.count + 1)
        local.books[0].saves[0].text = "新的 ＵＳＢ－Ｃ"
        library.loadFixture(local)
        let refreshed = index.page(in: library)
        precondition(refreshed.prepared == items.count)
        precondition(refreshed.filter(query: "usb-c", kind: nil).isEmpty)
        precondition(refreshed.filter(query: "ｕＳｂ－c", kind: nil).map(\.id) == [items[0].id])
        precondition(refreshed.filter(query: "林深", kind: nil).count == 2)
        let expired = index.page(in: library, at: future)
        precondition(expired.count == items.count && expired.deadlines.isEmpty)
        precondition(expired.filter(query: "过期前", kind: nil).isEmpty)
        library.selected = b.id
        let other = index.page(in: library)
        precondition(other.prepared == 0 && other.filter(query: "星云", kind: nil).isEmpty)
        precondition(other.filter(query: "另一个", kind: nil).count == 1)
        library.selected = UUID()
        precondition(index.page(in: library).count == 0)
        library.selected = nil
        precondition(index.page(in: library).count == 1)
        library.loadFixture(LocalLibrary())
        precondition(index.page(in: library).count == 0)

        let block = String(repeating: "中文 AｂＣ　１２３.４５ / 3,500。⚙️\n", count: 96)
        let mixed = (0..<48).map { SavedText(text: block + "末尾编号\($0)号", draft: "标题", kind: "多行") }
        library.loadFixture(LocalLibrary(history: mixed))
        let page = index.page(in: library)
        precondition(page.prepared == 0)
        let hit = page.filter(query: "ａｂＣ 123.45 末尾编号４７号", kind: nil)
        precondition(hit.map(\.id) == [mixed[47].id] && hit[0].text.utf8.elementsEqual(mixed[47].text.utf8))
        precondition(index.page(in: library).prepared == mixed.count)
        precondition(page.filter(query: "3，500", kind: nil).isEmpty)
        precondition(page.filter(query: "ＡBC 3,500", kind: "多行").count == mixed.count)
        index.clear()
        precondition(index.page(in: library).prepared == 0)
        print("PASS 按需折叠、查询复用、局部失效、跨项目隔离、自动到期和混合文字")
    }

    private static func removal() {
        let now = Date()
        let first = SavedText(text: "é", draft: "甲", kind: "访谈", expires: now.addingTimeInterval(30))
        let second = SavedText(text: "保留这条", draft: "甲", kind: "访谈")
        let a = Notebook(title: "项目甲", saves: [first, second])
        let b = Notebook(title: "项目乙", saves: [first])
        let original = LocalLibrary(books: [a, b], preferences: ["偏好"], history: [first])
        let select = RecordSelection(project: a.id, item: first)
        var db = original
        precondition(!select.remove(in: &db, selected: b.id, at: now))
        precondition(!select.remove(in: &db, selected: nil, at: now))
        precondition(!select.remove(in: &db, selected: a.id, at: first.expires!))
        precondition(db.books[0].saves.count == 2)
        precondition(select.remove(in: &db, selected: a.id, at: now))
        precondition(!select.remove(in: &db, selected: a.id, at: now))
        precondition(db.books[0].saves.map(\.id) == [second.id] && db.books[1].saves.map(\.id) == [first.id])
        precondition(db.history.count == 1 && db.preferences == ["偏好"])
        let unfiled = RecordSelection(project: nil, item: first)
        precondition(!unfiled.remove(in: &db, selected: a.id, at: now))
        precondition(unfiled.remove(in: &db, selected: nil, at: now))
        precondition(db.history.isEmpty && db.books[1].saves.count == 1)
        db = original; db.books[0].saves[0].text = "e\u{301}"
        precondition(!select.remove(in: &db, selected: a.id, at: now))
        db = original; db.books[0].saves[0].expires = nil
        precondition(!select.remove(in: &db, selected: a.id, at: now))
        db = original; db.books[0].saves.append(first)
        precondition(!select.remove(in: &db, selected: a.id, at: now))
        db = original; db.books.removeFirst()
        precondition(!select.remove(in: &db, selected: a.id, at: now))
        precondition(db.history.count == 1 && db.books[0].saves.count == 1)
        print("PASS 纯内存删除，跨项目同 ID 保留、过期和重复记录拒绝操作")
    }

    private static func opening() {
        let m = StudioModel(), library = m.library
        let item = SavedText(text: "结果", draft: "原稿", kind: "访谈")
        let expired = SavedText(text: "过期", draft: "原稿", kind: "访谈", expires: .distantPast)
        let loose = SavedText(text: "未归档", draft: "原稿", kind: "手动保存")
        let book = Notebook(title: "项目", saves: [item, expired])
        let data = LocalLibrary(books: [book], history: [loose, expired])
        library.loadFixture(data)
        let choice = RecordSelection(project: book.id, item: item)
        m.reset(tab: 3)
        precondition(RecordSearch.current(library).map(\.id) == [loose.id])
        library.selected = UUID()
        precondition(RecordSearch.current(library).isEmpty)
        library.selected = book.id
        precondition(RecordSearch.current(library).map(\.id) == [item.id])
        precondition(!RecordSelection(project: book.id, item: expired).valid(in: library))
        let empty = RecordOpen(choice, model: m)
        precondition(!empty.needsConfirmation)
        m.answers["谁使用"] = "同事"
        let interview = RecordOpen(choice, model: m)
        precondition(interview.needsConfirmation && !interview.open(in: m, confirmed: false))
        precondition(!empty.open(in: m, confirmed: false) && m.answers["谁使用"] == "同事")
        m.answers["谁使用"] = "自己"
        precondition(!interview.open(in: m, confirmed: true))
        m.reset("未保存", result: "改写", tab: 3); library.selected = book.id
        let request = RecordOpen(choice, model: m)
        precondition(request.needsConfirmation && !request.open(in: m, confirmed: false))
        m.working = true
        precondition(!request.open(in: m, confirmed: true))
        m.working = false; m.viewPreview = true
        precondition(!request.open(in: m, confirmed: true))
        m.viewPreview = false; library.selected = nil
        precondition(!request.open(in: m, confirmed: true))
        library.selected = book.id
        var changed = data; changed.books[0].saves[0].draft = "替代"
        library.loadFixture(changed)
        precondition(!request.open(in: m, confirmed: true))
        library.loadFixture(data); m.direction = "请精简"
        precondition(!request.open(in: m, confirmed: true) && m.draft == "未保存" && m.text == "改写")
        m.mode = .local
        let final = RecordOpen(choice, model: m)
        precondition(final.open(in: m, confirmed: true))
        precondition(m.draft == item.draft && m.text == item.text && m.page == 0)
        precondition(library.selected == book.id && m.mode == .local)
        precondition(!final.open(in: m, confirmed: true))
        m.reset(tab: 3); library.selected = book.id
        precondition(RecordOpen(choice, model: m).open(in: m, confirmed: false))
        print("PASS 打开前保护访谈、草稿、结果和调整要求，拒绝失效确认，保留项目与隐私模式")
    }

    private static func layout(_ items: [SavedText]) {
        let m = StudioModel()
        m.reset(tab: 3)
        let long = String(repeating: "ABC全角", count: 50)
        let large = SavedText(text: long, draft: long, kind: long)
        let book = Notebook(title: long, saves: [large] + items)
        m.library.loadFixture(LocalLibrary(books: [book])); m.library.selected = book.id
        for width: CGFloat in [478, 850] {
            let frame = CGRect(x: 0, y: 0, width: width, height: 540)
            let window = NSWindow(
                contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
            let host = NSHostingView(rootView: ScrollView { RecordBrowser(m: m, library: m.library) })
            window.contentView = host
            host.frame = frame; host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.06))
            var found = false
            func verify(_ view: NSView) {
                if let scroll = view as? NSScrollView, let doc = scroll.documentView,
                    scroll.bounds.width >= width - 2
                {
                    found = true
                    precondition(
                        doc.bounds.width <= scroll.contentView.bounds.width + 1, "horizontal overflow")
                    precondition(doc.bounds.height > 540, "missing records")
                }
                view.subviews.forEach { verify($0) }
            }
            verify(host)
            precondition(found, "scroll view missing")
            window.contentView = nil
        }
        print("PASS 本机记录页 478 和 850 点窗口布局")
    }
}
