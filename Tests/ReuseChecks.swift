import AppKit

#if !QINGGAI_TEST
    #error("ReuseChecks requires the offline QINGGAI_TEST build")
#endif

// Exercise the same default run(_:) used after a preview. Only synthetic drafts and memory fixtures.
@main @MainActor enum ReuseChecks {
    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let defaults = UserDefaults.standard, domain = UserDefaults.argumentDomain
        let saved = defaults.volatileDomain(forName: domain)
        defer { defaults.setVolatileDomain(saved, forName: domain) }
        var service = ModelService(.custom)
        service.address = "http://127.0.0.1:12345/v1"; service.model = "reuse"
        let settings: [String: Any] = [
            ServiceList.key: try JSONEncoder().encode(ServiceList(profiles: [service], selected: service.id)),
            "v4.privacy": PrivacyLevel.local.rawValue, "v4.routing": 0, "v4.route.review": "",
            "v4.mask": false, "v4.single": false, "v4.noClarify": true, "v4.preview": false,
            "noHistory": false, "alwaysHistory": true, "historyScope": 3, "disableProfile3": true,
            "blockedTerms3": "", "v4.days": 0, "v4.learn": false, "v4.write": 0, "review": false,
        ]
        defaults.setVolatileDomain(settings, forName: domain)
        let m = StudioModel()
        let draft = "请整理学习笔记。", direction = "按主题分类"
        let history = History(turns: [.init(user: "上文山楂", assistant: "回答玉兰")], label: "模拟")
        let safe = EditOutcome(text: "请按主题整理学习笔记。", warnings: [], decision: "初稿")
        let warning = "请核对保留范围"
        let flagged = EditOutcome(text: safe.text, warnings: [warning], decision: "初稿待核对")
        let date = Date().addingTimeInterval(-30)
        var checks = 0, failures = 0
        func check(_ ok: Bool, _ label: String) {
            checks += 1
            if !ok { print("FAIL", label); failures += 1 }
        }
        func reset(_ h: History = .empty("无上文"), page: Int = 1, preview: Bool = false) {
            var config = settings
            config["v4.preview"] = preview
            defaults.setVolatileDomain(config, forName: domain)
            m.reset(draft, tab: page, history: h); m.speed = .deep; m.target = "通用"
        }
        func pending() throws -> Delivery {
            guard m.viewPreview, let p = m.pending, p.main == service, p.review == service,
                p.main.local, !m.previewText.isEmpty, !m.working, m.job == nil
            else { throw Problem("离线预览未就绪 " + m.notice) }
            return p
        }
        func seed(_ p: Delivery, _ edit: EditOutcome) throws {
            let key = try LocalCache.digest(p, scope: m.scope.uuidString + "|" + m.assembled)
            m.cache.item = .init(key: key, edit: edit, date: date)
        }
        func closed(_ p: Delivery) -> Bool {
            !m.working && m.job == nil && !m.viewPreview && m.pending == nil && !m.starPreview
                && m.previewText.isEmpty && !Disclosure.allowed(p)
        }
        func shown(_ p: Delivery, _ edit: EditOutcome) -> Bool {
            closed(p) && m.page == 0 && m.text == edit.text && m.outcome?.warnings == edit.warnings
                && m.outcome?.decision == edit.decision && m.cache.item?.date == date && m.log.isEmpty
                && m.resultNote.contains(edit.decision)
                && edit.warnings.allSatisfy { m.resultNote.contains($0) }
        }

        // Both explicit preview and first-use disclosure use the default run.
        reset()
        m.prepare(preview: true)
        let ordinary = try pending()
        try seed(ordinary, flagged)
        m.run(ordinary)
        check(shown(ordinary, flagged) && !m.canAdopt && m.draft == draft, "预览复用保留警告并返回编辑页")
        check(m.notice.contains("复用") && m.resultIsCurrent, "显示复用状态并保留原稿关联")

        reset(history)
        m.direction = direction
        m.prepare()
        let withHistory = try pending()
        check(withHistory.history.turns == history.turns && m.previewText.contains("上文山楂"), "携带选中的上文")
        try seed(withHistory, flagged)
        var callbacks = 0
        m.run(withHistory) { edit in
            callbacks += 1
            check(shown(withHistory, flagged) && edit.warnings == [warning], "附上文回调收到完整结果")
            check(m.direction == direction && m.base == m.assembled, "回调结束前仍可核对修改要求")
        }
        check(callbacks == 1 && m.direction.isEmpty && !m.canAdopt, "附上文确认只回调一次")

