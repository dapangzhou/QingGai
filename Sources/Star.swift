import AppKit
import SwiftUI

// Requesting integration is session-only. No editor scan or global shortcut while waiting.
@MainActor extension QingGai {
    var dailyRunning: Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: "local.qinggai.chatprompt")
            .contains { !$0.isTerminated }
    }
    var integrationTitle: String {
        !standalone ? "关闭聊天星光" : integrationWait == nil ? "启用聊天星光" : "取消等待"
    }
    @objc func toggleIntegration() {
        guard Self.candidate, !writing, !comparing, !modalActive, !serviceActive,
            running == nil, !studio.working
        else { return }
        if !standalone || integrationWait != nil {
            stopIntegration("已切回独立工作台。")
            return
        }
        let installed = ChatAccess.installed
        guard !installed.isEmpty else { studio.notice = "未找到 ChatGPT 或 Codex。"; return }
        let host =
            installed.first { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty }
            ?? installed[0]
        if !ChatAccess.allowed(host: host) { _ = ChatAccess.allowed(prompt: true, host: host) }
        let deadline = Date().addingTimeInterval(300)
        integrationWait = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self, self.integrationWait === timer else { timer.invalidate(); return }
                if Date() >= deadline {
                    self.stopIntegration("等待已结束，可再次启用聊天星光。")
                } else {
                    self.checkIntegration(host)
                }
            }
        }
        checkIntegration(host)
    }
    func checkIntegration(_ host: String) {
        guard standalone, integrationWait != nil else { return }
        let permission = ChatAccess.allowed(host: host)
        let daily = dailyRunning
        if !permission || daily {
            let message =
                [
                    permission ? nil : "请在系统设置的辅助功能中允许「轻改 4 候选」访问聊天应用。",
                    daily ? "请先退出日用版，避免两套星光同时运行。" : nil,
                ].compactMap { $0 }.joined() + "最多等待 5 分钟。"
            if studio.integrationNotice != message { studio.integrationNotice = message }
            return
        }
        guard !studio.working, !serviceActive, !studio.viewPreview else { return }
        integrationWait?.invalidate(); integrationWait = nil
        studio.integrationNotice = ""
        paused = false
        startIntegration()
    }
    func stopIntegration(_ note: String) {
        integrationWait?.invalidate(); integrationWait = nil
        if !standalone {
            standalone = true
            timer?.invalidate(); timer = nil
            NSWorkspace.shared.notificationCenter.removeObserver(
                self, name: NSWorkspace.didActivateApplicationNotification, object: nil)
            hot.set(false); deck.close(animated: false); ui.hide(); passive.clear()
            cancel("standalone"); clearEdits()
            activeStamp = nil; retryStamp = nil; retryField = nil; retryValue = nil; retryPlan = nil
            paused = false; browsing = false
            status.button?.toolTip = "轻改 \(Self.version) 候选 · 独立工作台"
            lastFocus = "独立工作台 · 可通过服务导入选区"
            diagnose(false)
        }
        studio.integrationNotice = ""
        if !studio.working { studio.notice = note }
    }
}

// Reuse the floating control in the workbench. It owns only this editor's draft.
struct EditorStar: NSViewRepresentable {
    let working: Bool
    var title = "优化并回填工作台草稿"
    let action: () -> Void
    func makeNSView(context: Context) -> Mist {
        let star = Mist(frame: .init(x: 0, y: 0, width: 52, height: 48))
        star.isLocked = { true }
        star.cancelHint = "，可点工作台的取消按钮"
        star.setAccessibilityIdentifier("studio.star")
        return star
    }
    func updateNSView(_ star: Mist, context: Context) {
        var settings = MistOptions.current
        settings.tools = false
        // A stationary editor button must remain visible even when the window is
        // offscreen or the display link is paused during presentation.
        if !working { settings.reduced = true }
        star.action = { key in if key == .optimize && !working { action() } }
        star.show(HUD(phase: working ? .generate : .idle), settings: settings)
        star.toolTip = title
        star.setAccessibilityLabel(title)
    }
    static func dismantleNSView(_ star: Mist, coordinator: ()) {
        star.action = nil
        star.suspend()
    }
}

