import AppKit
import SwiftUI

struct StudioResult: View {
    @ObservedObject var m: StudioModel
    @ObservedObject var library: LibraryStore
    @State private var showDetails = false
    @State private var adjust = false

    init(m: StudioModel, library: LibraryStore) {
        self.m = m; self.library = library
    }
    private var resultTitle: String {
        if m.isFilled { return "已回填" }
        if !m.hasSource { return "保留的结果" }
        if m.currentFragment { return m.resultWasEdited ? "已编辑选区结果" : "选区结果" }
        if !m.resultIsCurrent { return "先前的结果" }
        if m.resultWasEdited { return "已编辑结果" }
        if m.outcome == nil { return "已有结果" }
        if TextPolicy.sameContent(m.base, m.text) { return "保留原稿" }
        return "优化结果"
    }
    private var empty: Bool { TextPolicy.plain(m.text).isEmpty }

    var body: some View {
        let id = m.resultID
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(resultTitle).font(.headline).lineLimit(1)
                Spacer(minLength: 0)
                if m.hasSource {
                    Picker("视图", selection: $m.display) {
                        Text("阅读").tag(0); Text("差异").tag(1); Text("改动摘要").tag(2)
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 204)
                }
                Button("复制") {
                    NSPasteboard.general.clearContents()
                    m.notice =
                        NSPasteboard.general.setString(m.text, forType: .string)
                        ? "已复制到剪贴板" : "复制失败，请重试。"
                }.disabled(empty)
                if m.canAdopt {
                    Button("采用为草稿") { m.adoptResult(id) }
                        .help("把此结果填入工作台草稿，可撤销。不会写入其他应用。")
                }
            }
            checks
            if m.display == 0 || !m.hasSource {
                TextEditor(text: $m.text).font(.system(size: 14))
                    .accessibilityLabel("优化结果").scrollContentBackground(.hidden)
                    .frame(height: 100).padding(10)
                    .background(Color.indigo.opacity(0.052), in: RoundedRectangle(cornerRadius: 12))
            } else {
                ReviewBody(
                    m: m, before: m.base, after: m.text, id: m.resultID, canUndo: m.canUndoChange,
                    summary: m.display == 2
                ).equatable().id(m.resultID)
            }
            HStack {
                Button {
                    adjust.toggle()
                } label: {
                    Label("继续调整", systemImage: adjust ? "chevron.up" : "chevron.down")
                }
                if !m.log.isEmpty {
                    Menu("先前版本") {
                        ForEach(Array(m.log.enumerated()), id: \.element.id) { index, item in
                            Button("\(index + 1) · " + String(item.text.prefix(28))) {
                                m.restoreVersion(item.id)
                            }
                        }
                    }.fixedSize()
                }
                if m.canUndoChange && m.display != 2 {
                    Button("撤销还原") { m.undoChange() }
                }
                Spacer()
                Button("保存版本") {
                    library.save(m.base, m.text, kind: "手动保存"); m.notice = library.status
                }.disabled(!m.hasSource || empty)
            }
            if adjust || !m.direction.isEmpty {
                HStack(spacing: 8) {
                    ForEach(["更简洁", "更深入", "更自然", "更专业"], id: \.self) { s in
                        Button(s) { m.direction = m.direction == s ? "" : s }
                            .foregroundStyle(m.direction == s ? Color.indigo : Color.primary)
                    }
                    Spacer()
                    if !m.direction.isEmpty {
                        Button("清空要求") {
                            m.direction = ""; adjust = true
                        }.buttonStyle(.link)
                    }
                }
                TextField("本次调整要求，可留空", text: $m.direction, axis: .vertical)
                    .textFieldStyle(.roundedBorder).lineLimit(1...4)
                HStack {
                    Button("用当前版本调整") { m.revise(original: false) }.disabled(empty)
                    Button("用原稿重试") { m.revise(original: true) }.disabled(!m.hasSource)
                    Spacer()
                }
                if !m.direction.isEmpty {
                    Text("优化草稿会附带本次要求，改写后清空。只优化选中文字时，要求保留且不发送。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }.disabled(m.working)
            .onChange(of: m.resultID) { _, _ in
                showDetails = false; adjust = false
            }
    }
    @ViewBuilder private var checks: some View {
        if !m.hasSource {
            hint("原稿记录已清除。可复制结果，或用当前版本继续调整。")
        } else if !m.isFilled && !m.currentFragment && !m.resultIsCurrent {
            hint("草稿或补充要求已经变化。这份结果对应先前的内容。")
        }
        if m.resultWasEdited {
            hint("结果已手动修改，尚未重新核对。请核对后复制。")
        } else if m.reviewSource {
            hint("本次调整基于手改或待核对的版本，请与最初的要求对照。")
        }
        if m.outcome == nil && !m.resultNote.isEmpty {
            hint(m.resultNote)
        }
        if let edit = m.outcome {
            if !edit.warnings.isEmpty {
                DisclosureGroup(isExpanded: $showDetails) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(m.isFilled ? "已填回草稿，可自行编辑或撤销。" : "以下为自动检查提示，请按需要取舍。")
                            .foregroundStyle(.secondary)
                        ForEach(edit.warnings.indices, id: \.self) { index in
                            Text(verbatim: edit.warnings[index]).textSelection(.enabled)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
                } label: {
                    Label(
                        "\(m.resultWasEdited ? "修改前" : m.isFilled ? "本次改写" : edit.decision) · \(edit.warnings.count) 项提示",
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .font(.callout.bold())
                }.padding(10).background(Color.orange.opacity(0.115), in: RoundedRectangle(cornerRadius: 10))
            } else if !m.resultWasEdited {
                Text(verbatim: edit.decision).font(.callout).foregroundStyle(.secondary).textSelection(
                    .enabled)
            }
        }
    }
    private func hint(_ value: String) -> some View {
        Label(value, systemImage: "info.circle").font(.callout)
            .fixedSize(horizontal: false, vertical: true).foregroundStyle(.secondary)
    }
}

struct ReviewBody: View, Equatable {
    let m: StudioModel
    let before, after: String
    let id: UUID
    let canUndo, summary: Bool

    nonisolated static func == (lhs: ReviewBody, rhs: ReviewBody) -> Bool {
        lhs.m === rhs.m && lhs.id == rhs.id && lhs.canUndo == rhs.canUndo && lhs.summary == rhs.summary
            && lhs.before.utf8.elementsEqual(rhs.before.utf8) && lhs.after.utf8.elementsEqual(rhs.after.utf8)
    }
    @State private var limit = 10

    var body: some View {
        if summary {
            let review = Changes.review(before, after)
            summaryView(review, id, before: before, after: after)
        } else {
            let changes = Changes.mark(before, after)
            if before.count + after.count > 240 {
                HStack(alignment: .top, spacing: 16) { columns(changes) }.textSelection(.enabled)
            } else {
                VStack(alignment: .leading, spacing: 10) { columns(changes) }.textSelection(.enabled)
            }
        }
    }
    @ViewBuilder private func summaryView(
        _ review: Changes.Review, _ id: UUID, before: String, after: String
    ) -> some View {
        let facts = Set(Audit.facts(before)), new = Set(Audit.facts(after))
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(review.edits.isEmpty ? "没有文字变化" : "\(review.edits.count) 处改动").font(.headline)
                if !review.edits.isEmpty {
                    Text("删除 \(review.marks.0.count) 字 · 新增 \(review.marks.1.count) 字").foregroundStyle(
                        .secondary)
                }
                Spacer()
                if canUndo { Button("撤销还原") { m.undoChange() } }
            }
            if !facts.subtracting(new).isEmpty {
                conditions("请检查原有条件", facts.subtracting(new).sorted())
            }
            if !new.subtracting(facts).isEmpty {
                conditions("请确认新增条件", new.subtracting(facts).sorted())
            }
            if review.isCoarse {
                Text("部分改动已合并显示，字数包含合并区段。请在阅读页手动调整这些区段。")
                    .foregroundStyle(.secondary).font(.callout)
            }
            ForEach(review.edits.prefix(limit)) { edit in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("\(edit.id + 1) · \(edit.isCoarse ? "合并区段" : edit.kind)")
                            .font(.callout.bold()).foregroundStyle(.indigo)
                        Text(edit.location).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        if !edit.isCoarse {
                            let appended =
                                edit.before.isEmpty && edit.after.first?.isNewline == true
                                && after.hasPrefix(before + "\n")
                            Button(appended ? "移除此段" : "还原此处") {
                                m.restoreChange(edit, review: review, id: id)
                            }
                        }
                    }
                    Text(verbatim: edit.preview).textSelection(.enabled).fixedSize(
                        horizontal: false, vertical: true)
                    if edit.before.count > 25 || edit.after.count > 25 || edit.isCoarse {
                        DisclosureGroup("查看完整片段") {
                            VStack(alignment: .leading, spacing: 5) {
                                if !edit.before.isEmpty { Text(verbatim: "原稿　" + edit.before) }
                                if !edit.after.isEmpty { Text(verbatim: "改写　" + edit.after) }
                            }.frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                        }.font(.callout)
                    }
                }.padding(10).background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
            }
            if review.edits.count > limit {
                Button("查看更多 · 还有 \(review.edits.count - limit) 处") { limit += 20 }
            }
        }
    }
    @ViewBuilder private func conditions(_ title: String, _ values: [String]) -> some View {
        let description = values.joined(separator: "、")
        if description.count > 65 {
            DisclosureGroup(title + "（" + String(values.count) + " 项）") {
                Text(verbatim: description).textSelection(.enabled).frame(
                    maxWidth: .infinity, alignment: .leading)
            }
        } else {
            Text(verbatim: title + "　" + description).textSelection(.enabled)
        }
    }
    @ViewBuilder private func columns(_ diff: (IndexSet, IndexSet)) -> some View {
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
