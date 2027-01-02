import AppKit
import SwiftUI

#if !QINGGAI_TEST
    #error("Only for the offline workbench")
#endif

// Optional, on a Mac with a window server. Keep our fixture out of the way and
// dispatch events solely to its attached sheet. No system-wide input or clipboard.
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
            "blockedTerms3": "", "disableProfile3": true, "v4.noClarify": true,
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
        for step in ["cancel", "exclude", "accept", "change", "star", "again", "linkedOnly"] {
            let exclude = step == "exclude"
            m.reset(current, history: exclude ? history : .empty("无上文"))
            if step == "linkedOnly" {
                m.link = SelectionLink(pid: 0, bundle: "com.openai.codex", source: current, now: 1)
            }
            if step == "star" { owner.editorStar() } else { m.prepare(preview: true) }
            guard let p = m.pending, m.viewPreview, p.main.local else { throw Problem("未生成离线预览") }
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
            let pos = content.convert(NSPoint(x: point, y: 428), to: nil)
            for action in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                guard
                    let event = NSEvent.mouseEvent(
                        with: action, location: pos, modifierFlags: [],
                        timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: sheet.windowNumber, context: nil, eventNumber: 1, clickCount: 1,
                        pressure: 1)
                else { throw Problem("无法创建测试窗口内事件") }
                sheet.sendEvent(event)
            }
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
    }
}
