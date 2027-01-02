import AppKit
import SwiftUI

// AX ranges are UTF-16 offsets. A caret is a real snapshot, distinct from missing AX data.
struct SelectionGuard: Equatable {
    let range: NSRange
    let text: String
    init?(_ c: Composer, _ raw: String) {
        self.init(range: c.selectedRange, text: c.selection, raw: raw)
    }
    init?(range: NSRange?, text: String?, raw: String) {
        guard let range, range.location >= 0, range.length >= 0,
            range.location <= raw.utf16.count, range.length <= raw.utf16.count - range.location,
            let span = Range(range, in: raw), raw[span].utf16.elementsEqual((text ?? "").utf16)
        else { return nil }
        self.range = range
        self.text = text ?? ""
    }
    @MainActor func valid(_ c: Composer, _ raw: String) -> Bool {
        c.current(raw) && SelectionGuard(c, raw) == self && !c.embedded
    }
}
struct HeldResult {
    let before: String, after: String, reason: String
    let created = Date()
}
@MainActor extension QingGai {
    var health: [(String, String)] {
        let hosts = ChatAccess.installed.map { (ChatAccess.name($0) + " 控制权限", ChatAccess.allowed(host: $0) ? "可用" : "未确认") }
        return [("版本", Self.version + (Self.candidate ? " · 候选" : ""))] + hosts + [
            ("输入框", lastFocus),
            ("上次目标检查", standalone ? "独立模式不回填" : lastDestination),
            ("上文", contextState), ("模型设置", services.list.current == nil ? "未启用" : "已选择配置"),
            ("上一次动作", lastEvent), ("重连次数", String(reconnects)),
            ("快捷键", standalone ? "独立模式未启用" : hot.enabled ? "已注册" : "切回目标应用后检查"),
        ]
    }
    @objc func openMain() { openStudio(0) }
    @objc func interview() { openStudio(1) }
    @objc func diagnostics() { openStudio(4) }
    @objc func showHeld() {
        guard let h = background, (0..<600).contains(Date().timeIntervalSince(h.created)) else {
            background = nil; message("暂存结果已过期，请重新优化"); return
        }
        guard !studio.working, !studio.viewPreview else {
            message("请先完成工作台任务，再查看暂存结果"); return
        }
        openStudio(0, seed: h.before, result: h.after, note: h.reason)
    }
    func openStudio(
        _ page: Int, seed: String? = nil, doc: String? = nil, result: String = "", note: String = "",
        context: History = .empty("独立工作台"), speed: Speed? = nil, link: SelectionLink? = nil
    ) {
        if (studio.working || studio.viewPreview || studio.pending != nil) && seed != nil { message("请先完成工作台中的任务"); return }
        deck.close(animated: false)
        if let seed {
            if studio.needsReplacement(seed, result: result) {
                let ask = NSAlert(); ask.messageText = "替换当前草稿和结果？"
                ask.informativeText = "当前访谈、调整要求和临时版本也会清空。"
                ask.addButton(withTitle: "取消")
                ask.addButton(withTitle: "替换")
                guard ask.runModal().rawValue == 1001 else { return }
            }
            studio.reset(seed, result: result, tab: page); studio.sourceDocument = doc
            studio.link = link
            if let link { studio.target = link.bundle == "com.openai.chat" ? "ChatGPT" : "通用" }
            if let book = studio.library.match(doc) {
                studio.library.selected = book.id;
                studio.mode = PrivacyLevel.resolve(.current, project: book.privacy)
            }
            if !studio.policy.isolated { studio.references = context }
            if let speed { studio.speed = speed }
            studio.attachHeldNote(note)
            studio.notice = note
        }
        if page == 2 || page == 3 { studio.library.unlock() }
        studio.page = page
        if page != 0 { studio.expanded = true }
        if studioWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 845, height: 645),
                styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false
            )
            window.title = Self.candidate ? "轻改 4 候选 · 工作台" : "轻改 · 工作台"; window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: StudioView(self))
            window.contentMinSize = NSSize(width: 705, height: 510)
            window.setContentSize(NSSize(width: 850, height: 655))
            window.center()
            studioWindow = window
        }
        if Self.candidate && CommandLine.arguments.contains("--check-candidate") {
            studioWindow?.contentView?.layoutSubtreeIfNeeded()
            return
        }
        NSApp.activate(ignoringOtherApps: true); studioWindow?.makeKeyAndOrderFront(nil)
    }
    func askLocal(_ title: String, _ subtitle: String, items: [String], preview: String? = nil) -> Int {
        let a = NSAlert(); a.messageText = title; a.informativeText = subtitle
        if let preview {
            let box = NSScrollView(frame: .init(x: 0, y: 0, width: 494, height: 240))
            let view = NSTextView(frame: box.contentView.bounds); view.string = preview;
            view.isEditable = false; view.isSelectable = true; view.isVerticallyResizable = true;
            view.isHorizontallyResizable = false; view.textContainer?.widthTracksTextView = true;
            view.font = .systemFont(ofSize: 12)
            box.hasVerticalScroller = true; box.documentView = view; a.accessoryView = box
        }
        for item in items { a.addButton(withTitle: item) }
        a.buttons.first?.keyEquivalent = "\u{1b}"
        a.buttons.last?.keyEquivalent = ""
        return modal(a)
    }
    func modal(_ a: NSAlert) -> Int {
        modalActive = true; ui.hide(); hot.set(false)
        NSApp.activate(ignoringOtherApps: true)
        let result = a.runModal().rawValue - 1000
        modalActive = false
        if NSApp.isActive, let pid = origin?.0.pid {
            NSRunningApplication(processIdentifier: pid)?.activate()
        }
        return result
    }
    func awaitFocus(_ c: Composer, _ raw: String, _ stamp: ThreadStamp) async throws {
        for _ in 0..<24 {
            try Task.checkCancellation()
            if c.current(raw) && stamp.matches(c) && !c.embedded { return }
            try await Task.sleep(nanoseconds: 40_000_000)
        }
        throw Problem("输入区域发生变化，已停止")
    }
    func clarify(_ draft: String, _ questions: [Question]) throws -> String {
        let a = NSAlert(); a.messageText = "确认影响结果的条件"; a.informativeText = "可自行输入或选用建议，留空的项目将不作假设。"
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 430, height: 68 * questions.count))
        var fields = [NSComboBox]()
        for (i, q) in questions.enumerated() {
            let y = 68 * (questions.count - i - 1)
            let t = NSTextField(labelWithString: q.title);
            t.frame = NSRect(x: 0, y: y + 38, width: 425, height: 21)
            let field = NSComboBox(frame: NSRect(x: 0, y: y + 7, width: 425, height: 27))
            field.addItems(withObjectValues: q.options); field.placeholderString = "输入或选择";
            fields.append(field)
            box.addSubview(t); box.addSubview(field)
        }
        a.accessoryView = box; a.addButton(withTitle: "取消"); a.addButton(withTitle: "跳过");
        a.addButton(withTitle: "继续优化")
        let choice = modal(a); guard choice == 1 || choice == 2 else { throw CancellationError() }
        return choice == 1
            ? draft
            : zip(questions, fields).reduce(draft) { s, p in
                let v = TextPolicy.plain(p.1.stringValue);
                return v.isEmpty ? s : s + "\n" + p.0.title + " " + v
            }
    }
    func retain(_ raw: String, _ result: String, _ reason: String) {
        background = HeldResult(before: raw, after: result, reason: reason)
        lastEvent = "held"; message("结果已暂存，从菜单栏「查看暂存结果」打开", 5)
    }
}
