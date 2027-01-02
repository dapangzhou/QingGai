import AppKit

// Synthetic text, volatile preferences and in-memory cache only. No live model or saved library.
@main @MainActor enum ConfirmationChecks {
    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let defaults = UserDefaults.standard
        let domain = UserDefaults.argumentDomain
        let saved = defaults.volatileDomain(forName: domain)
        defer { defaults.setVolatileDomain(saved, forName: domain) }
        var service = ModelService(.custom)
        service.address = "http://127.0.0.1:12345/v1"; service.model = "demo"
        var other = ModelService(.custom)
        other.address = "http://127.0.0.1:23456/v1"; other.model = "review"
        let list = ServiceList(profiles: [service, other], selected: service.id)
        let settings: [String: Any] = [
            ServiceList.key: try JSONEncoder().encode(list),
            "v4.privacy": 0, "v4.mask": false, "v4.single": false, "v4.routing": 0,
            "v4.preview": true, "v4.noClarify": true, "v4.route.review": "",
            "disableProfile3": false, Profile.general.key: "偏好冬青",
            "noHistory": false, "historyScope": 3, "alwaysHistory": true, "blockedTerms3": "",
            "approach3": 0, "v4.days": 0, "v4.learn": false,
        ]
        var config = settings
        func apply() { defaults.setVolatileDomain(config, forName: domain) }
        apply()
        var count = 0, failed = 0
        func check(_ ok: Bool, _ label: String) {
            count += 1
            if !ok { print("FAIL", label); failed += 1 }
        }
        let draft = "请按之前的要求整理学习计划。"
        let history = History(turns: [.init(user: "上文山楂", assistant: "答复玉兰")], label: "模拟")
        let a = Notebook(title: "甲", note: "项目黄杨")
        var b = a; b.id = UUID(); b.title = "乙"
        let library = LocalLibrary(books: [a, b], preferences: ["资料偏好白杨"])
        let m = StudioModel()
        func reset(_ h: History = .empty("无上文")) {
            config = settings; apply()
            m.reset(draft, history: h); m.mode = .standard; m.target = "通用"; m.speed = .deep
            m.library.loadFixture(library); m.library.selected = a.id
        }
        func preview() throws -> Delivery {
            m.prepare(preview: true)
            guard let p = m.pending, m.viewPreview else { throw Problem("预览未生成 " + m.notice) }
            return p
        }
        // A hit lets us exercise real confirmation synchronously. A stale packet must never reach it.
        func confirm(_ label: String, allowed: Bool = false, _ change: () throws -> Void) throws {
            reset(history)
            let packet = try preview()
            let key = try LocalCache.digest(packet, scope: m.scope.uuidString + "|" + m.assembled)
            m.cache.item = .init(
                key: key, edit: .init(text: "缓存命中", warnings: [], decision: "模拟"), date: Date())
            try change(); apply()
            m.run(packet, force: false)
            check(
                (m.text == "缓存命中") == allowed && !m.working && !m.viewPreview && m.pending == nil
                    && m.previewText.isEmpty && !m.notice.isEmpty, label)
        }
        try confirm("未变化", allowed: true) {}
        try confirm("仅改外观", allowed: true) { config["mist.noGlass"] = true }
        try confirm("未使用的偏好", allowed: true) { config[Profile.creative.key] = "其他写法" }
        try confirm("其他项目变化", allowed: true) {
            var copy = library; copy.books[1].note = "无关"; m.library.loadFixture(copy)
        }
        try confirm("改名不会改变接收方", allowed: true) {
            var copy = list; copy.profiles[0].name = "另一个名称"
            config[ServiceList.key] = try JSONEncoder().encode(copy)
        }
        try confirm("修改原稿") { m.draft += "改动" }
        try confirm("隐私收紧") { config["v4.privacy"] = PrivacyLevel.isolated.rawValue }
        try confirm("关闭全局上文") { config["noHistory"] = true }
        try confirm("缩小上文范围") { config["historyScope"] = 1 }
        try confirm("排除上文") { m.references = .empty("已排除") }
        try confirm("更换同长度上文") {
            m.references = .init(turns: [.init(user: "上文山茶", assistant: "答复玉兰")], label: "模拟")
        }
        try confirm("切换同要求项目") { m.library.selected = b.id }
        try confirm("更新项目要求") {
            var copy = library; copy.books[0].note = "新要求"; m.library.loadFixture(copy)
        }
        try confirm("新增项目保护词") {
            var copy = library; copy.books[0].terms = "白杨"; m.library.loadFixture(copy)
        }
        try confirm("删除本机偏好") {
            var copy = library; copy.preferences = []; m.library.loadFixture(copy)
        }
        try confirm("停用偏好") { config["disableProfile3"] = true }
        try confirm("偏好更改") { config[Profile.general.key] = "偏好天蓝" }
        try confirm("新增敏感词命中补充信息") { config["blockedTerms3"] = "黄杨" }
        try confirm("更换服务") {
            var copy = list; copy.selected = other.id
            config[ServiceList.key] = try JSONEncoder().encode(copy)
        }
        try confirm("原服务更换模型") {
            var copy = list; copy.profiles[0].model = "demo2"
            config[ServiceList.key] = try JSONEncoder().encode(copy)
        }
        try confirm("指定其他复核服务") { config["v4.route.review"] = other.id.uuidString }
        try confirm("更换目标") { m.target = "Codex" }
        try confirm("更换优化模式") { m.speed = .quick }
        try confirm("更换表达方式") { config["approach3"] = Style.creative.rawValue }
        try confirm("只许一次") { config["v4.single"] = true }