// The workbench owns this text view. Reading its selection never uses AX or the pasteboard.
// NSTextView also exposes selections on macOS 14, before TextEditor gained that API.
@MainActor struct DraftEditor: NSViewRepresentable {
    @ObservedObject var model: StudioModel
    @Binding var focused: Bool

    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        let model: StudioModel
        let focused: Binding<Bool>
        private let typing = UndoManager()
        private var requestedFocus = false
        init(_ editor: DraftEditor) {
            model = editor.model; focused = editor.$focused
        }
        func undoManager(for view: NSTextView) -> UndoManager? { typing }
        func textDidChange(_ note: Notification) {
            guard let editor = note.object as? NSTextView, editor === model.draftEditor else { return }
            model.draft = editor.string
        }
        func textViewDidChangeSelection(_ note: Notification) {
            guard let editor = note.object as? NSTextView, editor === model.draftEditor else { return }
            model.selectionRevision &+= 1
        }
        func textDidBeginEditing(_ note: Notification) { focused.wrappedValue = true }
        func textDidEndEditing(_ note: Notification) { focused.wrappedValue = false }
        func focusIfRequested(_ view: NSTextView, _ request: Bool) {
            if !request { requestedFocus = false; return }
            guard !requestedFocus, !model.working, !model.viewPreview, let window = view.window else { return }
            requestedFocus = true
            if window.firstResponder !== view { window.makeFirstResponder(view) }
        }
        func replace(_ view: NSTextView, with value: String) {
            guard !view.string.utf8.elementsEqual(value.utf8) else { return }
            // A programmatic replacement must never replay an edit from the previous document.
            typing.removeAllActions()
            view.string = value
            let range = model.nextDraftSelection ?? NSRange(location: value.utf16.count, length: 0)
            model.nextDraftSelection = nil
            if Range(range, in: value) != nil {
                view.setSelectedRange(range)
                view.scrollRangeToVisible(range)
            }
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false; scroll.borderType = .noBorder
        scroll.autohidesScrollers = true
        if let view = scroll.documentView as? NSTextView {
            view.isRichText = false; view.importsGraphics = false; view.drawsBackground = false
            view.font = .systemFont(ofSize: 14); view.allowsUndo = true
            view.setAccessibilityLabel("草稿")
            view.delegate = context.coordinator
            model.draftEditor = view
        }
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView else { return }
        context.coordinator.replace(view, with: model.draft)
        context.coordinator.focusIfRequested(view, focused)
    }
    static func dismantleNSView(_ scroll: NSScrollView, coordinator: Coordinator) {
        guard let view = scroll.documentView as? NSTextView else { return }
        view.delegate = nil
        if coordinator.model.draftEditor === view { coordinator.model.draftEditor = nil }
    }
}

// Freeze the exact editor, draft identity and UTF-16 range for one request. A fragment
// never inherits the surroundings, interview answers, project notes or chat history.
@MainActor struct DraftTarget {
    private let scope, draftID: UUID
    private let project: UUID?
    private let editor: ObjectIdentifier?
    private let revision: Int
    let selection: NSRange?
    let passage: SelectionGuard?
    var fragment: String? { passage.map { TextPolicy.plain($0.text) } }

    init(_ model: StudioModel) throws {
        scope = model.scope; draftID = model.draftID; project = model.library.selected
        revision = model.selectionRevision
        editor = model.draftEditor.map(ObjectIdentifier.init)
        let raw = model.draft
        guard let view = model.draftEditor else {
            selection = nil; passage = nil; return
        }
        let invalid = Problem("工作台选区已变化，请重新选择。")
        guard !view.hasMarkedText(), view.selectedRanges.count == 1,
            view.string.utf16.elementsEqual(raw.utf16),
            let span = Range(view.selectedRange(), in: raw)
        else { throw invalid }
        let r = view.selectedRange()
        selection = r
        guard !span.isEmpty else { passage = nil; return }
        let chosen = String(raw[span])
        guard !TextPolicy.plain(chosen).isEmpty else { throw Problem("请选中要优化的文字。") }
        guard let match = SelectionGuard(range: r, text: chosen, raw: raw) else { throw invalid }
        passage = match
    }
    func matches(_ model: StudioModel) -> Bool {
        guard scope == model.scope, draftID == model.draftID, project == model.library.selected,
            editor == model.draftEditor.map(ObjectIdentifier.init), revision == model.selectionRevision
        else { return false }
        guard let view = model.draftEditor else { return selection == nil }
        return view.selectedRanges.count == 1 && !view.hasMarkedText() && view.selectedRange() == selection
            && view.string.utf16.elementsEqual(model.draft.utf16)
    }
}

