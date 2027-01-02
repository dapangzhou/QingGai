import Combine
import SwiftUI

enum RecordSearch {
    // Width-insensitive punctuation would also match a different number separator.
    // Fold only Latin letters and digits, keeping punctuation and whitespace intact.
    private static func fold(_ value: String) -> String {
        if !value.utf8.contains(where: { (65...90).contains($0) || $0 == 0xEF }) { return value }
        var result = ""
        result.reserveCapacity(value.utf8.count)
        for scalar in value.unicodeScalars {
            var code = scalar.value
            switch code {
            case 0xFF10...0xFF19, 0xFF21...0xFF3A, 0xFF41...0xFF5A: code -= 0xFEE0
            default: break
            }
            if (65...90).contains(code) { code += 32 }
            result.unicodeScalars.append(Unicode.Scalar(code)!)
        }
        return result
    }

    // Keep originals for display. Fold a record only on its first non-empty search
    // in a matching category. Unchanged rows can share their buffer across updates.
    private final class Entry {
        let item: SavedText
        private(set) var fields: [String]?
        init(_ item: SavedText) { self.item = item }

        func matches(_ words: Set<String>) -> Bool {
            if words.isEmpty { return true }
            let searchable = fields ?? [item.kind, item.draft, item.text].map(RecordSearch.fold)
            fields = searchable
            return words.allSatisfy { word in searchable.contains { $0.contains(word) } }
        }
    }

    struct Page {
        private let entries: [Entry]
        let categories: [String]
        let deadlines: [Date]
        var count: Int { entries.count }
        #if QINGGAI_TEST
            var prepared: Int { entries.filter { $0.fields != nil }.count }
        #endif

        init(_ items: [SavedText], reusing previous: Page? = nil) {
            var old = [UUID: Entry]()
            if let previous {
                for entry in previous.entries { old[entry.item.id] = entry }
            }
            entries = items.map { item in
                if let entry = old[item.id],
                    entry.item.when == item.when, entry.item.expires == item.expires,
                    entry.item.kind.utf8.elementsEqual(item.kind.utf8),
                    entry.item.draft.utf8.elementsEqual(item.draft.utf8),
                    entry.item.text.utf8.elementsEqual(item.text.utf8)
                {
                    return entry
                }
                return Entry(item)
            }
            categories = Set(items.map(\.kind)).sorted()
            deadlines = items.compactMap(\.expires).sorted()
        }

        func filter(query: String, kind: String?) -> [SavedText] {
            let words = Set(RecordSearch.fold(query).split(whereSeparator: \.isWhitespace).map(String.init))
            return entries.compactMap { entry in
                guard kind == nil || entry.item.kind == kind, entry.matches(words) else { return nil }
                return entry.item
            }
        }
    }

    // View-local cache. Observe data mutations independently of keystrokes and UI state.
    // No library access besides the currently visible, unexpired items.
    @MainActor final class Index {
        private weak var source: LibraryStore?
        private var project: UUID?
        private var changes: AnyCancellable?
        private var currentPage: Page?
        private var dirty = false

        func clear() {
            changes = nil; currentPage = nil; source = nil; project = nil; dirty = false
        }

        func page(in library: LibraryStore, at now: Date = Date()) -> Page {
            if source !== library || project != library.selected {
                clear()
                source = library; project = library.selected
                changes = library.$data.dropFirst().sink { [weak self] _ in self?.dirty = true }
            }
            if let page = currentPage, !dirty, (page.deadlines.first ?? .distantFuture) > now {
                return page
            }
            let items = RecordSearch.current(library).filter { ($0.expires ?? .distantFuture) > now }
            let page = Page(items, reusing: currentPage)
            currentPage = page; dirty = false
            return page
        }
    }

    static func filter(_ items: [SavedText], query: String, kind: String? = nil) -> [SavedText] {
        Page(items).filter(query: query, kind: kind)
    }

    @MainActor static func current(_ library: LibraryStore) -> [SavedText] {
        // The library normally falls back to unfiled history when a project is missing.
        guard library.selected == library.book?.id else { return [] }
        return library.items
    }
}

// Resolve the same row twice, when it is selected and when the user confirms.
// The mutation works on LibraryStore.modify's copy and can be tested entirely in memory.
struct RecordSelection {
    let project: UUID?
    let item: SavedText