        for option in ["noHistory", "historyScope"] {
            reset(history)
            if option == "noHistory" { config[option] = true } else { config[option] = 1 }
            apply()
            let p = try preview()
            check(p.history.count == 0 && !m.previewText.contains("上文山楂"), "预览前 " + option)
        }
        for key in ["noHistory", "blockedTerms3", "disableProfile3", "v4.route.review", ServiceList.key] {
            reset(history); let p = try preview()
            switch key {
            case "blockedTerms3": config[key] = "黄杨"
            case "v4.route.review": config[key] = other.id.uuidString
            case ServiceList.key:
                config[key] = try JSONEncoder().encode(ServiceList(profiles: [], selected: nil))
            default: config[key] = true
            }
            apply()
            for step: String? in [nil, "请整理学习计划。"] {
                check(
                    (try? p.request(UUID(), key: "", second: step)) == nil,
                    "请求构造 " + key + (step == nil ? " 初稿" : " 复核"))
            }
        }
        reset()
        m.reset("帮我买一台电脑。")
        m.answers["最主要的用途？"] = "学习"
        m.answers["可接受的价格范围？"] = "不超过 4200 元"
        let first = m.assembled
        m.text = "请帮我选择学习用的电脑。"
        m.direction = "更简洁"
        m.revise(original: true)
        check(
            m.previewText.contains("4200") && m.previewText.contains("学习") && m.previewText.contains("更简洁"),
            "原稿重试保留已确认回答和本次要求")
        check(
            m.assembled.components(separatedBy: "4200").count == 2 && m.assembled.hasPrefix(first), "补充只出现一次")
        print("首组确认、重试和请求范围", count, "项，失败", failed)

