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
@MainActor final class StudioModel: ObservableObject {
    @Published var page = 0; @Published var expanded = true; @Published var step = 0;
    @Published var answers = [String: String]()
    @Published var draft = ""; @Published var text = ""; @Published var notice = "";
    @Published var direction = ""; @Published var partial = ""; @Published var display = 0
    @Published var quick = [Question]()
    @Published var viewPreview = false; @Published var previewText = ""
    @Published var working = false
    @Published var target = "通用"; @Published var speed = Speed.current
    @Published var references = History.empty("独立工作台")
    @Published var mode = PrivacyLevel.current
    @Published var log = [String]()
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
    var assembled: String {
        var s = draft
        let decisions = questions.compactMap { q -> String? in
            guard let a = answers[q.title], !TextPolicy.plain(a).isEmpty else { return nil }
            return q.title + " " + a
        }
        if !decisions.isEmpty { s += "\n已确认的补充要求\n" + decisions.joined(separator: "\n") }
        if !direction.isEmpty { s += "\n本次修改要求：" + direction }
        return s
    }
    func reset(_ raw: String = "", result: String = "", tab: Int = 0, history: History = .empty("独立工作台")) {
        job?.cancel(); job = nil; working = false; scope = UUID(); cache.item = nil
        draft = raw; original = raw; text = result; base = raw; page = tab; step = 0; direction = ""; log = []
        answers = [:]; quick = []; references = history; notice = ""; partial = ""; sourceDocument = nil; link = nil
        pending = nil; starUndo = nil; starPreview = false
        viewPreview = false; previewText = ""; mode = .current; library.selected = nil;
        library.suggestion = ""; display = 0
    }
    func changeProject(_ id: UUID?) {
        guard !working else { return }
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
        let source = useOriginal ? original : text
        guard !working, !source.isEmpty else { return }
        draft = source; answers = [:]; quick = []
        prepare(force: true, skip: true)
    }
    func prepare(
        force: Bool = false, preview: Bool = false, skip: Bool = false, override: ModelService? = nil, star: ((Delivery) -> Void)? = nil
    ) {
        guard !working else { return }
        do {
            let raw = try TextPolicy.validate(assembled)
            if !preview && references.count == 0 && Guidance.local(raw) != nil && !force {
                text = raw; base = raw; notice = "原稿已清楚，未调用模型"; return
            }
            if page == 0 && !skip && !preview && !UserDefaults.standard.bool(forKey: "v4.noClarify")
                && answers.isEmpty && references.count == 0 && speed != .quick
            {
                quick = Question.ask(raw)
                if !quick.isEmpty { return }
            }
            quick = []
            let h = policy.isolated ? .empty("完全隔离") : references
            let delivery = try Delivery(
                raw, history: h, speed: speed, style: Style.current,
                service: override ?? ServiceList.load().current, mode: mode, target: target,
                extra: library.details(library.book, mode),
                terms: library.book?.terms.components(separatedBy: .newlines) ?? [], forced: override != nil,
                projectPrivacy: library.book?.privacy, onlyDraft: link != nil)
            if preview || (link != nil && star == nil) || h.count > 0 || UserDefaults.standard.bool(forKey: "v4.preview")
                || delivery.needsReviewConfirm || policy.enhanced || override != nil
                || !delivery.guide.supplement.isEmpty || !Disclosure.allowed(delivery)
            {
                previewText = try delivery.preview(); pending = delivery; starPreview = star != nil; viewPreview = true; return
            }
            if let star { star(delivery) } else { run(delivery, force: force) }
        } catch { notice = error.localizedDescription }
    }
    func run(_ packet: Delivery, force: Bool = true, completion: ((EditOutcome) -> Void)? = nil) {
        viewPreview = false; pending = nil; previewText = ""
        let raw = assembled
        guard !working else { return }
        do {
            guard packet.mode == policy.level, packet.privacy.isolated == policy.isolated,
                packet.privacy.enhanced == policy.enhanced
            else { throw Problem("隐私选项已变化，请重新预览") }
            guard try packet.envelope.restore(packet.envelope.body).utf16.elementsEqual(TextPolicy.plain(raw).utf16) else {
                throw Problem("草稿已变化，请重新检查")
            }
            let key = try LocalCache.digest(packet, scope: scope.uuidString + "|" + raw)
            if !force, let cached = cache.get(key) {
                text = cached.text; base = raw; notice = "已复用刚才的结果　" + cached.warnings.joined(separator: "、");
                return
            }
            Disclosure.remember(packet)
            let token = scope
            if text.isEmpty { original = draft }
            working = true; started = Date(); partial = ""; notice = "正在优化…"; page = 0
            let wantStream = UserDefaults.standard.bool(forKey: "v4.stream")
            let update: PartialText = { [weak self] part in if self?.scope == token { self?.partial = part } }
            job = Task {
                var finished: EditOutcome?
                defer {
                    if scope == token {
                        working = false; partial = ""; job = nil
                        if let finished, !Task.isCancelled { completion?(finished) }
                    }
                }
                do {
                    let edit = try await Engine.edit(
                        raw, style: packet.style, history: packet.history, speed: packet.speed, record: true,
                        service: packet.main, delivery: packet, partial: wantStream ? update : nil)
                    guard !Task.isCancelled, scope == token else { return }
                    if !text.isEmpty { log.insert(text, at: 0); log = Array(log.prefix(5)) }
                    text = edit.text; base = raw; display = 0; direction = ""
                    notice = ([edit.decision] + edit.warnings).joined(separator: " · ")
                    cache.item = LocalCache.Item(key: key, edit: edit, date: Date())
                    let days = UserDefaults.standard.integer(forKey: "v4.days")
                    if days > 0 && packet.mode == .standard && !packet.privacy.isolated {
                        library.save(raw, text, kind: "优化", days: days)
                    }
                    if packet.mode == .standard && !packet.privacy.isolated && library.selected == nil { library.note(raw) }
                    finished = edit
                } catch {
                    if scope == token { notice = Task.isCancelled ? "已取消，草稿保留" : error.localizedDescription }
                }
            }
        } catch { notice = error.localizedDescription }
    }
}
enum Disclosure {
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
struct PayloadSheet: View {
    let text: String
    let dismiss: () -> Void, accept: () -> Void
    var returnAction: (() -> Void)? = nil
    var localStar = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("核对发送内容").font(.title2.bold())
            Text("下方是第一次请求的内容，不含认证信息。复核时会附加本次初稿。").foregroundStyle(.secondary)
            if returnAction != nil {
                Text("选「优化并返回」后，无风险提示的改写会临时复制 60 秒并切回聊天。核对选区后按 ⌘V。").font(.callout)
            }
            ScrollView {
                Text(text).font(.system(size: 12, design: .monospaced)).textSelection(.enabled).frame(
                    maxWidth: .infinity, alignment: .leading)
            }.padding(12).background(.background, in: RoundedRectangle(cornerRadius: 12))
            HStack {
                Button("返回", action: dismiss).keyboardShortcut(.cancelAction); Spacer();
                if let returnAction {
                    Button("仅优化", action: accept)
                    Button("优化并返回", action: returnAction).buttonStyle(.borderedProminent)
                } else {
                    Button(localStar ? "确认优化并回填工作台" : "确认并优化", action: accept).buttonStyle(.borderedProminent)
                }
            }
        }.padding(22).frame(width: 610, height: 480)
    }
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
    @State var newBook = ""; @State var note = ""; @State var terms = ""; @State var preference = ""
    @State var privacy = -1
    @State var confirmNew = false
    @State var purge = false
    @State var confirmSwitch = false
    @State var nextProject: UUID?
    func switchTo(_ id: UUID?) {
        guard id != library.selected else { return }
        if m.draft.isEmpty && m.text.isEmpty && m.answers.isEmpty && m.direction.isEmpty {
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
                        Text("4.0").font(.caption).foregroundStyle(.secondary)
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
                    }.help("切换轻量窗口和工作台")
                    Text(pages[m.page]).font(.title2.bold()); Spacer()
                    if m.page < 2 {
                        Button(m.page == 1 ? "回到草稿" : "深度访谈") { m.page = m.page == 1 ? 0 : 1 }.disabled(
                            m.working)
                    }
                    if m.page < 2 {
                        Button("新建") {
                            if m.draft.isEmpty && m.text.isEmpty {
                                m.reset(tab: m.page)
                            } else {
                                confirmNew = true
                            }
                        }.disabled(m.working).confirmationDialog("清空当前草稿与临时版本？", isPresented: $confirmNew) {
                            Button("新建草稿", role: .destructive) { m.reset(tab: m.page) }
                        }
                    }
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        switch m.page {
                        case 1: interview
                        case 2: books
                        case 3: history
                        case 4: HealthView(owner: owner)
                        case 5: LabView(store: owner.services)
                        default: editor
                        }
                    }.padding(3).frame(maxWidth: .infinity, alignment: .leading)
                }
                if !m.integrationNotice.isEmpty {
                    Text(m.integrationNotice).font(.callout).foregroundStyle(.secondary)
                }
                if !m.notice.isEmpty {
                    Text(m.notice).foregroundStyle(.secondary).font(.callout).textSelection(.enabled)
                        .lineLimit(4)
                }
                if m.page < 2 {
                    HStack {
                        if m.working {
                            ProgressView().controlSize(.small)
                            Text(m.started, style: .timer).monospacedDigit()
                            Button("取消") { m.job?.cancel() }
                        } else {
                            Button("预览发送内容") { m.prepare(preview: true) }
                            Button {
                                owner.configure()
                            } label: {
                                Image(systemName: "cpu")
                            }.help("配置模型服务")
                            if let fallback = try? Delivery.choose(owner.services.list, nil, "backup") {
                                Button("用备用模型…") { m.prepare(force: true, preview: true, override: fallback) }
                            }
                            Spacer()
                            Button(m.page == 1 ? "生成当前提示词" : m.quick.isEmpty ? "✦ 优化" : "继续优化") {
                                m.prepare(skip: m.page == 1 || !m.quick.isEmpty)
                            }.keyboardShortcut(.return, modifiers: .command).buttonStyle(.borderedProminent)
                                .disabled(TextPolicy.plain(m.draft).isEmpty)
                        }
                    }
                }
            }.padding(20).frame(maxWidth: .infinity, maxHeight: .infinity).background(
                Color(nsColor: .textBackgroundColor))
        }.frame(minWidth: 705, minHeight: 510).background(Color(nsColor: .windowBackgroundColor)).tint(
            .indigo
        )
        .confirmationDialog("切换项目会清空当前草稿、结果和访谈。", isPresented: $confirmSwitch) {
            Button("清空并切换", role: .destructive) { m.changeProject(nextProject) }
            Button("取消", role: .cancel) {}
        }
        .sheet(isPresented: $m.viewPreview) {
            PayloadSheet(
                text: m.previewText,
                dismiss: {
                    m.viewPreview = false; m.pending = nil; m.previewText = ""
                }, accept: {
                    guard let p = m.pending else { return }
                    if m.starPreview && m.link == nil { owner.runStar(p) } else { m.run(p) }
                }, returnAction: owner.canOfferReturn ? {
                    guard let p = m.pending else { return }
                    if m.starPreview { owner.runStar(p) } else { owner.optimizeAndReturn(p) }
                } : nil, localStar: m.starPreview && m.link == nil)
        }
        .onChange(of: m.viewPreview) { _, open in if !open { m.pending = nil; m.previewText = "" } }
        .onChange(of: library.selected, initial: true) { _, _ in loadProject() }
    }
    func loadProject() {
        note = library.book?.note ?? ""; terms = library.book?.terms ?? "";
        privacy = library.book?.privacy ?? -1
    }
    func answer(_ q: Question) -> Binding<String> {
        Binding(get: { m.answers[q.title] ?? "" }, set: { m.answers[q.title] = $0 })
    }
    var input: some View {
        VStack(alignment: .leading) {
            HStack {
                Text("你的想法").font(.headline)
                Text("\(m.draft.count) 字").foregroundStyle(.secondary)
                Spacer()
                if m.starUndo != nil {
                    Button("撤销回填") { m.undoStar() }
                }
                if m.page == 0 {
                    Text(m.link != nil && owner.canOfferReturn ? "一键优化并返回" : "一键优化")
                        .font(.callout).foregroundStyle(.secondary)
                    EditorStar(working: m.working) { owner.editorStar() }.frame(width: 52, height: 48)
                }
            }
            TextEditor(text: $m.draft).disabled(m.working).font(.system(size: 14)).scrollContentBackground(.hidden)
                .overlay(alignment: .topLeading) {
                    if m.draft.isEmpty {
                        Text("写下一个问题，或粘贴需要改进的草稿…").foregroundStyle(.tertiary).padding(.leading, 6)
                            .allowsHitTesting(false)
                    }
                }.frame(minHeight: 72, idealHeight: 86, maxHeight: 110).padding(10).background(
                    Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12)
                )
                .onChange(of: m.draft) { _, _ in
                    if m.starUndo?.matches(m.scope, draft: m.draft) == false { m.starUndo = nil }
                    m.step = 0; m.answers = [:]; m.quick = []
                    if m.text.isEmpty { m.original = m.draft }
                }
            HStack {
                Picker("模式", selection: $m.speed) {
                    ForEach([Speed.quick, .smart, .deep], id: \.rawValue) { Text($0.title).tag($0) }
                }.labelsHidden()
                Picker("目标", selection: $m.target) {
                    ForEach(["通用", "ChatGPT", "Codex"], id: \.self) { Text($0) }
                }.labelsHidden()
                Picker("隐私", selection: $m.mode) {
                    ForEach(PrivacyLevel.allCases, id: \.rawValue) { Text($0.name).tag($0) }
                }.labelsHidden()
            }.disabled(m.working)
            HStack {
                Picker("项目", selection: Binding<UUID?>(get: { library.selected }, set: { switchTo($0) })) {
                    Text("无项目").tag(UUID?.none)
                    ForEach(library.data.books) { Text($0.title).tag(Optional($0.id)) }
                }.frame(maxWidth: 225)
                Spacer(); Toggle("流式预览", isOn: $streaming).toggleStyle(.switch).controlSize(.small)
            }
            if m.link != nil { Text("选区优化 · 不带聊天上文、偏好或项目资料").font(.caption).foregroundStyle(.secondary) }
            if m.policy.level != m.mode { Text("本次遵循更严格的设置 · " + m.policy.level.name).font(.caption) }
            if m.policy.isolated && m.references.count > 0 {
                Text("完全隔离 · 不发送已筛选的上文").font(.caption)
            } else if m.references.count > 0 {
                HStack {
                    Text("附带已筛选上文 \(m.references.count) 轮"); Button("排除") { m.references = .empty("已排除") }
                }
            }
        }.disabled(m.working)
    }
    @ViewBuilder var editor: some View {
        input
        if let link = m.link {
            HStack {
                Text("核对窗口和选区，60 秒内按 ⌘V。").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("复制草稿并返回") { owner.copyAndReturn(m.draft) }
                    .disabled(m.working || m.draft == link.source || m.draft.isEmpty)
                if !m.text.isEmpty {
                    Button("复制改写并返回") { owner.copyAndReturn(m.text) }
                        .disabled(m.working || m.text == link.source)
                }
            }
        }
        if !m.partial.isEmpty {
            Text("生成中 · 尚未校验").font(.caption); Text(m.partial).foregroundStyle(.secondary)
        }
        ForEach(m.quick) { q in QuestionCard(q: q, answer: answer(q)).disabled(m.working) }
        if !m.quick.isEmpty {
            Button("跳过澄清") {
                m.answers = [:]; m.prepare(skip: true)
            }.disabled(m.working)
        }
        if !m.text.isEmpty {
            Divider()
            HStack {
                Text("推荐版本").font(.headline); Spacer()
                Picker("视图", selection: $m.display) {
                    Text("阅读").tag(0); Text("差异").tag(1); Text("改动摘要").tag(2)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 230)
                Button("复制") {
                    NSPasteboard.general.clearContents();
                    NSPasteboard.general.setString(m.text, forType: .string); m.notice = "已复制到剪贴板"
                }
            }
            if m.display == 0 {
                TextEditor(text: $m.text).disabled(m.working).font(.system(size: 14)).scrollContentBackground(
                    .hidden
                ).frame(height: 114).padding(10).background(
                    Color.indigo.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
            } else {
                ReviewBody(before: m.base, after: $m.text, summary: m.display == 2)
            }
            HStack {
                ForEach(["更简洁", "更深入", "更自然", "更专业"], id: \.self) { s in Button(s) { m.direction = s } }
                if !m.log.isEmpty {
                    Menu("先前版本") {
                        ForEach(m.log.indices, id: \.self) { i in
                            Button(String(m.log[i].prefix(28))) { m.text = m.log[i] }
                        }
                    }
                }
            }.disabled(m.working)
            TextField("具体怎样调整？", text: $m.direction).disabled(m.working).textFieldStyle(.roundedBorder)
            HStack {
                Button("用当前版本调整") { m.revise(original: false) }
                Button("用原稿重试") { m.revise(original: true) }
                Spacer()
                Button("保存版本") {
                    library.save(m.base, m.text, kind: "手动保存"); m.notice = library.status
                }
            }.disabled(m.working)
        }
        if !library.suggestion.isEmpty {
            HStack {
                Text("记住「" + library.suggestion + "」？");
                Button("记住") {
                    if library.modify({ $0.preferences.append(library.suggestion) }) {
                        library.suggestion = ""
                    }
                }; Button("忽略") { library.suggestion = "" }
            }
        }
    }
    @ViewBuilder var interview: some View {
        input
        let qs = m.questions
        let idx = min(m.step, qs.count - 1)
        Text(
            "第 \(idx+1) / \(qs.count) 项   ·   已确认 \(qs.filter{!(m.answers[$0.title] ?? "").isEmpty}.count) 项"
        ).font(.callout).foregroundStyle(.secondary)
        ProgressView(value: Double(idx + 1) / Double(qs.count)).tint(.indigo)
        QuestionCard(q: qs[idx], answer: answer(qs[idx]))
        HStack {
            Button("上一步") { m.step = max(0, idx - 1) }.disabled(idx == 0)
            Button("跳过") {
                m.answers[qs[idx].title] = nil; m.step = min(idx + 1, qs.count - 1)
            }
            Button("保存访谈") {
                library.save(m.draft, m.assembled, kind: "访谈"); m.notice = library.status
            }
            Spacer()
            Button(idx + 1 == qs.count ? "整理需求" : "下一步") {
                if idx + 1 == qs.count { m.prepare(skip: true) } else { m.step = idx + 1 }
            }
        }
        ForEach(qs.indices, id: \.self) { i in
            if let value = m.answers[qs[i].title], !value.isEmpty {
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
    @ViewBuilder var history: some View {
        Text(library.book?.title ?? "未归入项目").font(.headline)
        if library.items.isEmpty { Text("没有本机记录。默认只保存你手动选择的内容。").foregroundStyle(.secondary) }
        ForEach(library.items) { item in
            HStack {
                Text(item.kind + " · " + item.when.formatted()); Spacer()
                Button("打开") { m.openRecord(item) }
                Button("删除") {
                    library.modify { d in
                        d.history.removeAll { $0.id == item.id };
                        for i in d.books.indices { d.books[i].saves.removeAll { $0.id == item.id } }
                    }
                }
            }
            Text(item.text).lineLimit(3); Divider()
        }
        Text(library.status)
    }
}
struct ReviewBody: View {
    let before: String
    @Binding var after: String
    let summary: Bool
    var body: some View {
        let changes = Changes.mark(before, after)
        if summary {
            Text("删除 \(changes.0.count) 字　·　新增 \(changes.1.count) 字").font(.headline)
            let removed = before.components(separatedBy: "\n").filter { !$0.isEmpty && !after.contains($0) }
            let facts = Set(Audit.facts(before)), new = Set(Audit.facts(after))
            if !facts.subtracting(new).isEmpty {
                Text("请检查原有条件　" + facts.subtracting(new).sorted().joined(separator: "、")).foregroundStyle(
                    .orange)
            }
            if !new.subtracting(facts).isEmpty {
                Text("请确认新增条件　" + new.subtracting(facts).sorted().joined(separator: "、")).foregroundStyle(
                    .orange)
            }
            if !removed.isEmpty {
                DisclosureGroup("改写或删除的原段落（" + String(removed.count) + "）") {
                    Text(removed.joined(separator: "\n")).textSelection(.enabled)
                }
            }
            let parts = after.components(separatedBy: "\n")
            ForEach(parts.indices, id: \.self) { i in
                if !parts[i].isEmpty && !before.contains(parts[i]) {
                    HStack {
                        Text("+ " + parts[i]).textSelection(.enabled); Spacer()
                        if parts.count > 1 && !TextPolicy.plain(parts[i]).isEmpty
                            && after.hasPrefix(before + "\n")
                            && i >= before.components(separatedBy: "\n").count
                        {
                            Button("移除此段") {
                                var kept = parts; kept.remove(at: i); after = kept.joined(separator: "\n")
                            }
                        }
                    }
                }
            }
            Text("单独追加的段落可以移除。交叉改写请在阅读页直接编辑。").font(.caption).foregroundStyle(.secondary)
        } else {
            if before.count + after.count > 240 {
                HStack(alignment: .top, spacing: 16) { columns(changes) }.textSelection(.enabled)
            } else {
                VStack(alignment: .leading, spacing: 10) { columns(changes) }.textSelection(.enabled)
            }
        }
    }
    @ViewBuilder func columns(_ diff: (IndexSet, IndexSet)) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("原稿").font(.caption.bold()).foregroundStyle(.secondary)
            Text(AttributedString(Changes.render(before, diff.0, true)))
        }.frame(maxWidth: .infinity, alignment: .leading)
        VStack(alignment: .leading, spacing: 5) {
            Text("改写").font(.caption.bold()).foregroundStyle(.secondary)
            Text(AttributedString(Changes.render(after, diff.1, false)))
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