    private func index(in items: [SavedText], at now: Date) -> Int? {
        guard let i = items.firstIndex(where: { $0.id == item.id }),
            !items.dropFirst(i + 1).contains(where: { $0.id == item.id })
        else { return nil }
        let current = items[i]
        guard current.when == item.when, current.expires == item.expires,
            (current.expires ?? .distantFuture) > now,
            current.kind.utf8.elementsEqual(item.kind.utf8),
            current.draft.utf8.elementsEqual(item.draft.utf8),
            current.text.utf8.elementsEqual(item.text.utf8)
        else { return nil }
        return i
    }

    @MainActor func valid(in library: LibraryStore) -> Bool {
        project == library.selected && index(in: RecordSearch.current(library), at: Date()) != nil
    }

    func remove(in data: inout LocalLibrary, selected: UUID?, at now: Date = Date()) -> Bool {
        guard selected == project else { return false }
        if let project {
            guard let i = data.books.firstIndex(where: { $0.id == project }),
                !data.books.dropFirst(i + 1).contains(where: { $0.id == project }),
                let j = index(in: data.books[i].saves, at: now)
            else { return false }
            data.books[i].saves.remove(at: j)
        } else {
            guard let i = index(in: data.history, at: now) else { return false }
            data.history.remove(at: i)
        }
        return true
    }
}

@MainActor struct RecordOpen {
    let selection: RecordSelection
    let needsConfirmation: Bool
    private let scope, draftID: UUID
    private let text, direction: String
    private let answers: [String: String]
    private let step: Int
    private let versions: [UUID]

    init(_ selection: RecordSelection, model m: StudioModel) {
        self.selection = selection
        scope = m.scope; draftID = m.draftID; text = m.text; direction = m.direction
        answers = m.answers; step = m.step; versions = m.log.map(\.id)
        needsConfirmation =
            !m.draft.isEmpty || !text.isEmpty || !direction.isEmpty || !answers.isEmpty
            || step > 0 || !versions.isEmpty || !m.quick.isEmpty || m.starUndo != nil
            || m.link != nil || m.references.count > 0
    }

    func open(in m: StudioModel, confirmed: Bool) -> Bool {
        guard !m.working, !m.viewPreview, m.pending == nil, m.page == 3,
            m.scope == scope, m.draftID == draftID, m.step == step, m.answers == answers,
            m.direction.utf8.elementsEqual(direction.utf8), m.text.utf8.elementsEqual(text.utf8),
            m.log.map(\.id) == versions, selection.valid(in: m.library),
            confirmed || !RecordOpen(selection, model: m).needsConfirmation
        else { return false }
        let mode = m.mode
        m.openRecord(selection.item)
        m.mode = mode
        return true
    }
}

struct RecordBrowser: View {
    @ObservedObject var m: StudioModel
    @ObservedObject var library: LibraryStore
    @State private var index = RecordSearch.Index()
    @State private var query = ""
    @State private var kind: String?
    @State private var pending: Pending?
    init(m: StudioModel, library: LibraryStore) {
        self.m = m; self.library = library
    }

    private enum Pending: Identifiable {
        case open(RecordOpen)
        case delete(RecordSelection)
        var id: UUID {
            switch self {
            case .open(let request): return request.selection.item.id
            case .delete(let selection): return selection.item.id
            }
        }
    }

    var body: some View {
        let deadlines = index.page(in: library).deadlines
        TimelineView(.explicit([Date.distantPast] + deadlines)) { context in
            let now = max(Date(), context.date)
            content(index.page(in: library, at: now), project: library.selected)
        }
        .onDisappear { index.clear() }
        .onChange(of: library.selected) { _, _ in
            query = ""; kind = nil; pending = nil
        }
        .alert(item: $pending) { action in
            switch action {
            case .open(let request):
                return Alert(
                    title: Text("替换当前草稿和结果？"),
                    message: Text("打开记录会清空当前访谈、调整要求和临时版本，并断开原来的聊天选区。"),
                    primaryButton: .destructive(Text("替换并打开")) { open(request, confirmed: true) },
                    secondaryButton: .cancel(Text("取消")))
            case .delete(let selection):
                let row = selection.item
                return Alert(
                    title: Text("删除这条本机记录？"),
                    message: Text("\(row.kind) · \(row.when.formatted())\n删除后无法恢复，当前草稿会保留。"),
                    primaryButton: .destructive(Text("删除记录")) { delete(selection) },
                    secondaryButton: .cancel(Text("取消")))
            }
        }
    }

