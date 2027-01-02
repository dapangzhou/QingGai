import CryptoKit
import AppKit
import SwiftUI

struct GlassSurface: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) var opaque
    @AppStorage("mist.noGlass") var noGlass = false
    @ViewBuilder func body(content: Content) -> some View {
        if opaque || noGlass {
            content.background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 18))
        } else {
            #if compiler(>=6.2)
                if #available(macOS 26, *) {
                    content.background {
                        RoundedRectangle(cornerRadius: 18).fill(Color.indigo.opacity(0.07))
                            .glassEffect(.regular, in: .rect(cornerRadius: 18))
                    }
                } else {
                    content.background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18))
                }
            #else
                content.background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18))
            #endif
        }
    }
}
// Keep comparison text and warnings with their result. None of these snapshots are serialized.
struct StudioVersion: Identifiable {
    let id = UUID()
    let text: String
    let base: String
    let original: String
    let note: String
    var hasSource = true
    var limits: StudioLimits?
    var outcome: EditOutcome?
    var originID: UUID?
    var startingText: String?
    var reviewSource = false
}
struct StudioLimits {
    let draftID: UUID?
    var fragmentDraftID: UUID?
    let turns: TurnMask
    var retry: RetryScope

    init(_ packet: Delivery, draftID: UUID?) {
        self.draftID = draftID
        turns = packet.selectedTurns
        retry = RetryScope(packet.privacy, previous: nil)
        _ = retry.record(packet)
    }
    func history(_ supplied: History) throws -> History {
        guard !turns.selected.isEmpty, supplied.count > 0 else { return .empty("不附带上文") }
        return try turns.filter(supplied)
    }
}
@MainActor final class StudioModel: ObservableObject {
    enum Source { case draft, original, result }
    private var pendingSource = Source.draft
    private var pendingForce = false
    private(set) var pendingTarget: DraftTarget?
    weak var draftEditor: NSTextView?
    var selectionRevision = 0
    var focusRevision = 0
    #if QINGGAI_TEST
        // Offline fixtures cannot activate the app or take the user's keyboard focus.
        var simulateKeyWindow = false
    #endif
    var nextDraftSelection: NSRange?
    @Published var collapsedResult = false
    var showsResult: Bool { hasResult && !collapsedResult }
    @Published private(set) var resultNote = ""
    private(set) var outcome: EditOutcome?
    private var originID: UUID?
    private var startingText: String?
    private(set) var reviewSource = false
    var hasResult: Bool { startingText != nil || !text.isEmpty }
    var returningFromDraft: Bool { pendingSource == .draft }
    @Published private(set) var resultID = UUID()
    private var changeUndo: (before: String, after: String)?
    private func newResult(_ edit: EditOutcome?, origin: UUID?, start: String? = nil, review: Bool = false) {
        startingText = start ?? edit?.text ?? (text.isEmpty ? nil : text)
        collapsedResult = false
        reviewSource = review
        outcome = edit; originID = origin; changeUndo = nil; resultID = UUID()
    }
    private var limits: StudioLimits?
    // Normal edits create a new identity. A verified star undo restores the previous one.
    var draftID = UUID()
    @Published private(set) var hasSource = true
    @Published var page = 0 {
        didSet { if oldValue != page { focusRevision &+= 1 } }
    }
    @Published var expanded = true; @Published var step = 0;
    @Published var answers = [String: String]()
    @Published var draft = "" {
        didSet {
            guard !oldValue.utf8.elementsEqual(draft.utf8) else { return }
            draftID = UUID()
            if starUndo?.matches(scope, draft: draft) == false { starUndo = nil }
            let dropped = answers.values.contains { !TextPolicy.plain($0).isEmpty }
            step = 0; answers = [:]
            notice = ""
            if !direction.isEmpty {
                direction = ""
                notice = "草稿已更改，已清除上次的调整要求。"
            }
            if dropped { notice = "草稿已更改，已清除先前的补充和调整要求。" }
            if !hasResult { original = draft }
        }
    }
    @Published var text = "" {
        didSet {
            if let changeUndo, !changeUndo.after.utf8.elementsEqual(text.utf8) { self.changeUndo = nil }
        }
    }
    @Published var notice = ""
    @Published var direction = ""; @Published var partial = ""; @Published var display = 0
    @Published var viewPreview = false; @Published var previewText = ""
    @Published var working = false
    @Published var target = "通用"; @Published var speed = Speed.current
    private var referenceSettings = HistoryOptions.current
    @Published var references = History.empty("独立工作台") {
        didSet { referenceSettings = .current }
    }
    var allowedHistory: History {
        if policy.isolated { return .empty("完全隔离") }
        guard referenceSettings.enabled && referenceSettings == .current else { return .empty("上文设置已变化") }
        return references
    }
    @Published var mode = PrivacyLevel.current
    @Published var log = [StudioVersion]()
    @Published var base = ""
    @Published var started = Date()
    var job: Task<Void, Never>?
    var cache = LocalCache()
    var scope = UUID()
    var library = LibraryStore()
    @Published var link: SelectionLink?
    var sourceDocument: String?
    var pending: Delivery?
    @Published var integrationNotice = ""
    @Published var starUndo: DraftUndo?
    var starPreview = false
    var original = ""
    var questions: [Question] { Question.ask(draft, deep: true, answers: answers) }
    var policy: PrivacyPolicy { PrivacyPolicy(mode, project: library.book?.privacy, onlyDraft: link != nil) }
    var confirmedQuestions: [Question] {
        guard !answers.isEmpty else { return [] }
        return questions.filter { !TextPolicy.plain(answers[$0.title] ?? "").isEmpty }
    }
    var hasWork: Bool {
        !draft.isEmpty || !text.isEmpty || !answers.isEmpty || !direction.isEmpty || !log.isEmpty
            || step > 0 || starUndo != nil || link != nil || references.count > 0
    }
    func needsReplacement(_ seed: String, result: String) -> Bool {
        (!draft.isEmpty && !draft.utf8.elementsEqual(seed.utf8))
            || (!text.isEmpty && !text.utf8.elementsEqual(result.utf8))
            || !answers.isEmpty || !direction.isEmpty || !log.isEmpty || step > 0
            || starUndo != nil || link != nil || references.count > 0
            || outcome != nil || library.selected != nil
    }
    func importDraft(_ value: String?) {
        guard !working, !viewPreview, pending == nil, draft.isEmpty, answers.isEmpty,
            direction.isEmpty, link == nil
        else { return }
        guard let value, !TextPolicy.plain(value).isEmpty else { notice = "剪贴板里没有可粘贴的文字。"; return }
        draft = value
        notice = "已粘贴到草稿，尚未发送。"
    }
    func attachHeldNote(_ note: String) {
        guard !text.isEmpty, outcome == nil, !note.isEmpty else { return }
        resultNote = note
    }
    var resultIsCurrent: Bool {
        hasSource && sameDraft && original.utf8.elementsEqual(confirmedDraft.utf8)
    }
    // A fragment belongs to a draft for display, never for whole-draft adoption or retry.
    var currentFragment: Bool { hasSource && limits?.fragmentDraftID == draftID }
    var resultWasEdited: Bool {
        guard let startingText else { return false }
        return !startingText.utf8.elementsEqual(text.utf8)
    }
    var canUndoDraft: Bool {
        starUndo?.matches(scope, draft: draft) == true
            && starUndo?.projectID == library.selected
            && starUndo?.sameRequirements(answers, direction) == true
            && !viewPreview && pending == nil && !working && draftEditor?.hasMarkedText() != true
    }
    func answer(_ title: String, _ value: String) {
        guard !working, !viewPreview, pending == nil else { return }
        answers[title] = value.isEmpty ? nil : value
        if title == "这次最想得到什么？" {
            let relevant = Set(questions.map(\.title))
            answers = answers.filter { relevant.contains($0.key) }
        }
    }
    var isFilled: Bool {
        starUndo?.matches(scope, draft: draft) == true && starUndo?.resultID == resultID && !resultWasEdited
    }
    var canAdopt: Bool {
        guard let outcome, outcome.warnings.isEmpty, !working, !viewPreview, pending == nil,
            page == 0, link == nil, direction.isEmpty, !reviewSource, !resultWasEdited, resultIsCurrent,
            !UserDefaults.standard.bool(forKey: "review"),
            UserDefaults.standard.integer(forKey: "v4.write") != 3,
            !unchanged(outcome, source: .draft, raw: base),
            (try? TextPolicy.validate(text)) != nil,
            !Privacy.restricted(
                text,
                terms: library.book?.terms.components(separatedBy: .newlines).filter { !$0.isEmpty } ?? [])
        else { return false }
        return true
    }
    func adoptResult(_ id: UUID) {
        guard canAdopt, id == resultID, let outcome else {
            notice = "请核对当前草稿、补充要求和结果，原稿已保留。"; return
        }
        _ = fillDraft(outcome, original: draft, id: scope, focused: true, review: false, preview: false)
    }
    func restoreChange(_ edit: Changes.Edit, review: Changes.Review, id: UUID) {
        guard !working, !viewPreview, pending == nil, page == 0, hasSource, id == resultID,
            !edit.isCoarse, let value = review.reverting(edit, from: base, in: text),
            !TextPolicy.plain(value).isEmpty
        else {
            notice = "改动已变化、涉及合并区段或会清空结果，请在阅读页核对。"; return
        }
        changeUndo = (text, value); text = value
        notice = "已还原这一处，草稿未变。"
    }
    var canUndoChange: Bool { changeUndo != nil }
    func undoChange() {
        guard !working, !viewPreview, pending == nil, page == 0, let changeUndo,
            changeUndo.after.utf8.elementsEqual(text.utf8)
        else { return }
        self.changeUndo = nil; text = changeUndo.before; notice = "已撤销刚才的还原。"
    }
    private var confirmedDraft: String {
        guard !answers.isEmpty else { return draft }
        var s = draft
        let decisions = questions.compactMap { q -> String? in
            guard let a = answers[q.title], !TextPolicy.plain(a).isEmpty else { return nil }
            return q.title + " " + a
        }
        if !decisions.isEmpty { s += "\n已确认的补充要求\n" + decisions.joined(separator: "\n") }
        return s
    }
    private var sameDraft: Bool {
        if let originID { return originID == draftID }
        if let limits { return limits.draftID == draftID }
        return original.utf8.elementsEqual(draft.utf8)
    }
    var assembled: String { input(.draft) }
    private func sourceText(_ source: Source) -> String {
        switch source {
        case .draft: return confirmedDraft
        case .result: return text
        case .original: return sameDraft ? confirmedDraft : original
        }
    }
    private func input(_ source: Source) -> String {
        let start = sourceText(source)
        return direction.isEmpty ? start : start + "\n本次修改要求：" + direction
    }
    // A model may echo the whole request, omit the last adjustment, or return only
    // the editable draft. A selection has no appended interview or adjustment.
    func unchanged(_ edit: EditOutcome, source: Source, raw: String, fragment: Bool = false) -> Bool {
        if edit.keepsOriginal || TextPolicy.sameContent(raw, edit.text) { return true }
        if fragment { return false }
        if TextPolicy.sameContent(sourceText(source), edit.text) { return true }
        return (source == .draft || (source == .original && sameDraft))
            && TextPolicy.sameContent(draft, edit.text)
    }
    private func archiveCurrent() {
        guard hasResult && !text.isEmpty else { return }
        log.insert(
            StudioVersion(
                text: text, base: hasSource ? base : "", original: hasSource ? original : "",
                note: resultNote, hasSource: hasSource, limits: limits,
                outcome: outcome, originID: originID, startingText: startingText, reviewSource: reviewSource),
            at: 0)
        if log.count > 5 { log.removeLast() }
    }
    func restoreVersion(_ id: UUID) {
        guard !working, !viewPreview, pending == nil, let i = log.firstIndex(where: { $0.id == id }) else {
            return
        }
        let value = log.remove(at: i)
        archiveCurrent()
        text = value.text; base = value.base; original = value.original; resultNote = value.note
        hasSource = value.hasSource; limits = value.limits; display = 0
        newResult(
            value.outcome, origin: value.originID, start: value.startingText, review: value.reviewSource)
        let hadDirection = !direction.isEmpty
        direction = ""
        notice = value.note.isEmpty ? "已切换先前版本" : "先前版本 · " + value.note
        if hadDirection { notice += " · 已清除上版的调整要求" }
    }
    func showResult(
        _ edit: EditOutcome, raw: String, source: Source, packet: Delivery? = nil, cached: Bool = false,
        fragment: Bool = false
    ) {
        let needsCheck =
            source == .result && (reviewSource || resultWasEdited || outcome?.warnings.isEmpty != true)
        let current = source == .draft || (source == .original && sameDraft)
        let root = fragment ? raw : current ? confirmedDraft : (hasSource ? original : text)
        let sourceID: UUID? = fragment ? nil : current ? draftID : (originID ?? limits?.draftID)
        let fragmentID = fragment ? draftID : current ? nil : limits?.fragmentDraftID
        let message = ([edit.decision] + edit.warnings).joined(separator: " · ")
        if !text.utf8.elementsEqual(edit.text.utf8) || !base.utf8.elementsEqual(raw.utf8)
            || !original.utf8.elementsEqual(root.utf8) || originID != sourceID || resultNote != message
            || limits?.fragmentDraftID != fragmentID || reviewSource != needsCheck || resultWasEdited
        {
            archiveCurrent()
        }
        text = edit.text; base = raw; original = root; hasSource = true; display = 0
        limits = packet.map { StudioLimits($0, draftID: sourceID) }
        limits?.fragmentDraftID = fragmentID
        newResult(edit, origin: sourceID, review: needsCheck)
        resultNote = message
        notice = cached ? "已复用刚才的结果，未发起新请求。" : message
    }
    func reset(_ raw: String = "", result: String = "", tab: Int = 0, history: History = .empty("独立工作台")) {
        job?.cancel(); job = nil; working = false; scope = UUID(); cache.item = nil
        draft = raw; draftID = UUID(); original = raw; text = result; base = raw; page = tab; step = 0;
        direction = ""; log = []
        answers = [:]; references = history; notice = ""; partial = ""; sourceDocument = nil;
        link = nil
        pending = nil; pendingSource = .draft; starUndo = nil; starPreview = false
        pendingTarget = nil; nextDraftSelection = nil
        resultNote = ""; limits = nil; hasSource = true
        newResult(nil, origin: result.isEmpty ? nil : draftID)
        viewPreview = false; previewText = ""; mode = .current; library.selected = nil;
        library.suggestion = ""; display = 0
    }
    func clearTemporaryRecords() {
        log = []; starUndo = nil; cache.item = nil
        hasSource =
            text.isEmpty
            || (hasSource && base.utf8.elementsEqual(draft.utf8) && original.utf8.elementsEqual(draft.utf8))
        original = draft; base = draft; resultNote = ""; display = 0
        limits = nil; newResult(nil, origin: hasSource ? draftID : nil)
        cancelPreview()
        notice = "临时版本已清除，当前草稿和结果已保留。"
    }
    func changeProject(_ id: UUID?) {
        guard !working, !viewPreview, pending == nil else { return }
        let doc = sourceDocument
        reset(tab: page)
        sourceDocument = doc
        library.selected = id
        mode = PrivacyLevel.resolve(.current, project: library.book?.privacy)
    }
    func openRecord(_ item: SavedText) {
        let selected = library.selected
        reset(item.draft, result: item.text)
        library.selected = selected
        mode = PrivacyLevel.resolve(.current, project: library.book?.privacy)
    }
    func revise(original useOriginal: Bool) {
        guard !working, !viewPreview, !TextPolicy.plain(useOriginal ? original : text).isEmpty,
            !useOriginal || hasSource
        else { return }
        prepare(force: true, source: useOriginal ? .original : .result)
    }
    func prepare(
        force: Bool = false, preview: Bool = false, override: ModelService? = nil,
        source: Source = .draft, star: ((Delivery) -> Void)? = nil
    ) {
        guard !working, !viewPreview, pending == nil else { return }
        if source == .draft && TextPolicy.plain(draft).isEmpty { notice = "请先输入草稿。"; return }
        pendingSource = source
        pendingForce = source != .draft || override != nil || (force && star == nil)
        do {
            if references.count > 0 && (!referenceSettings.enabled || referenceSettings != .current) {
                references = .empty("上文设置已变化")
            }
            let prior = source == .draft ? nil : limits
            let capture = try source == .draft && page == 0 ? DraftTarget(self) : nil
            let fragment = capture?.fragment
            let projectTerms = library.book?.terms.components(separatedBy: .newlines).filter { !$0.isEmpty } ?? []
            try capture?.passage?.validateSource(draft, terms: projectTerms)
            let h = try fragment == nil ? (prior?.history(allowedHistory) ?? allowedHistory) : .empty("仅选区")
            let raw = try TextPolicy.validate(fragment ?? input(source))
            if !preview && !pendingForce && h.count == 0 && Guidance.local(raw) != nil {
                page = 0
                notice = "原稿已清楚，未调用模型。"
                return
            }
            let delivery = try Delivery(
                raw, history: h, speed: speed, style: Style.current,
                service: override ?? ServiceList.load().current, mode: mode, target: target,
                extra: library.details(library.book, mode),
                terms: projectTerms, forced: override != nil,
                projectPrivacy: library.book?.privacy, onlyDraft: link != nil || fragment != nil,
                retry: prior?.retry, route: override == nil ? .configured : .backup,
                projectID: library.book?.id)
            var previous = prior?.retry
            let changed = previous?.record(delivery) == true
            let differentInput =
                source != .draft
                && (prior == nil || !raw.utf8.elementsEqual(TextPolicy.plain(assembled).utf8))
            pendingTarget = capture
            starPreview = star != nil
            if preview || differentInput || (link != nil && star == nil)
                || override != nil || Disclosure.requiresConfirmation(delivery, changed: changed)
            {
                previewText = try delivery.preview(); pending = delivery
                viewPreview = true; return
            }
            pending = delivery
            if let star { star(delivery) } else { run(delivery) }
        } catch { cancelPreview(); notice = error.localizedDescription }
    }
    func validate(_ packet: Delivery, source: Source, raw: String, capture: DraftTarget? = nil) throws {
        let prior = source == .draft ? nil : limits
        let fragment = capture?.fragment
        let effective = PrivacyPolicy(
            mode, project: library.book?.privacy, onlyDraft: link != nil || fragment != nil,
            previous: prior?.retry.privacy)
        let h = try fragment == nil ? (prior?.history(allowedHistory) ?? allowedHistory) : .empty("仅选区")
        guard capture?.matches(self) != false, packet.privacy == effective, packet.speed == speed, packet.style == Style.current,
            packet.guide.target == target, packet.projectID == library.selected,
            (fragment ?? input(source)).utf8.elementsEqual(raw.utf8), packet.selectedTurns == TurnMask(h),
            packet.cap == 1 || !UserDefaults.standard.bool(forKey: "v4.single")
        else { throw Problem("发送范围或设置已变化，请重新预览") }
        try library.validate(packet, project: library.book)
        try capture?.passage?.validateSource(draft, terms: packet.blocked)
        try packet.validateSettings(reviewing: false)
    }
    func cancelPreview() {
        pending = nil; previewText = ""; pendingSource = .draft; pendingForce = false
        starPreview = false; viewPreview = false; pendingTarget = nil
    }
    func run(_ packet: Delivery, force: Bool? = nil, completion: ((EditOutcome) -> Void)? = nil) {
        guard !working, packet.confirmation == pending?.confirmation else { return }
        let source = pendingSource, fresh = pendingForce || force == true, capture = pendingTarget
        let fragment = capture?.fragment != nil
        // A direct replacement consumes the adjustment in draft.didSet, only after
        // fillDraft has saved it for undo. A generated result alone is insufficient.
        let clearOnResult = !fragment && !(starPreview && completion != nil)
        cancelPreview()
        let raw = capture?.fragment ?? input(source)
        func publish(_ edit: EditOutcome, cached: Bool = false) -> Bool {
            guard !unchanged(edit, source: source, raw: raw, fragment: fragment) else {
                notice = showsResult ? "原稿已保留，结果区仍是上一版。" : "原稿已保留。"
                return false
            }
            showResult(edit, raw: raw, source: source, packet: packet, cached: cached, fragment: fragment)
            return true
        }
        func finish(_ edit: EditOutcome) {
            completion?(edit)
            if clearOnResult { direction = "" }
        }
        do {
            try validate(packet, source: source, raw: raw, capture: capture)
            guard
                try packet.envelope.restore(packet.envelope.body).utf16.elementsEqual(
                    TextPolicy.plain(raw).utf16)
            else {
                throw Problem("草稿已变化，请重新检查")
            }
            let key = try LocalCache.digest(packet, scope: scope.uuidString + "|" + raw)
            if !fresh, let cached = try cache.checked(key, for: packet) {
                page = 0
                if publish(cached, cached: true) { finish(cached) }
                return
            }
            Disclosure.remember(packet)
            let token = scope
            working = true; started = Date(); partial = ""; notice = "正在优化…"; page = 0
            let wantStream = UserDefaults.standard.bool(forKey: "v4.stream")
            let update: PartialText = { [weak self] part in if self?.scope == token { self?.partial = part } }
            job = Task { [self] in
                var finished: EditOutcome?
                defer {
                    if scope == token {
                        working = false; partial = ""; job = nil
                        if let finished, !Task.isCancelled { finish(finished) }
                    }
                }
                do {
                    let edit = try await Engine.edit(
                        raw, style: packet.style, history: packet.history, speed: packet.speed, record: true,
                        service: packet.main, delivery: packet, partial: wantStream ? update : nil,
                        beforeSend: { [weak self] in
                            guard let self, self.scope == token else { throw CancellationError() }
                            try self.validate(packet, source: source, raw: raw, capture: capture)
                        })
                    guard !Task.isCancelled, scope == token else { return }
                    try validate(packet, source: source, raw: raw, capture: capture)
                    guard publish(edit) else { return }
                    cache.item = LocalCache.Item(key: key, edit: edit, date: Date())
                    let days = UserDefaults.standard.integer(forKey: "v4.days")
                    if days > 0 && packet.mode == .standard && !packet.privacy.isolated {
                        library.save(raw, text, kind: "优化", days: days)
                    }
                    if packet.mode == .standard && !packet.privacy.isolated && library.selected == nil {
                        library.note(raw)
                    }
                    finished = edit
                } catch {
                    if scope == token { notice = Task.isCancelled ? "已取消，草稿保留" : error.localizedDescription }
                }
            }
        } catch { notice = error.localizedDescription }
    }
}
enum Disclosure {
    static func requiresConfirmation(_ packet: Delivery, changed: Bool = false) -> Bool {
        changed || !allowed(packet) || packet.privacy.enhanced || !packet.supplemental.isEmpty
            || UserDefaults.standard.bool(forKey: "v4.preview")
    }
    static func signature(_ p: Delivery) -> String {
        let identities = [p.main, p.review].map { service in
            [service.id.uuidString, (try? service.endpoint().absoluteString) ?? "", service.model].joined(
                separator: "|")
        }.joined(separator: "\n")
        return "v4.ack." + Data(SHA256.hash(data: Data(identities.utf8))).base64EncodedString()
    }
    static func allowed(_ p: Delivery) -> Bool { UserDefaults.standard.bool(forKey: signature(p)) }
    static func remember(_ p: Delivery) { UserDefaults.standard.set(true, forKey: signature(p)) }
}
struct QuestionCard: View {
    let q: Question
    @Binding var answer: String
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(q.title).font(.headline)
            if !q.options.isEmpty {
                ViewThatFits(in: .horizontal) {
                    HStack { choices }
                    VStack(alignment: .leading) { choices }
                }
            }
            TextField("写下你的想法，也可以留空", text: $answer, axis: .vertical).textFieldStyle(.roundedBorder)
                .lineLimit(1...5)
        }.padding(15).frame(maxWidth: .infinity, alignment: .leading).modifier(GlassSurface())
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.indigo.opacity(0.19)))
    }
    @ViewBuilder var choices: some View {
        ForEach(q.options, id: \.self) { opt in
            Button(opt) { answer = answer == opt ? "" : opt }.buttonStyle(.plain).padding(.horizontal, 11)
                .padding(.vertical, 6)
                .foregroundStyle(answer == opt ? Color.white : Color.primary)
                .background(answer == opt ? Color.indigo : Color.primary.opacity(0.07), in: Capsule())
        }
    }
}
struct StudioView: View {
    @ObservedObject var m: StudioModel
    @ObservedObject var library: LibraryStore
    let owner: QingGai
    @AppStorage("v4.stream") var streaming = false
    @AppStorage("review") var previewOnly = false
    @AppStorage("v4.write") var writeMode = 0
    @State var newBook = ""; @State var note = ""; @State var terms = ""; @State var preference = ""
    @State var privacy = -1
    @State var confirmNew = false
    @State var purge = false
    @State var confirmSwitch = false
    @State var nextProject: UUID?
    @State var confirmedOpen = false
    @State var intent: PreviewIntent?
    @State var editingDraft = false
    struct PreviewIntent {
        let packetID: UUID
        let returning, fill: Bool
        let clipboard: Int?
    }
    private var mayFill: Bool {
        !previewOnly && writeMode != 3
    }
    private var starTitle: String {
        mayFill ? "优化后直接替换草稿或选中文字，可撤销。" : "当前设置保留草稿，仅显示结果。"
    }
    private var draftEmpty: Bool { TextPolicy.plain(m.draft).isEmpty }
    func selectAction(_ p: Delivery, returning: Bool, fill: Bool = false) {
        guard m.viewPreview, m.pending?.confirmation == p.confirmation, intent == nil else { return }
        intent = PreviewIntent(
            packetID: p.confirmation, returning: returning, fill: fill,
            clipboard: returning ? NSPasteboard.general.changeCount : nil)
        m.viewPreview = false
    }
    func finishPreview() {
        defer { intent = nil }
        guard let intent else { if !m.viewPreview { m.cancelPreview() }; return }
        guard !m.viewPreview, let p = m.pending, p.confirmation == intent.packetID else { return }
        if intent.returning {
            guard owner.canOfferReturn, m.returningFromDraft,
                intent.clipboard == NSPasteboard.general.changeCount
            else {
                m.cancelPreview(); m.notice = "剪贴板或返回设置已变化，请重新预览。"; return
            }
            if m.starPreview { owner.runStar(p, returning: true) } else { owner.optimizeAndReturn(p) }
        } else if intent.fill && m.starPreview && mayFill {
            owner.runStar(p)
        } else {
            m.run(p)
        }
    }
    func switchTo(_ id: UUID?) {
        guard id != library.selected else { return }
        if !m.hasWork {
            m.changeProject(id)
        } else {
            nextProject = id; confirmSwitch = true
        }
    }
    init(_ owner: QingGai) { self.owner = owner; m = owner.studio; library = owner.studio.library }
    let pages = ["优化草稿", "深度访谈", "记忆与项目", "本机记录", "健康检查", "模型评测"]
    let symbols = ["sparkles", "text.bubble", "books.vertical", "clock", "stethoscope", "chart.bar.xaxis"]
    var body: some View {
        HStack(spacing: 0) {
            if m.expanded {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 10) {
                        Image(systemName: "sparkles").font(.title2.bold()).foregroundStyle(
                            LinearGradient(
                                colors: [.purple, .indigo, .cyan], startPoint: .topLeading,
                                endPoint: .bottomTrailing)
                        ).frame(width: 34, height: 34).background(.background, in: Circle())
                        Text("轻改").font(.title2.bold())
                        Text(QingGai.version).font(.caption).foregroundStyle(.secondary)
                    }.padding(.bottom, 18)
                    ForEach(pages.indices, id: \.self) { i in
                        Button {
                            m.page = i; if i == 2 || i == 3 { library.unlock() }
                        } label: {
                            Label(pages[i], systemImage: symbols[i]).frame(
                                maxWidth: .infinity, alignment: .leading
                            ).padding(10).contentShape(Rectangle())
                        }.buttonStyle(.plain).background(
                            m.page == i ? Color.indigo.opacity(0.15) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 10)
                        ).disabled(m.working)
                    }
                    Spacer()
                    if QingGai.candidate {
                        Button(owner.integrationTitle) { owner.toggleIntegration() }
                            .disabled(m.working)
                    }
                    Button("轻改设置…") { owner.settings() }.buttonStyle(.link)
                }.padding(16).frame(width: 166).background(.thinMaterial)
                Divider()
            }
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Button {
                        m.expanded.toggle(); m.page = 0
                    } label: {
                        Image(systemName: "sidebar.left")
                    }.help("切换轻量窗口和工作台").accessibilityLabel("切换侧边栏").disabled(m.working)
                    Text(pages[m.page]).font(.title2.bold()); Spacer()
                    if m.page < 2 {
                        Button(m.page == 1 ? "回到草稿" : "深度访谈") { m.page = m.page == 1 ? 0 : 1 }.disabled(
                            m.working)
                    }
                    if m.page < 2 {
                        Button("新建") {
                            if !m.hasWork {
                                m.reset(tab: m.page)
                            } else {
                                confirmNew = true
                            }
                        }.disabled(m.working).confirmationDialog("清空当前草稿与临时版本？", isPresented: $confirmNew) {
                            Button("新建草稿", role: .destructive) { m.reset(tab: m.page) }
                        }
                    }
                }
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            switch m.page {
                            case 1: interview
                            case 2: books
                            case 3: RecordBrowser(m: m, library: library)
                            case 4: HealthView(owner: owner)
                            case 5: LabView(store: owner.services)
                            default: editor
                            }
                        }.padding(3).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .onChange(of: m.page) { _, page in
                        if page < 2 { proxy.scrollTo("draft", anchor: .top) }
                    }
                    .onChange(of: m.resultID) { _, _ in
                        if m.page == 0 {
                            proxy.scrollTo(m.showsResult ? "result" : "draft", anchor: .top)
                        }
                    }
                    .onChange(of: m.partial.isEmpty) { _, empty in
                        if !empty && m.page == 0 { proxy.scrollTo("partial", anchor: .top) }
                    }
                    .onChange(of: m.collapsedResult) { _, closed in
                        if !closed && m.showsResult && m.page == 0 { proxy.scrollTo("result", anchor: .top) }
                    }
                    .onChange(of: m.starUndo?.after) { _, _ in proxy.scrollTo("draft", anchor: .top) }
                    .onChange(of: m.scope, initial: true) { _, _ in
                        if m.page == 0 && m.draft.isEmpty && !m.viewPreview && !m.working {
                            editingDraft = true
                        }
                    }
                }
                if !m.integrationNotice.isEmpty {
                    Text(m.integrationNotice).font(.callout).foregroundStyle(.secondary)
                }
                if !m.notice.isEmpty && (m.page != 0 || m.notice != m.resultNote) {
                    Text(m.notice).foregroundStyle(.secondary).font(.callout).textSelection(.enabled)
                        .lineLimit(4)
                }
                if m.page < 2 { actions }
            }.padding(20).frame(maxWidth: .infinity, maxHeight: .infinity).background(
                Color(nsColor: .textBackgroundColor))
        }.frame(minWidth: 705, minHeight: 510).background(Color(nsColor: .windowBackgroundColor)).tint(
            .indigo
        )
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { note in
            if let window = note.object as? NSWindow, window === owner.studioWindow {
                m.focusRevision &+= 1
            }
        }
        .confirmationDialog("切换项目会清空当前草稿、结果和访谈。", isPresented: $confirmSwitch) {
            Button("清空并切换", role: .destructive) { m.changeProject(nextProject) }
            Button("取消", role: .cancel) {}
        }
        .sheet(isPresented: $m.viewPreview, onDismiss: finishPreview) {
            if let p = m.pending {
                let fill = m.starPreview && mayFill
                PayloadSheet(
                    text: m.previewText, overview: DeliveryOverview(
                        p, selection: m.link != nil || m.pendingTarget?.fragment != nil),
                    dismiss: { m.viewPreview = false },
                    accept: { selectAction(p, returning: false, fill: fill) },
                    returnAction: owner.canOfferReturn && m.returningFromDraft && m.pendingTarget?.fragment == nil
                        ? { selectAction(p, returning: true) } : nil,
                    localStar: fill,
                    excludeHistory: p.history.count > 0
                        ? {
                            m.references = .empty("已排除"); m.viewPreview = false
                            m.notice = "已排除上文，请重新预览。"
                        } : nil)
            }
        }
        .onChange(of: library.selected, initial: true) { _, _ in loadProject() }
    }
    func loadProject() {
        note = library.book?.note ?? ""; terms = library.book?.terms ?? "";
        privacy = library.book?.privacy ?? -1
    }
    func answer(_ q: Question) -> Binding<String> {
        Binding(get: { m.answers[q.title] ?? "" }, set: { m.answer(q.title, $0) })
    }
    var actions: some View {
        HStack(spacing: 9) {
            if m.working {
                ProgressView().controlSize(.small)
                Text("正在优化").foregroundStyle(.secondary)
                Text(m.started, style: .timer).monospacedDigit()
                Spacer()
                Button("取消") { m.job?.cancel() }.keyboardShortcut(.cancelAction)
            } else {
                Button("预览发送内容") { m.prepare(preview: true) }.disabled(draftEmpty)
                Menu {
                    if m.page == 0 && m.hasResult {
                        Button(m.showsResult ? "收起结果" : "查看改动") {
                            if m.collapsedResult && m.hasSource { m.display = 1 }
                            m.collapsedResult.toggle()
                        }
                        Divider()
                    }
                    Button("配置模型服务…") { owner.configure() }
                    if let fallback = try? Delivery.choose(owner.services.list, nil, "backup") {
                        Button("用备用模型…") { m.prepare(force: true, preview: true, override: fallback) }
                            .disabled(draftEmpty)
                    }
                } label: {
                    Label("更多", systemImage: "ellipsis.circle")
                }
                .fixedSize().help("查看改动、配置服务或改用备用模型")
                Spacer(minLength: 5)
                Text("⌘↩").font(.callout).foregroundStyle(.secondary).accessibilityHidden(true)
                Button(m.page == 1 ? "生成当前提示词" : "优化草稿") {
                    if m.page == 1 { m.prepare() } else { owner.editorStar() }
                }.keyboardShortcut(.return, modifiers: .command).buttonStyle(.borderedProminent)
                    .disabled(draftEmpty).help(m.page == 1 ? "整理访谈回答并生成结果。" : starTitle)
            }
        }
    }

    var input: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Text("草稿").font(.headline)
                Text("\(m.draft.count) 字").font(.callout).foregroundStyle(.secondary)
                if m.draft.isEmpty && m.link == nil && m.answers.isEmpty && m.direction.isEmpty {
                    Button("粘贴") {
                        m.importDraft(NSPasteboard.general.string(forType: .string))
                        editingDraft = true
                    }.help("只在点击时读取剪贴板文字")
                }
                Spacer()
                if let undo = m.starUndo {
                    TimelineView(.explicit([Date.distantPast, undo.created.addingTimeInterval(600)])) {
                        tick in
                        if undo.matches(m.scope, draft: m.draft, now: max(Date(), tick.date)) {
                            Button("撤销") { m.undoStar() }.disabled(!m.canUndoDraft)
                                .help("10 分钟内，草稿和补充要求未改变时可撤销")
                        }
                    }
                }
                if m.page == 0 {
                    EditorStar(working: m.working, title: starTitle) { owner.editorStar() }
                        .frame(width: 48, height: 42)
                }
            }
            DraftEditor(model: m, focused: $editingDraft)
                .overlay(alignment: .topLeading) {
                    if m.draft.isEmpty {
                        Text("输入问题，或按 ⌘V 粘贴草稿…").foregroundStyle(.secondary).padding(.leading, 6)
                            .allowsHitTesting(false)
                    }
                }.frame(height: m.page == 0 && !m.showsResult ? 150 : 82)
                .padding(10).background(Color.primary.opacity(0.043), in: RoundedRectangle(cornerRadius: 12))
                .overlay(
                    RoundedRectangle(cornerRadius: 12).stroke(
                        editingDraft ? Color.indigo.opacity(0.54) : Color.primary.opacity(0.07)))
            HStack(spacing: 14) {
                Picker("模式", selection: $m.speed) {
                    ForEach([Speed.quick, .smart, .deep], id: \.rawValue) { Text($0.title).tag($0) }
                }.help("极速最多 1 次，智能和深度最多 2 次。单次请求设置优先。")
                Picker("目标", selection: $m.target) {
                    ForEach(["通用", "ChatGPT", "Codex"], id: \.self) { Text($0) }
                }.help("只调整提示词的使用环境。接收模型见发送预览。")
                Picker("隐私", selection: $m.mode) {
                    ForEach(PrivacyLevel.allCases, id: \.rawValue) { Text($0.name).tag($0) }
                }.help("仍遵循全局和项目中更严格的限制。")
            }
            HStack {
                Picker("项目", selection: Binding<UUID?>(get: { library.selected }, set: { switchTo($0) })) {
                    Text("无项目").tag(UUID?.none)
                    ForEach(library.data.books) { Text($0.title).tag(Optional($0.id)) }
                }.frame(width: 168, alignment: .leading)
                Spacer()
                Toggle("流式预览", isOn: $streaming).toggleStyle(.switch).controlSize(.small)
                    .help("生成过程中显示临时文字，完成后再核对。")
            }
            if m.link != nil { Text("选区优化 · 不带聊天上文、偏好或项目资料").font(.caption).foregroundStyle(.secondary) }
            if m.policy.level != m.mode { Text("本次遵循更严格的设置 · " + m.policy.level.name).font(.caption) }
            if m.references.count > 0 && !m.policy.isolated && m.allowedHistory.count == 0 {
                Text("上文设置已变化 · 本次不附带原有上文").font(.caption)
            } else if m.policy.isolated && m.references.count > 0 {
                Text("完全隔离 · 不发送已筛选的上文").font(.caption)
            } else if m.references.count > 0 {
                HStack {
                    Text("附带已筛选上文 \(m.references.count) 轮")
                    Button("排除") { m.references = .empty("已排除") }
                }
            }
            if m.page == 0 && !m.answers.isEmpty {
                let qs = m.confirmedQuestions
                if !qs.isEmpty {
                    DisclosureGroup("随草稿发送的补充要求 · \(qs.count) 项", isExpanded: $confirmedOpen) {
                        ForEach(qs) { q in
                            HStack(alignment: .firstTextBaseline) {
                                Text(q.title).font(.callout).foregroundStyle(.secondary)
                                Text(verbatim: m.answers[q.title] ?? "").textSelection(.enabled).lineLimit(3)
                                Spacer()
                                Button("编辑") {
                                    m.step = m.questions.firstIndex(of: q) ?? 0
                                    m.page = 1
                                }
                                Button("移除") { m.answer(q.title, "") }
                            }.padding(.vertical, 3)
                        }
                    }.padding(10).background(
                        Color.indigo.opacity(0.055), in: RoundedRectangle(cornerRadius: 10))
                }
            }
        }.disabled(m.working).id("draft")
    }
    @ViewBuilder var editor: some View {
        input
        if let link = m.link {
            HStack {
                Text("返回后核对选区，60 秒内手动按 ⌘V。").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("复制草稿并返回") { owner.copyAndReturn(m.draft) }
                    .disabled(m.working || m.draft == link.source || draftEmpty)
                if m.showsResult && !m.text.isEmpty && m.text != m.draft {
                    Button("复制改写并返回") { owner.copyAndReturn(m.text) }
                        .disabled(m.working || m.text == link.source || !m.resultIsCurrent)
                }
            }
        }
        if !m.partial.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                Text("生成中 · 尚未校验").font(.caption)
                Text(verbatim: m.partial).foregroundStyle(.secondary)
            }.id("partial")
        }
        if m.showsResult {
            Divider()
            StudioResult(m: m, library: library).id("result")
        } else if !m.hasResult && !m.working && m.link == nil {
            Text(starTitle).font(.callout).foregroundStyle(.secondary)
        }
        if !library.suggestion.isEmpty {
            HStack {
                Text("记住「" + library.suggestion + "」？")
                Button("记住") {
                    if library.modify({ $0.preferences.append(library.suggestion) }) {
                        library.suggestion = ""
                    }
                }
                Button("忽略") { library.suggestion = "" }
            }
        }
    }
    @ViewBuilder var interview: some View {
        input
        let qs = m.questions
        let idx = min(m.step, qs.count - 1)
        Text(
            "第 \(idx+1) / \(qs.count) 项   ·   已确认 \(m.confirmedQuestions.count) 项"
        ).font(.callout).foregroundStyle(.secondary)
        ProgressView(value: Double(idx + 1) / Double(qs.count)).tint(.indigo)
        QuestionCard(q: qs[idx], answer: answer(qs[idx]))
        HStack {
            Button("上一步") { m.step = max(0, idx - 1) }.disabled(idx == 0)
            Button("跳过") {
                m.answer(qs[idx].title, ""); m.step = min(idx + 1, qs.count - 1)
            }
            Button("保存访谈") {
                library.save(m.draft, m.assembled, kind: "访谈"); m.notice = library.status
            }.disabled(draftEmpty)
            Spacer()
            Button(idx + 1 == qs.count ? "整理需求" : "下一步") {
                if idx + 1 == qs.count { m.prepare() } else { m.step = idx + 1 }
            }
        }
        ForEach(qs.indices, id: \.self) { i in
            if let value = m.answers[qs[i].title], !TextPolicy.plain(value).isEmpty {
                Button(qs[i].title + "　" + value) { m.step = i }.buttonStyle(.link)
            }
        }
    }
    @ViewBuilder var books: some View {
        Text("项目分开保存。只有手动选择或本次明确绑定的项目才会使用。").foregroundStyle(.secondary)
        HStack {
            TextField("新项目名称", text: $newBook)
            Button("建立项目") {
                let b = Notebook(title: newBook)
                if library.modify({ $0.books.append(b) }) { switchTo(b.id); newBook = "" }
            }.disabled(TextPolicy.plain(newBook).isEmpty || newBook.count > 40 || Privacy.secret(newBook))
        }
        Picker("当前项目", selection: Binding<UUID?>(get: { library.selected }, set: { switchTo($0) })) {
            Text("无项目").tag(UUID?.none); ForEach(library.data.books) { Text($0.title).tag(Optional($0.id)) }
        }
        if let id = library.selected {
            TextField("项目要求（随优化发送）", text: $note, axis: .vertical).lineLimit(2...6)
            TextField("保护词，每行一项，命中后阻止请求", text: $terms, axis: .vertical).lineLimit(2...5)
            Picker("项目隐私", selection: $privacy) {
                Text("跟随全局").tag(-1);
                ForEach(PrivacyLevel.allCases, id: \.rawValue) { Text($0.name).tag($0.rawValue) }
            }
            HStack {
                Button("保存") {
                    guard !Privacy.secret(note + terms), !Privacy.restricted(note) else {
                        m.notice = "请移除敏感信息"; return
                    }
                    if library.modify({ d in
                        if let i = d.books.firstIndex(where: { $0.id == id }) {
                            d.books[i].note = note; d.books[i].terms = terms; d.books[i].privacy = privacy
                        }
                    }) {
                        m.mode = PrivacyLevel.resolve(.current, project: privacy)
                    }
                }
                if let doc = m.sourceDocument {
                    Button("绑定到本次对话") {
                        library.bind(doc); m.notice = "仅在当前进程内按会话匹配"
                    }
                }
                Spacer(); Button("删除项目…", role: .destructive) { purge = true }
            }.confirmationDialog("删除此项目及其本机记录？", isPresented: $purge) {
                Button("删除项目", role: .destructive) {
                    if library.modify({ $0.books.removeAll { $0.id == id } }) { m.changeProject(nil) }
                }
            }
        }
        Divider(); Text("已确认偏好").font(.headline)
        HStack {
            TextField("手动添加一条表达偏好", text: $preference)
            Button("添加") { if library.modify({ $0.preferences.append(preference) }) { preference = "" } }
                .disabled(preference.isEmpty || Privacy.secret(preference) || Privacy.restricted(preference))
        }
        ForEach(library.data.preferences.indices, id: \.self) { i in
            HStack {
                Text(library.data.preferences[i]); Spacer();
                Button("删除") { library.modify { $0.preferences.remove(at: i) } }
            }
        }
        Text(library.status).foregroundStyle(.secondary)
        Button("关闭并清除本次绑定") {
            m.reset(tab: 2); library.close(); note = ""; terms = ""; preference = ""
        }
    }
}
