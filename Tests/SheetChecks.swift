import AppKit
import SwiftUI

#if !QINGGAI_TEST
    #error("Only for the offline workbench")
#endif

// Optional, on a Mac with a window server. Keep our fixture out of the way and
// dispatch events solely to its own views. No system-wide input or clipboard.
@main @MainActor enum SheetChecks {
    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let d = UserDefaults.standard, key = UserDefaults.argumentDomain
        let original = d.volatileDomain(forName: key)
        defer { d.setVolatileDomain(original, forName: key) }
        var service = ModelService(.custom)
        service.address = "http://127.0.0.1:12345/v1"; service.model = "sheet-check"
        let settings: [String: Any] = [
            ServiceList.key: try JSONEncoder().encode(ServiceList(profiles: [service], selected: service.id)),
            "v4.privacy": 3, "v4.preview": true, "v4.single": true, "v4.routing": 0,
            "review": false, "v4.write": 0, "v4.mask": false, "v4.days": 0, "v4.learn": false,
            "blockedTerms3": "", "disableProfile3": true,
            "noHistory": false, "alwaysHistory": true, "historyScope": 3,
        ]
        d.setVolatileDomain(settings, forName: key)
        let owner = QingGai(), m = owner.studio
        let rect = NSRect(x: -24000, y: -24000, width: 850, height: 655)
        let window = NSWindow(
            contentRect: rect, styleMask: [.titled, .closable, .resizable],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0; window.ignoresMouseEvents = true
        window.collectionBehavior = [.transient, .ignoresCycle]
        defer { window.contentView = nil; window.orderOut(nil) }
        let host = NSHostingView(rootView: StudioView(owner))
        let current = "请整理这次学习笔记。", result = "请按主题整理这次学习笔记。"
        let history = History(turns: [.init(user: "按学科", assistant: "好")], label: "演示")
        m.reset(current)
        owner.studioWindow = window
        window.contentView = host; host.layoutSubtreeIfNeeded()
        func wait(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
        func until(_ ok: () -> Bool) throws {
            let end = Date().addingTimeInterval(3)
            while !ok() && Date() < end { wait(0.03) }
            guard ok() else { throw Problem("测试窗口未准备好") }
        }
        window.setFrameOrigin(rect.origin); window.orderBack(nil)
        wait(0.35)
        func click(_ view: NSView, x: CGFloat, y: CGFloat) throws {
            guard let target = view.window, target === window || target.sheetParent === window,
                !NSApp.isActive else { throw Problem("非预期测试窗口，已停止") }
            let pos = view.convert(NSPoint(x: x, y: y), to: nil)
            for action in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                guard let event = NSEvent.mouseEvent(
                    with: action, location: pos, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: target.windowNumber,
                    context: nil, eventNumber: 1, clickCount: 1, pressure: 1)
                else { throw Problem("无法创建测试窗口内事件") }
                target.sendEvent(event)
            }
        }
        for step in ["cancel", "exclude", "accept", "change", "star", "again", "linkedOnly"] {
            let exclude = step == "exclude"
            m.reset(current, history: exclude ? history : .empty("无上文"))
            if step == "linkedOnly" {
                m.link = SelectionLink(pid: 0, bundle: "com.openai.codex", source: current, now: 1)
            }
            try until { m.draftEditor?.string == current }
            if step == "star" { owner.editorStar() } else { m.prepare(preview: true) }
            guard let p = m.pending, m.viewPreview, p.main.local else {
                throw Problem("未生成离线预览 " + step + " " + m.notice)
            }
            let digest = try LocalCache.digest(p, scope: m.scope.uuidString + "|" + m.assembled)
            m.cache.item = .init(
                key: digest, edit: .init(text: result, warnings: [], decision: "初稿"), date: Date())
            try until { window.attachedSheet != nil }
            wait(0.5)
            guard let sheet = window.attachedSheet, let content = sheet.contentView, !NSApp.isActive,
                sheet.sheetParent === window, content.bounds.width == 610, content.bounds.height == 460
            else { throw Problem("非预期测试窗口，已停止") }
            if step == "change" { m.draft = "已更新草稿" }
            // Button centers in the fixed 610 × 460 Chinese preview, converted locally.
            let point: CGFloat = step == "cancel" ? 52 : exclude ? 175 : step == "linkedOnly" ? 411 : 548
            try click(content, x: point, y: 428)
            try until { !m.viewPreview && window.attachedSheet == nil && m.pending == nil }
            wait(0.12)
            guard !m.working, m.job == nil, m.previewText.isEmpty, !NSApp.isActive,
                owner.returnClipboard == nil, owner.returnExpiry == nil, m.starUndo == nil
            else { throw Problem("测试结束状态异常 " + step) }
            switch step {
            case "change": precondition(m.draft == "已更新草稿" && m.text.isEmpty && !m.notice.isEmpty)
            case "cancel", "exclude":
                precondition(m.draft == current && m.text.isEmpty && m.references.count == 0)
                if exclude { precondition(m.notice.contains("排除")) }
            default:
                precondition(m.draft == current && m.text == result && m.notice.contains("复用"))
                if step == "star" { precondition(m.notice.contains("原稿已保留")) }
            }
            print("PASS", step)
        }
        for step in [
            "button", "shortcut", "starButton", "withHistory", "fragment", "unchanged",
            "bareDraft", "confirmedOnly", "decisionOriginal", "fragmentUnchanged", "adjusted", "inactive",
        ] {
            m.reset(current, history: step == "withHistory" ? history : .empty("无上文"))
            try until { m.draftEditor?.string == current }
            m.draftEditor?.setSelectedRange(NSRange(location: current.utf16.count, length: 0))
            let fragment = step == "fragment" || step == "fragmentUnchanged"
            let noChange = ["unchanged", "bareDraft", "confirmedOnly", "decisionOriginal", "fragmentUnchanged"]
                .contains(step)
            let hasRequirements = noChange || step == "adjusted" || step == "inactive"
            if hasRequirements {
                m.direction = "按主题分类"
                if let q = m.questions.first { m.answer(q.title, "只保留重点") }
            }
            if fragment {
                m.draftEditor?.setSelectedRange((current as NSString).range(of: "整理"))
            }
            let assembled = m.assembled, id = m.resultID, selection = m.draftEditor?.selectedRange()
            m.prepare(preview: true)
            guard let packet = m.pending, packet.main.local else { throw Problem("缺少离线请求") }
            if step == "withHistory" { precondition(packet.history.turns == history.turns) }
            let request = m.pendingTarget?.fragment ?? m.assembled
            if fragment { precondition(request == "整理" && packet.privacy.isolated) }
            if hasRequirements {
                precondition(assembled.contains("本次修改要求") && assembled.contains("只保留重点"))
            }
            m.cancelPreview()
            let known = settings.merging(["v4.preview": false, Disclosure.signature(packet): true]) { _, new in new }
            d.setVolatileDomain(known, forName: key)
            let digest = try LocalCache.digest(packet, scope: m.scope.uuidString + "|" + request)
            let output: String
            switch step {
            case "unchanged", "fragmentUnchanged": output = request
            case "bareDraft": output = current
            case "confirmedOnly": output = request.components(separatedBy: "\n本次修改要求：")[0]
            case "fragment": output = "按主题整理"
            default: output = result
            }
            let decision = step == "decisionOriginal" ? "原稿" : "初稿"
            m.cache.item = .init(
                key: digest, edit: .init(text: output, warnings: ["文字提醒"], decision: decision), date: Date())
            m.simulateKeyWindow = step != "inactive"
            wait(0.18)
            guard !NSApp.isActive, window.attachedSheet == nil, host.bounds.size == rect.size
            else { throw Problem("非预期主窗口，已停止") }
            switch step {
            case "shortcut":
                guard let editor = m.draftEditor, window.makeFirstResponder(editor),
                    let event = NSEvent.keyEvent(
                        with: .keyDown, location: .zero, modifierFlags: [.command],
                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                        context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
                        isARepeat: false, keyCode: 36),
                    window.performKeyEquivalent(with: event)
                else { throw Problem("工作台 ⌘↩ 未响应") }
            case "starButton":
                // Mist normally tracks a real pointer on mouse-up. Use its native
                // accessibility action so the user's mouse never enters the fixture.
                let center = NSPoint(x: 803, y: 80)
                guard let star = host.hitTest(host.convert(center, to: host.superview)) as? Mist,
                    star.accessibilityIdentifier() == "studio.star", star.group.opacity > 0.5,
                    star.accessibilityPerformPress() else { throw Problem("工作台星光不可用") }
            default: try click(host, x: 791, y: 623)
            }
            wait(0.25)
            guard !m.working, m.job == nil, !m.viewPreview, m.pending == nil, window.attachedSheet == nil,
                !NSApp.isActive, m.text == (noChange ? "" : output), owner.returnClipboard == nil, owner.returnExpiry == nil
            else { throw Problem("普通入口未完成 " + step + " " + m.notice) }
            if step == "inactive" {
                precondition(m.draft == current && m.assembled == request && m.starUndo == nil
                    && m.notice.contains("原稿已保留"))
            } else if noChange {
                precondition(m.draft == current && m.assembled == assembled && m.starUndo == nil
                    && !m.hasResult && m.log.isEmpty && m.resultID == id && m.notice.contains("原稿已保留"))
                if fragment { precondition(m.draftEditor?.selectedRange() == selection) }
            } else {
                precondition(m.draft == result && m.draftEditor?.string == result && m.canUndoDraft
                    && !m.showsResult && m.notice.isEmpty && m.log.isEmpty)
                if hasRequirements { precondition(m.direction.isEmpty && m.answers.isEmpty) }
                try click(host, x: 745, y: 80)
                try until { m.draftEditor?.string == current }
                precondition(m.draft == current && !m.canUndoDraft && !m.showsResult)
                if hasRequirements { precondition(m.assembled == request) }
            }
            print("PASS", step)
        }
    }
}