struct DraftUndo {
    let scope: UUID
    let before: String
    let after: String
    var beforeID = UUID()
    var answers: [String: String] = [:]
    var direction = ""
    var selection: NSRange?
    var fragment = false
    var resultID: UUID?
    var projectID: UUID?
    let created = Date()
    func matches(_ id: UUID, draft: String, now: Date = Date()) -> Bool {
        scope == id && (0..<600).contains(now.timeIntervalSince(created))
            && after.utf16.elementsEqual(draft.utf16)
    }
    func sameRequirements(_ values: [String: String], _ adjustment: String) -> Bool {
        if fragment { return values == answers && adjustment == direction }
        return values.values.allSatisfy { TextPolicy.plain($0).isEmpty } && adjustment.isEmpty
    }
}

@MainActor extension StudioModel {
    func fillDraft(
        _ edit: EditOutcome, original: String, id: UUID, focused: Bool, review: Bool, preview: Bool,
        capture: DraftTarget? = nil
    ) -> Bool {
        let terms = library.book?.terms.components(separatedBy: .newlines).filter { !$0.isEmpty } ?? []
        guard scope == id, !working, page == 0, focused, !review, !preview,
            !viewPreview, pending == nil, capture?.matches(self) != false,
            !unchanged(edit, source: .draft, raw: capture?.fragment ?? assembled, fragment: capture?.fragment != nil),
            draft.utf16.elementsEqual(original.utf16), (try? TextPolicy.validate(edit.text)) != nil,
            !Privacy.restricted(edit.text, terms: terms)
        else { return false }
        let updated: String
        if let passage = capture?.passage {
            guard let merged = try? passage.replacing(in: original, with: edit.text, terms: terms)
            else { return false }
            updated = merged
            let end = NSMaxRange(passage.range) + merged.utf16.count - original.utf16.count
            nextDraftSelection = NSRange(location: end, length: 0)
        } else {
            updated = edit.text
            nextDraftSelection = nil
        }
        starUndo = DraftUndo(
            scope: scope, before: original, after: updated, beforeID: draftID,
            answers: answers, direction: direction, selection: capture?.selection,
            fragment: capture?.fragment != nil, resultID: resultID, projectID: library.selected)
        draft = updated
        if let undo = starUndo, undo.fragment { answers = undo.answers; direction = undo.direction }
        collapsedResult = true
        notice = ""
        return true
    }
    func undoStar() {
        guard let undo = starUndo, canUndoDraft
        else {
            starUndo = nil; notice = "草稿已变化或已过期，未覆盖。"; return
        }
        starUndo = nil; nextDraftSelection = undo.selection
        draft = undo.before; draftID = undo.beforeID
        answers = undo.answers; direction = undo.direction
        notice = "已还原草稿。"
    }
}

@MainActor extension QingGai {
    func editorStar(returning: Bool = false) {
        guard !paused, !writing, !comparing, running == nil, !studio.working, !studio.viewPreview else {
            return
        }
        guard studio.page == 0 else { return }
        if studioWindow != nil && studio.draftEditor == nil {
            studio.notice = "草稿区尚未就绪，请稍后再试。"
            return
        }
        guard !TextPolicy.plain(studio.draft).isEmpty else {
            studio.notice = "请先在工作台输入草稿，或从聊天应用的服务菜单打开选区。"; return
        }
        studio.prepare(
            force: true,
            star: { [weak self] packet in
                self?.runStar(packet, returning: returning)
            })
    }
    func runStar(_ packet: Delivery, returning: Bool = false) {
        guard studio.pending?.confirmation == packet.confirmation, studio.returningFromDraft else { return }
        let capture = studio.pendingTarget
        if returning && (!canOfferReturn || capture?.fragment != nil) {
            studio.cancelPreview(); studio.notice = "返回目标已变化，草稿已保留。"; return
        }
        if keepResult || UserDefaults.standard.integer(forKey: "v4.write") == 3 {
            studio.run(packet)
            return
        }
        let before = studio.draft, id = studio.scope, focus = studio.focusRevision
        let completion: (EditOutcome) -> Void = { [weak self] edit in
            guard let self else { return }
            let ok = self.studio.fillDraft(
                edit, original: before, id: id,
                focused: self.studioFocused && self.studio.focusRevision == focus,
                review: self.keepResult, preview: UserDefaults.standard.integer(forKey: "v4.write") == 3,
                capture: capture)
            if !ok { self.studio.notice += " · 工作台原稿已保留" }
        }
        if returning {
            optimizeAndReturn(packet, beforeReturn: completion)
        } else {
            studio.run(packet, completion: completion)
        }
    }
    var studioFocused: Bool {
        guard !paused, studio.page == 0, let window = studioWindow,
            studio.draftEditor?.window === window
        else { return false }
        #if QINGGAI_TEST
            if studio.simulateKeyWindow { return true }
        #endif
        return NSApp.isActive && window.isKeyWindow
    }
}