        // Same prepare options as editorStar(). Focus is a fixture, not a live AppKit event.
        for edit in [flagged, safe] {
            reset(page: 0, preview: true)
            m.direction = direction
            let id = m.draftID, scope = m.scope
            var early = false, filled = false
            m.prepare(force: true, star: { _ in early = true })
            let star = try pending()
            check(m.starPreview && !early, "星光等待预览确认")
            try seed(star, edit)
            callbacks = 0
            m.run(star) { result in
                callbacks += 1
                check(shown(star, edit) && result.warnings == edit.warnings, "星光回调保留警告和编辑页状态")
                filled = m.fillDraft(
                    result, original: draft, id: scope, focused: true, review: false, preview: false)
            }
            check(callbacks == 1 && m.direction.isEmpty && closed(star), "星光复用只回调一次")
            check(filled && m.draft == safe.text && m.starUndo?.direction == direction, "星光回填可撤销")
            check(!m.showsResult && m.outcome?.warnings == edit.warnings, "不重复展示结果，保留主动核对的依据")
            let previous = m.resultID
            let unchanged = EditOutcome(text: "\n" + safe.text + " ", warnings: [], decision: "初稿")
            let kept = EditOutcome(text: draft, warnings: [], decision: "原稿")
            for noChange in [unchanged, kept] {
                m.prepare(force: true, star: { _ in early = true })
                let again = try pending()
                try seed(again, noChange)
                callbacks = 0
                m.run(again) { _ in callbacks += 1 }
                check(closed(again) && callbacks == 0 && m.draft == safe.text && m.text == safe.text
                    && m.resultID == previous && m.isFilled && m.canUndoDraft && m.log.isEmpty
                    && m.starUndo?.direction == direction && !m.showsResult,
                    "连续优化未改稿时保留上次结果与唯一撤销")
            }
            m.undoStar()
            check(m.draft == draft && m.draftID == id && m.direction == direction && !m.canUndoDraft,
                "撤销恢复原稿身份和要求且不能重复")
        }

        reset(page: 0)
        m.reset("你好！")
        m.prepare(force: true, star: { _ in callbacks += 1 })
        check(!m.hasResult && !m.viewPreview && m.pending == nil && m.notice.contains("未调用模型")
            && callbacks == 0, "本机保留问候时不产生结果或多余确认")
        m.prepare(preview: true)
        check(m.viewPreview && m.pending != nil, "本机保留仍可主动预览")
        m.cancelPreview()

        reset(page: 0)
        m.link = SelectionLink(pid: 0, bundle: "com.openai.codex", source: "较早的选区")
        m.direction = direction
        m.showResult(safe, raw: draft, source: .draft)
        m.text = "上一版的手动编辑"
        let existing = m.resultID
        m.prepare(preview: true)
        let linked = try pending()
        try seed(linked, .init(text: draft, warnings: [], decision: "初稿"))
        callbacks = 0
        m.run(linked) { _ in callbacks += 1 }
        check(closed(linked) && callbacks == 0 && m.resultID == existing && m.log.isEmpty
            && m.text == "上一版的手动编辑" && m.resultWasEdited && m.direction == direction
            && m.showsResult && m.notice.contains("上一版"), "选区返回裸稿不触发复制或覆盖手动结果")
        let ticket = SelectionReturn(scope: m.scope, raw: m.assembled, clipboard: 1)
        check(!ticket.allowed(scope: m.scope, draft: m.assembled,
            output: .init(text: safe.text, warnings: [], decision: "原稿"), clipboard: 1,
            focused: true, review: false, writeMode: 0), "保留原稿的决定禁止自动复制")

        for change in ["上文", "修改要求", "目标", "保护词"] {
            reset(history)
            m.prepare(preview: true)
            let p = try pending()
            try seed(p, safe)
            switch change {
            case "上文":
                m.references = History(turns: [.init(user: "上文山茶", assistant: "回答玉兰")], label: "模拟")
            case "修改要求": m.direction = direction
            case "目标": m.target = "Codex"
            default:
                var config = settings; config["blockedTerms3"] = "按主题"
                defaults.setVolatileDomain(config, forName: domain)
            }
            callbacks = 0
            m.run(p) { _ in callbacks += 1 }
            check(
                closed(p) && callbacks == 0 && m.text.isEmpty && m.draft == draft && !m.notice.isEmpty,
                change + "变化拒绝复用")
            if change == "保护词" { check(m.cache.item == nil, "新保护词命中缓存时清除结果") }
        }

        reset()
        m.prepare(force: true, preview: true)
        let stale = try pending()
        m.cancelPreview()
        m.prepare(preview: true)
        let latest = try pending()
        try seed(latest, safe)
        let preview = m.previewText
        callbacks = 0
        m.run(stale) { _ in callbacks += 1 }
        check(
            m.viewPreview && m.pending?.confirmation == latest.confirmation && m.previewText == preview
                && m.text.isEmpty && callbacks == 0 && !m.working && m.job == nil, "过期确认保留新预览")
        m.run(latest) { _ in callbacks += 1 }
        check(shown(latest, safe) && callbacks == 1, "取消重生成后普通预览仍可复用")
        m.text = "手动改稿"
        m.run(latest) { _ in callbacks += 1 }
        check(m.text == "手动改稿" && callbacks == 1 && closed(latest), "重复确认不覆盖用户编辑")
        print("工作台预览与星光复用", checks, "项，失败", failures)
        if failures > 0 { throw Problem("复用检查未通过") }
    }
}
