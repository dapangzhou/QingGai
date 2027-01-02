import AppKit

#if !QINGGAI_TEST
    #error("PreviewActionChecks must run with the offline QINGGAI_TEST engine")
#endif

// No workbench window, live selection, pasteboard access or transport. These checks exercise
// the model and action handlers. SwiftUI sheet dismissal and real focus require a separate UI run.
@main @MainActor enum PreviewActionChecks {
    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let d = UserDefaults.standard, domain = UserDefaults.argumentDomain
        let saved = d.volatileDomain(forName: domain)
        defer { d.setVolatileDomain(saved, forName: domain) }
        var service = ModelService(.custom)
        service.model = "preview-action"; service.address = "http://127.0.0.1:12345/v1"
        let settings: [String: Any] = [
            ServiceList.key: try JSONEncoder().encode(ServiceList(profiles: [service], selected: service.id)),
            "v4.privacy": PrivacyLevel.local.rawValue, "v4.routing": 0, "v4.route.review": "",
            "v4.preview": true, "v4.single": false, "v4.mask": false,
            "v4.learn": false, "v4.days": 0, "disableProfile3": true, "blockedTerms3": "",
            "noHistory": false, "alwaysHistory": true, "historyScope": 3,
        ]
        func configure(review: Bool = false, write: Int = 0) {
            var config = settings
            config["review"] = review; config["v4.write"] = write
            d.setVolatileDomain(config, forName: domain)
        }
        configure()
        let owner = QingGai(), draft = "请整理这次学习笔记。"
        let m = owner.studio
        let link = SelectionLink(pid: 0, bundle: "com.openai.codex", source: draft, now: 100)
        let edit = EditOutcome(text: "请按主题整理这次学习笔记。", warnings: [], decision: "初稿")
        var checks = 0
        func expect(_ ok: Bool, _ label: String) throws {
            checks += 1
            guard ok else { throw Problem("预览操作检查失败 · " + label + " · " + m.notice) }
        }
        func reset(linked: Bool = false) {
            configure()
            m.reset(draft); m.speed = .deep; m.target = "通用"
            if linked { m.link = link }
        }
        func pending(star: Bool) throws -> Delivery {
            guard let packet = m.pending, m.viewPreview, m.starPreview == star, !m.previewText.isEmpty,
                packet.main == service, packet.review == service, packet.main.local, !m.working, m.job == nil
            else { throw Problem("虚构预览未生成 " + m.notice) }
            return packet
        }
        func starPreview() throws -> Delivery {
            owner.editorStar()
            let p = try pending(star: true)
            let key = try LocalCache.digest(p, scope: m.scope.uuidString + "|" + m.assembled)
            m.cache.item = .init(key: key, edit: edit, date: Date())
            return p
        }
        func closed() -> Bool {
            !m.working && m.job == nil && m.pending == nil && m.previewText.isEmpty
                && !m.starPreview && !m.viewPreview && m.returningFromDraft
        }

        // Between selectAction and onDismiss the sheet is closing, but the packet still owns its source.
        reset()
        m.showResult(.init(text: "先前结果", warnings: [], decision: "初稿"), raw: draft, source: .draft)
        m.showResult(edit, raw: draft, source: .draft)
        guard let previous = m.log.first else { throw Problem("缺少先前结果") }
        let p = try starPreview()
        let id = m.resultID, scope = m.scope, body = m.previewText
        m.viewPreview = false
        m.prepare(preview: true)
        m.revise(original: false)
        owner.editorStar()
        try expect(
            m.pending?.confirmation == p.confirmation && m.starPreview && m.returningFromDraft
                && !m.viewPreview && m.previewText == body, "关闭中重复操作不替换确认或来源")
        m.answer("补充要求", "加入新内容")
        m.restoreVersion(previous.id)
        m.changeProject(UUID())
        try expect(
            m.answers.isEmpty && m.resultID == id && m.text == edit.text && m.scope == scope
                && m.library.selected == nil && m.pending?.confirmation == p.confirmation,
            "关闭中不能改补充、版本或项目")
        m.cancelPreview()
        try expect(closed() && m.text == edit.text && m.draft == draft, "取消保留草稿和结果")
        m.restoreVersion(previous.id)
        try expect(m.resultID != id && m.text == previous.text, "取消后恢复版本可用")

        // A cleared or previously accepted confirmation must not claim a newer, identical preview.
        reset()
        let discarded = try starPreview()
        m.viewPreview = false
        m.clearTemporaryRecords()
        try expect(closed() && m.cache.item == nil, "清除时撤销待确认操作")
        let current = try starPreview()
        let currentBody = m.previewText
        try expect(discarded.confirmation != current.confirmation, "同文重新预览单独确认")
        var callbacks = 0
        m.run(discarded) { _ in callbacks += 1 }
        owner.runStar(discarded)
        owner.optimizeAndReturn(discarded)
        try expect(
            m.pending?.confirmation == current.confirmation && m.previewText == currentBody
                && m.viewPreview && m.starPreview && m.text.isEmpty && callbacks == 0,
            "过期确认和回填、返回入口均不吞掉新预览")
        m.viewPreview = false
        m.run(current) { _ in callbacks += 1 }
        try expect(closed() && callbacks == 1 && m.text == edit.text, "本次确认只完成一次")
        m.text = "手动修改"
        let next = try starPreview()
        m.run(current) { _ in callbacks += 1 }
        owner.runStar(current)
        owner.optimizeAndReturn(current)
        try expect(
            m.pending?.confirmation == next.confirmation && m.viewPreview && callbacks == 1
                && m.text == "手动修改", "重复确认保留手动修改和下次预览")
        m.cancelPreview()

