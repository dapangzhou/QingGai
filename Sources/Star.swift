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

struct DraftUndo {
    let scope: UUID
    let before: String
    let after: String
    var beforeID = UUID()
    var answers: [String: String] = [:]
    var direction = ""
    let created = Date()
    func matches(_ id: UUID, draft: String, now: Date = Date()) -> Bool {
        scope == id && (0..<600).contains(now.timeIntervalSince(created))
            && after.utf16.elementsEqual(draft.utf16)
    }
}

@MainActor extension StudioModel {
    func fillDraft(
        _ edit: EditOutcome, original: String, id: UUID, focused: Bool, review: Bool, preview: Bool
    ) -> Bool {
        guard scope == id, !working, page == 0, focused, !review, !preview,
            edit.warnings.isEmpty, !TextPolicy.sameContent(original, edit.text),
            draft.utf16.elementsEqual(original.utf16), (try? TextPolicy.validate(edit.text)) != nil
        else { return false }
        starUndo = DraftUndo(
            scope: scope, before: original, after: edit.text, beforeID: draftID,
            answers: answers, direction: direction)
        draft = edit.text
        notice = "已回填工作台草稿，可撤销。"
        return true
    }
    func undoStar() {
        guard let undo = starUndo, !working, undo.matches(scope, draft: draft),
            answers.values.allSatisfy({ TextPolicy.plain($0).isEmpty }), direction.isEmpty, !viewPreview, pending == nil
        else {
            starUndo = nil; notice = "草稿已变化或已过期，未覆盖。"; return
        }
        starUndo = nil; draft = undo.before; draftID = undo.beforeID
        answers = undo.answers; direction = undo.direction
        notice = "已还原工作台草稿。聊天输入框中的粘贴请用 ⌘Z 撤销。"
    }
}

@MainActor extension QingGai {
    func editorStar() {
        guard !paused, !writing, !comparing, running == nil, !studio.working, !studio.viewPreview else {
            return
        }
        guard !TextPolicy.plain(studio.draft).isEmpty else {
            studio.notice = "请先在工作台输入草稿，或从聊天应用的服务菜单打开选区。"; return
        }
        studio.prepare(
            force: true, skip: true,
            star: { [weak self] packet in
                self?.runStar(packet)
            })
    }
    func runStar(_ packet: Delivery) {
        let linked = studio.link != nil
        guard studio.pending?.confirmation == packet.confirmation, studio.returningFromDraft else { return }
        if (linked && !canOfferReturn) || keepResult || UserDefaults.standard.integer(forKey: "v4.write") == 3 {
            studio.run(packet)
            return
        }
        let before = studio.draft, id = studio.scope
        let completion: (EditOutcome) -> Void = { [weak self] edit in
            guard let self else { return }
            let ok = self.studio.fillDraft(
                edit, original: before, id: id,
                focused: NSApp.isActive && self.studioWindow?.isKeyWindow == true && !self.paused,
                review: self.keepResult, preview: UserDefaults.standard.integer(forKey: "v4.write") == 3)
            if !ok { self.studio.notice += " · 工作台原稿已保留" }
        }
        if linked {
            optimizeAndReturn(packet, beforeReturn: completion)
        } else {
            studio.run(packet, completion: completion)
        }
    }
}