    private var unavailable: Bool {
        m.working || m.viewPreview || m.pending != nil || m.library !== library || m.page != 3
    }
    private func open(_ request: RecordOpen, confirmed: Bool) {
        guard !unavailable, request.open(in: m, confirmed: confirmed) else {
            m.notice = "记录或草稿已变化，请重新选择。"; return
        }
    }
    private func delete(_ selection: RecordSelection) {
        guard !unavailable, selection.valid(in: library) else {
            m.notice = "记录已变化或过期，未删除。"; return
        }
        var removed = false
        let saved = library.modify { data in
            removed = selection.remove(in: &data, selected: library.selected)
        }
        if saved { library.status = removed ? "已删除这条本机记录" : "记录已变化或过期，未删除。" }
    }

    private func content(_ items: RecordSearch.Page, project: UUID?) -> some View {
        let categories = items.categories
        let matches = items.filter(query: query, kind: kind)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(library.book?.title ?? (project == nil ? "未归入项目" : "项目不可用"), systemImage: "folder")
                    .font(.headline).lineLimit(1)
                Spacer()
                Text("\(matches.count) / \(items.count) 条").foregroundStyle(.secondary).monospacedDigit()
            }
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("搜索原稿、结果和类别", text: $query).textFieldStyle(.plain)
                }.padding(.horizontal, 10).frame(height: 28)
                    .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
                Picker("类别", selection: $kind) {
                    Text("全部类别").tag(String?.none)
                    ForEach(categories, id: \.self) { value in
                        Text(value.isEmpty ? "无类别" : value).tag(Optional(value))
                    }
                    if let kind, !categories.contains(kind) { Text(kind + "（空）").tag(Optional(kind)) }
                }.labelsHidden().frame(width: 108)
                Button("清空筛选") {
                    query = ""; kind = nil
                }.disabled(query.isEmpty && kind == nil)
            }
            Text("多个关键词用空格分开，原稿、结果和类别合起来需包含全部关键词。")
                .font(.caption).foregroundStyle(.secondary)
            if matches.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: items.count == 0 ? "tray" : "magnifyingglass").font(.title)
                    Text(items.count == 0 ? "这里还没有记录" : "没有匹配的记录").font(.headline)
                    Text(items.count == 0 ? "可在优化草稿或深度访谈中保存。" : "试试减少关键词或清空筛选。")
                        .font(.callout)
                }.foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 32)
            } else {
                LazyVStack(spacing: 12) {
                    ForEach(matches) { item in
                        let selection = RecordSelection(project: project, item: item)
                        RecordCard(
                            item: item,
                            open: {
                                guard !unavailable, selection.valid(in: library) else {
                                    m.notice = "记录已变化或过期，请重新选择。"; return
                                }
                                let request = RecordOpen(selection, model: m)
                                if request.needsConfirmation {
                                    pending = .open(request)
                                } else {
                                    open(request, confirmed: false)
                                }
                            }, delete: { pending = .delete(selection) }
                        )
                        .disabled(unavailable)
                    }
                }
            }
            if !library.status.isEmpty { Text(library.status).font(.caption).foregroundStyle(.secondary) }
        }
    }
}

private struct RecordCard: View {
    let item: SavedText
    let open, delete: () -> Void
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Text(item.kind.isEmpty ? "无类别" : item.kind).font(.callout.bold()).foregroundStyle(.indigo)
                    .lineLimit(1)
                Text(item.when.formatted(date: .numeric, time: .shortened))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 0)
                Button("打开", action: open)
                Button("删除…", role: .destructive, action: delete)
            }
            field("原稿", item.draft)
            field("结果", item.text)
            HStack {
                Button(expanded ? "收起" : "查看全文") { expanded.toggle() }.buttonStyle(.link)
                Spacer()
                if let date = item.expires {
                    Text("\(date.formatted(date: .numeric, time: .shortened)) 到期")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(12).background(Color.indigo.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
    }

    private func field(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title).font(.callout).foregroundStyle(.secondary).fixedSize()
            Text(verbatim: value.allSatisfy(\.isWhitespace) ? "（空）" : value)
                .lineLimit(expanded ? nil : 2).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
        }
    }
}