        // Restrict the action after preparing it. A plain cache hit has no failed-fill notice.
        for (linked, review, write) in [
            (false, true, 0), (false, false, 3), (true, true, 0), (true, false, 2), (true, false, 3),
        ] {
            reset(linked: linked)
            let star = try starPreview()
            try expect(owner.canOfferReturn == linked && m.returningFromDraft, "草稿预览的初始返回范围")
            m.viewPreview = false
            configure(review: review, write: write)
            try expect(!owner.canOfferReturn, "收紧设置不提供选区返回")
            owner.runStar(star)
            try expect(
                closed() && m.text == edit.text && m.draft == draft && m.starUndo == nil
                    && m.notice.contains("复用")
                    && m.notice.contains("工作台原稿已保留") == (linked && write == 2)
                    && owner.returnClipboard == nil && owner.returnExpiry == nil && !Disclosure.allowed(star),
                "仅预览不会覆盖，隐私优先不复制返回，后台工作台保留原稿")
        }
        reset(linked: true)
        let selected = try starPreview()
        try expect(
            selected.privacy.isolated && selected.history.count == 0 && !selected.guide.preferences,
            "选区来源与聊天和偏好隔离")
        configure(write: 2)
        owner.optimizeAndReturn(selected)
        try expect(
            closed() && m.text.isEmpty && m.draft == draft && m.notice.contains("返回设置"),
            "明确返回在设置收紧后取消")

        // The sheet's plain optimization branch calls run directly, even if return is now permitted.
        reset(linked: true)
        configure(review: true)
        let optimizeOnly = try starPreview()
        try expect(!owner.canOfferReturn, "仅优化时不能返回")
        m.viewPreview = false
        configure()
        try expect(owner.canOfferReturn, "放宽设置后可提供新返回操作")
        m.run(optimizeOnly)
        try expect(
            closed() && m.text == edit.text && m.draft == draft && m.starUndo == nil
                && owner.returnClipboard == nil && owner.returnExpiry == nil, "仅优化分支保持原动作")

        for original in [true, false] {
            reset(linked: true)
            m.showResult(edit, raw: draft, source: .draft)
            m.revise(original: original)
            let revision = try pending(star: false)
            try expect(!m.returningFromDraft && owner.canOfferReturn, "原稿重试或结果调整不属于当前草稿返回")
            owner.runStar(revision)
            try expect(
                m.pending?.confirmation == revision.confirmation && m.viewPreview && !m.working,
                "星光不能认领重试预览")
            owner.optimizeAndReturn(revision)
            try expect(
                closed() && m.draft == draft && m.text == edit.text && m.notice.contains("返回设置"),
                "选区重试不自动返回")
        }

        // Test the identity predicate in isolation. The synthetic PID is never looked up.
        func source(_ pid: pid_t, _ app: String, _ text: String, _ time: TimeInterval) -> SelectionLink {
            SelectionLink(pid: pid, bundle: app, source: text, now: time)
        }
        try expect(link.identifies(source(0, link.bundle, draft, 100)), "同一选区来源")
        try expect(
            !link.identifies(nil) && !link.identifies(source(1, link.bundle, draft, 100))
                && !link.identifies(source(0, "com.openai.chat", draft, 100)), "来源消失或应用变化")
        try expect(
            !link.identifies(source(0, link.bundle, draft + "新", 100))
                && !link.identifies(source(0, link.bundle, draft, 101)), "改选文字或重新导入")
        try expect(
            owner.studioWindow == nil && owner.returnClipboard == nil && owner.returnExpiry == nil,
            "未打开工作台或启动返回操作")

        // A known route should not trigger another sheet. A cached result exercises the
        // real button handler without a live key window, AX writes or remote requests.
        reset()
        let allowed = try starPreview()
        m.cancelPreview()
        var known = settings
        known["v4.preview"] = false
        known["review"] = false; known["v4.write"] = 0
        known[Disclosure.signature(allowed)] = true
        d.setVolatileDomain(known, forName: domain)
        try expect(!Disclosure.requiresConfirmation(allowed), "熟悉的接收方不反复确认")
        try expect(Disclosure.requiresConfirmation(allowed, changed: true), "发送范围变化仍须确认")
        owner.editorStar()
        try expect(closed() && m.text == edit.text && m.draft == draft && m.starUndo == nil
            && m.notice.contains("原稿已保留"), "已确认的普通优化无弹窗，离屏不回填")
        m.prepare(preview: true)
        try expect(m.viewPreview && !m.starPreview, "主动预览不改为直接回填")
        m.cancelPreview()
        known[Disclosure.signature(allowed)] = false
        d.setVolatileDomain(known, forName: domain)
        owner.editorStar()
        try expect(m.viewPreview && m.starPreview && !m.working, "首次接收方等待授权")
        m.cancelPreview()
        print("预览确认、星光仅优化和选区来源", checks, "项，失败 0")
    }
}