        #if !QINGGAI_BASE25
        func closePreview() {
            m.pending = nil; m.viewPreview = false; m.previewText = ""
        }
        func display(_ value: String, _ warning: String? = nil, source: StudioModel.Source = .draft) throws {
            guard let packet = m.pending else { throw Problem("未预览 " + m.notice) }
            let raw = try packet.envelope.restore(packet.envelope.body)
            m.showResult(
                .init(text: value, warnings: warning.map { [$0] } ?? [], decision: "模拟"),
                raw: raw, source: source, packet: packet)
            closePreview()
        }
        reset()
        let cachePlan = try preview()
        let cacheKey = try LocalCache.digest(cachePlan, scope: m.scope.uuidString + "|" + m.assembled)
        m.cache.item = .init(
            key: cacheKey, edit: .init(text: "受限结果", warnings: [], decision: "模拟"), date: Date())
        config["blockedTerms3"] = "受限结果"; apply()
        m.run(cachePlan, force: false)
        check(m.text.isEmpty && m.cache.item == nil && !m.working, "新增保护词命中缓存结果")
        reset()
        m.draft = "帮我买一台电脑。"
        let budget = "可接受的价格范围？"
        m.answers[budget] = "不超过 4200 元"
        let initial = m.assembled
        _ = try preview()
        try display("学习用的电脑", "核对价格")
        m.direction = "更简洁"
        m.revise(original: false)
        check(m.previewText.contains("学习用的电脑") && m.previewText.contains("更简洁"), "调整使用结果")
        closePreview()
        check(m.assembled.hasPrefix(initial) && m.answers[budget] != nil, "取消调整不覆盖带回答的草稿")
        m.revise(original: false)
        try display("简洁版", source: .result)
        m.direction = ""
        check(m.base == "学习用的电脑\n本次修改要求：更简洁" && m.original == initial, "版本的比较基准和原稿分开")
        m.draft = "请整理旅行计划。"
        _ = try preview()
        try display("旅行版本")
        check(m.original == "请整理旅行计划。" && m.answers.isEmpty, "新稿不附带旧回答")
        let prior = m.log.first { $0.text == "学习用的电脑" }!
        m.restoreVersion(prior.id)
        check(
            m.text == "学习用的电脑" && m.base == initial && m.original == initial
                && m.notice.contains("核对价格") && m.draft == "请整理旅行计划。", "切换保留草稿、原稿和核对提醒")
        check(m.log.first?.text == "旅行版本" && !m.log.contains(where: { $0.id == prior.id }), "切回前保留当前结果")
        m.direction = "保留预算"; m.revise(original: true)
        check(
            m.previewText.contains("4200") && !m.previewText.contains("更简洁") && m.previewText.contains("保留预算")
                && !m.previewText.contains("旅行计划"), "旧版本只重试自己的原稿和补充")
        closePreview()
        m.clearTemporaryRecords()
        check(
            !m.hasSource && m.log.isEmpty && m.text == "学习用的电脑" && m.base == m.draft
                && m.original == m.draft && !m.notice.contains("价格"), "清除后旧结果不再冒用当前原稿")
        m.revise(original: true)
        check(m.pending == nil, "清除后不能恢复旧原稿")
        m.revise(original: false)
        check(m.previewText.contains("学习用的电脑") && !m.previewText.contains("4200"), "清除后仍可调整现有文字")
        try display("新调整", source: .result)
        check(m.hasSource && m.original == "学习用的电脑", "清除后基于当前文字重新开始")
        reset()
        for i in 0..<9 {
            m.showResult(.init(text: "版本\(i)", warnings: [], decision: "模拟"), raw: "原稿\(i)", source: .draft)
        }
        check(m.log.map(\.text) == (3...7).reversed().map { "版本\($0)" }, "最多保留五个先前版本")
        m.reset("帮我买一台电脑。")
        m.answers[budget] = "不超过 4200 元"; m.direction = "按预算分组"
        let previous = m.assembled
        let fill = EditOutcome(text: "请推荐学习用的电脑。", warnings: [], decision: "模拟")
        let ok = m.fillDraft(
            fill, original: m.draft, id: m.scope, focused: true, review: false, preview: false)
        m.direction = ""
        check(ok && m.answers.isEmpty && m.draft == fill.text, "回填不重复拼接回答")
        m.undoStar()
        check(m.assembled == previous && m.starUndo == nil, "撤销恢复确认要求和调整方向")
        _ = m.fillDraft(fill, original: m.draft, id: m.scope, focused: true, review: false, preview: false)
        m.direction = "新要求"; m.undoStar()
        check(m.direction == "新要求" && m.draft == fill.text, "撤销不覆盖新要求")
        // Follow the star's actual order. showResult associates the result with a draft before filling it.
        for linked in [false, true] {
            reset(history)
            let source = "帮我买一台电脑。"
            m.draft = source
            if linked { m.link = SelectionLink(pid: 5, bundle: "com.openai.codex", source: source) }
            let entry = linked ? "选区" : "普通"
            m.answers[budget] = "4200 元"
            _ = try preview(); try display(fill.text)
            check(
                m.fillDraft(fill, original: source, id: m.scope, focused: true, review: false, preview: false),
                entry + "确认后回填")
            m.undoStar()
            m.answers[budget] = "3600 元"; m.revise(original: true)
            check(
                m.previewText.contains("3600") && !m.previewText.contains("4200"),
                entry + "撤销后重试使用新预算")
            check(
                m.pending?.privacy.isolated == linked && m.pending?.history.count == (linked ? 0 : 1)
                    && m.pending?.guide.preferences == !linked, entry + "撤销后重试保持原范围")
            closePreview()
            m.answers = [:]; m.revise(original: true)
            check(
                m.pending != nil && !m.previewText.contains("3600") && !m.previewText.contains("4200"),
                entry + "撤销后清空回答不会恢复旧预算")
            closePreview()
            // Re-entering identical text is a new draft, unlike undoing a verified fill.
            m.draft = "请整理旅行计划。"; m.draft = source; m.answers[budget] = "3600 元"
            m.revise(original: true)
            check(
                m.previewText.contains("4200") && !m.previewText.contains("3600"),
                entry + "换稿后重新输入相同文字不合并原稿")
            closePreview()
        }
        reset()
        m.draft = "帮我买一台电脑。"; m.answers[budget] = "4200 元"
        _ = try preview(); try display(fill.text)
        _ = m.fillDraft(fill, original: m.draft, id: m.scope, focused: true, review: false, preview: false)
        m.clearTemporaryRecords(); m.undoStar(); m.revise(original: true)
        check(
            m.starUndo == nil && m.draft == fill.text && m.answers.isEmpty && m.pending == nil,
            "清除临时版本后不能用撤销或原稿重试恢复旧回答")
        reset(history)
        m.mode = .isolated
        config["v4.single"] = true; config["v4.mask"] = true; apply()
        _ = try preview(); try display("临时结果")
        m.mode = .standard; config = settings; apply()
        m.revise(original: true)
        check(
            m.pending?.privacy.isolated == true && m.pending?.cap == 1 && m.pending?.maskRequested == true
                && m.pending?.history.count == 0 && !m.previewText.contains("冬青")
                && !m.previewText.contains("白杨"),
            "重试不恢复上文、偏好、多次调用和未脱敏状态")
        closePreview()
        reset(history)
        _ = try preview(); try display("上文版")
        m.references = History(turns: [.init(user: "新上文", assistant: "未选择")], label: "变更")
        m.revise(original: true)
        check(m.pending == nil && m.notice.contains("上文"), "重试时不引入不同的上文")
        m.references = .empty("已排除")
        m.revise(original: true)
        check(m.pending?.history.count == 0, "主动排除可收紧上文")
        closePreview()
        reset()
        config["v4.route.backup"] = other.id.uuidString; apply()
        m.prepare(preview: true, override: other)
        let backup = m.pending!
        check(backup.main == other && backup.cap == 1 && !backup.guide.preferences, "备用模型需单独确认")
        config["v4.route.backup"] = ""; apply()
        check((try? backup.preview()) == nil, "撤销备用配置不得沿用旧确认")
        reset()
        let date = Date()
        var retry = RetryScope(PrivacyPolicy(.standard, project: nil), previous: nil)
        let part = " 🌿选区 "
        try retry.rememberClarification(from: part, to: part + "\n预算 4200 元", at: date)
        let inherit = RetryScope(retry.privacy, previous: retry)
        check(
            (try? inherit.clarified(part, at: date.addingTimeInterval(599)))?.contains("4200") == true,
            "重试携带回答")
        check((try? inherit.clarified(part, at: date.addingTimeInterval(600))) == nil, "回答到期停止")
        check((try? inherit.clarified(part, at: date.addingTimeInterval(-5))) == nil, "时间异常停止")
        check((try? inherit.clarified("其他选区", at: date)) == nil, "选区文字变化停止")
        reset()
        m.draft = "帮我选购一台电脑。"; m.answers[budget] = "4200 元"
        _ = try preview(); try display("已带预算的结果")
        m.answers[budget] = "3600 元"; m.revise(original: true)
        check(m.previewText.contains("3600") && !m.previewText.contains("4200"), "同一稿的最新确认覆盖旧回答")
        try display("最新预算", source: .original)
        m.answers = [:]; m.revise(original: true)
        check(!m.previewText.contains("3600") && !m.previewText.contains("4200"), "同一稿撤销回答后不恢复")
        closePreview()
        reset()
        let discarded = try preview()
        m.clearTemporaryRecords()
        let newer = try preview()
        let currentKey = try LocalCache.digest(newer, scope: m.scope.uuidString + "|" + m.assembled)
        m.cache.item = .init(
            key: currentKey, edit: .init(text: "新预览", warnings: [], decision: "测试"), date: Date())
        m.run(discarded, force: false)
        check(m.text.isEmpty && m.viewPreview && m.pending != nil, "过期确认不吞掉新预览")
        m.run(newer, force: false)
        check(m.text == "新预览" && m.pending == nil && !m.viewPreview, "新预览可以正常确认")
        m.text = "手动改稿"
        m.run(newer, force: false)
        check(m.text == "手动改稿", "同一确认只能使用一次")
        reset(history)
        let stable = try preview()
        let keys = try Set((0..<12).map { _ in try LocalCache.digest(stable, scope: "fixture") })
        let previews = try Set((0..<12).map { _ in try stable.preview() })
        check(keys.count == 1 && previews.count == 1, "上文的嵌套正文与缓存键稳定")
        let sameScope = try LocalCache.digest(stable, scope: "fixture")
        let otherScope = try LocalCache.digest(stable, scope: "other")
        check(sameScope != otherScope, "不同文稿作用域不复用")
        print("确认、重试、记录与撤销", count, "项，失败", failed)
        #endif
        if failed > 0 { exit(1) }
    }
}
