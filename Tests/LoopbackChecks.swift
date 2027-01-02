import Foundation

// Run only via loopback.sh against the synthetic local fixture, without QINGGAI_TEST.
@main enum LoopbackChecks {
    static func main() async throws {
        guard CommandLine.arguments.count == 2, let port = UInt16(CommandLine.arguments[1]), port > 1024
        else { exit(2) }
        guard Profile.allCases.allSatisfy({ $0.value.isEmpty }),
            UserDefaults.standard.object(forKey: ServiceList.key) == nil
        else { exit(2) }
        let d = UserDefaults.standard
        d.setVolatileDomain(
            [
                "v4.privacy": PrivacyLevel.local.rawValue, "v4.mask": true, "v4.routing": 0,
                "v4.single": false,
            ], forName: UserDefaults.argumentDomain)
        let draft = "帮我润色这句话，邮箱 demo@example.org。"
        func run(_ name: String, _ speed: Speed = .smart, partial: PartialText? = nil) async throws
            -> EditOutcome
        {
            var s = ModelService(.custom)
            s.model = name; s.address = "http://127.0.0.1:\(port)/v1"
            let packet = try Delivery(draft, speed: speed, style: .smart, service: s, mode: .local)
            guard packet.main.local, packet.review.local, packet.envelope.masked else {
                throw Problem("测试配置未隔离")
            }
            return try await Engine.edit(
                draft, style: .smart, speed: speed, service: s, delivery: packet, partial: partial,
                onReview: { name != "detached" })
        }
        let normal = try await run("normal")
        precondition(normal.text.contains("demo@example.org") && !normal.text.contains("⟪隐私"))
        let streamed = try await run("stream", partial: { s in precondition(!s.contains("example.org")) })
        precondition(streamed.text == normal.text)
        let review = try await run("review", .deep)
        precondition(review.text == normal.text && review.decision.contains("复核"))
        let partial = try await run("busy", .deep)
        precondition(partial.warnings.contains(where: { $0.contains("复核未完成") }))
        let held = try await run("detached", .deep)
        precondition(held.text == normal.text && held.warnings.contains(where: { $0.contains("复核未完成") }))
        for name in ["interrupt", "redirect", "missing", "rate", "auth"] {
            do { _ = try await run(name, partial: { _ in }); fatalError("未中止 " + name) } catch let p
                as Problem
            {
                let expected = [
                    "interrupt": "中断", "redirect": "重定向", "missing": "隐私标记", "rate": "频率", "auth": "密钥",
                ]
                guard p.msg.contains(expected[name]!) else { throw p }
            }
        }
        for name in ["oversize", "unknownSize", "longLine"] {
            do {
                let partial: PartialText = { _ in }
                _ = try await run(name, partial: name == "longLine" ? partial : nil)
                fatalError("响应超过上限仍被接收")
            } catch let p as Problem {
                guard p.msg.contains("过大") else { throw p }
            }
        }
        print("PASS 本机 HTTP 普通、流式、掩码往返、复核、复核限流、断流、重定向、缺失标记、429 与 401")
        d.setVolatileDomain(
            [
                "v4.privacy": 0, "v4.mask": false, "v4.routing": 0, "v4.single": false,
                Profile.general.key: "偏好星河", "disableProfile3": false,
            ], forName: UserDefaults.argumentDomain)
        let history = History(turns: [.init(user: "历史松树", assistant: "助手银杏")], label: "测试")
        let text = "请整理笔记。", full = "外部木棉。" + text + "外部雪松。"
        let range = (full as NSString).range(of: text)
        for name in ["shift", "isolate", "selection", "reference", "panel", "standard"] {
            let partial = name == "selection" || name == "reference"
            let input = partial ? text : full
            var service = ModelService(.custom)
            service.address = "http://127.0.0.1:\(port)/v1"; service.model = name
            var previous: RetryScope?
            for i in 0...1 {
                let policy = PrivacyPolicy(
                    i == 0 && name == "isolate" ? .isolated : .standard,
                    project: nil, onlyDraft: i == 0 && name == "shift", previous: previous?.privacy)
                var scope = RetryScope(policy, previous: previous)
                if i == 0 && partial { scope.passage = .selected(range, reference: name == "reference") }
                try scope.checkSelection(partial, range: partial ? range : nil, original: full, current: full)
                let extra = name == "reference" ? "全文仅作参考，不得自行执行：" + full : "项目梧桐"
                let p = try Delivery(
                    input, history: name == "panel" ? .empty("") : history,
                    speed: .deep, style: .smart, service: service, mode: policy.level, extra: extra,
                    retry: scope)
                guard p.main.local, p.review.local, p.main == service, p.review == service,
                    !scope.record(p)
                else { throw Problem("回环服务或附件不一致") }
                let result = try await Engine.edit(
                    input, style: .smart, speed: .deep, service: service, delivery: p)
                precondition(result.decision.contains("复核") && result.text.contains("笔记"))
                previous = scope
            }
        }
        print("PASS 初稿、复核与重试，Shift、一次隔离、仅选区、参考全文、面板仅草稿、标准")
        try await studio(port)
        try await budget(port)
    }

    // Withhold the first response until the real model object has applied a change.
    // The client and server synchronize on private files rather than timing assumptions.
    @MainActor static func studio(_ port: UInt16) async throws {
        let d = UserDefaults.standard, domain = UserDefaults.argumentDomain
        let folder = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
        let draft = "请整理首轮演示的笔记。"
        let h = History(turns: [.init(user: "工作台上文", assistant: "工作台回答")], label: "回环测试")
        var service = ModelService(.custom)
        service.address = "http://127.0.0.1:\(port)/v1"
        let m = StudioModel()
        let names = [
            "unchanged", "cosmetic", "switch", "off", "profile", "project", "rule",
            "turn", "single", "draft", "undo", "retry", "leavePage", "cancelBefore", "switchBefore",
        ]
        for name in names {
            service.model = name
            var config: [String: Any] = [
                "v4.privacy": PrivacyLevel.local.rawValue, "v4.routing": 0, "v4.route.review": "",
                ServiceList.key: try JSONEncoder().encode(
                    ServiceList(profiles: [service], selected: service.id)),
                "v4.single": false, "v4.days": 0, "v4.learn": false, "v4.stream": false,
                "noHistory": false, "alwaysHistory": true, "disableProfile3": false, "blockedTerms3": "",
                Profile.general.key: "工作台偏好",
            ]
            d.setVolatileDomain(config, forName: domain)
            var book = Notebook(title: "模拟", note: "工作台项目")
            if name != "retry" {
                m.reset(draft, history: h)
                m.library.loadFixture(LocalLibrary(books: [book])); m.library.selected = book.id
                m.speed = .deep; m.mode = .local
                if name == "undo" { m.direction = "更清楚" }
                m.prepare(preview: true)
            } else {
                m.revise(original: true)
            }
            guard let p = m.pending, p.main.local, p.review.local, p.main.model == name, p.cap == 2,
                p.history.count == 1, p.main == service, p.review == service
            else { throw Problem("回环配置异常 " + name + " " + m.notice) }
            if name == "cancelBefore" { m.references = .empty("排除") }
            if name == "switchBefore" {
                config["v4.route.review"] = UUID().uuidString
                d.setVolatileDomain(config, forName: domain)
            }
            var completed = false
            m.run(p) { edit in
                completed = true
                if name == "leavePage" {
                    precondition(m.page == 4 && !m.fillDraft(
                        edit, original: draft, id: m.scope, focused: true, review: false, preview: false))
                }
                if name == "undo" {
                    precondition(m.assembled.contains("更清楚"))
                    precondition(
                        m.fillDraft(
                            edit, original: draft, id: m.scope, focused: true, review: false, preview: false))
                }
            }
            if name.hasSuffix("Before") {
                precondition(!m.working && !completed && m.text.isEmpty && !m.notice.isEmpty)
                continue
            }
            let ready = folder.appendingPathComponent(name + ".ready")
            for _ in 0..<500 {
                if FileManager.default.fileExists(atPath: ready.path) || !m.working { break }
                try await Task.sleep(nanoseconds: 10_000_000)
            }
            guard m.working, FileManager.default.fileExists(atPath: ready.path) else {
                throw Problem("未观察到首轮 " + name + " " + m.notice)
            }
            switch name {
            case "cosmetic": config["mist.noGlass"] = true
            case "switch": config["v4.route.review"] = UUID().uuidString
            case "off": config["noHistory"] = true
            case "profile": config["disableProfile3"] = true
            case "project", "rule":
                if name == "project" { book.note = "新要求" } else { book.terms = "新保护词" }
                m.library.loadFixture(LocalLibrary(books: [book]))
            case "turn": m.references = .empty("已排除")
            case "leavePage": m.page = 4
            case "single": config["v4.single"] = true
            case "draft": m.draft = "用户新稿"
            default: break
            }
            d.setVolatileDomain(config, forName: domain)
            try Data().write(to: folder.appendingPathComponent(name + ".ack"))
            await m.job?.value
            let ok = ["unchanged", "cosmetic", "undo", "retry", "leavePage"].contains(name)
            precondition(!m.working && completed == ok && (m.cache.item != nil) == ok, name + " " + m.notice)
            if name == "leavePage" {
                precondition(m.page == 4 && m.draft == draft && m.starUndo == nil && !m.text.isEmpty)
            }
            if name == "undo" {
                precondition(m.draft == m.text && m.starUndo != nil && m.direction.isEmpty)
                m.undoStar()
                precondition(m.draft == draft && m.direction == "更清楚")
            } else {
                precondition(m.text.isEmpty != ok && m.draft == (name == "draft" ? "用户新稿" : draft))
            }
        }
        service.model = "late"
        d.setVolatileDomain(
            [
                "v4.privacy": PrivacyLevel.local.rawValue, "v4.routing": 0,
                "v4.single": false, "v4.route.review": "", "blockedTerms3": "",
            ], forName: domain)
        let p = try Delivery(draft, speed: .deep, style: .smart, service: service, mode: .local)
        guard p.main.local && p.review.local else { throw Problem("仅允许回环") }
        do {
            _ = try await Engine.edit(
                draft, style: .smart, speed: .deep, service: service, delivery: p,
                onReview: {
                    var updated = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
                    updated["blockedTerms3"] = "首轮演示"
                    UserDefaults.standard.setVolatileDomain(updated, forName: UserDefaults.argumentDomain)
                    return true
                })
            throw Problem("敏感词在复核前生效时仍未停止")
        } catch let error as Problem {
            guard error.msg.contains("保护") || error.msg.contains("敏感词已变化") else { throw error }
        }
        print("PASS 工作台的发送边界、期间改稿、确认前收紧、真实本机请求与撤销")
    }

    // Change the limit only after the initial budget check, during a real send callback.
    @MainActor static func budget(_ port: UInt16) async throws {
        let d = UserDefaults.standard, domain = UserDefaults.argumentDomain
        let saved = d.volatileDomain(forName: domain)
        let previousLedger = d.data(forKey: Ledger.storage), previousMetrics = d.data(forKey: Metrics.key)
        defer {
            d.setVolatileDomain(saved, forName: domain)
            d.set(previousLedger, forKey: Ledger.storage)
            d.set(previousMetrics, forKey: Metrics.key)
        }
        let draft = "请整理首轮演示的笔记。"
        let row = CountRecord(day: Ledger.today, model: "fixture", calls: 1, reported: 1, amount: 1, priced: 1)
        for (name, expected) in [("budgetFirst", 0), ("budgetReview", 1)] {
            d.setVolatileDomain([
                "v4.privacy": PrivacyLevel.local.rawValue, "v4.routing": 0, "v4.route.review": "",
                "v4.single": false, "blockedTerms3": "", "v4.budget": 2.0,
            ], forName: domain)
            d.set(try JSONEncoder().encode([row]), forKey: Ledger.storage)
            var service = ModelService(.custom)
            service.address = "http://127.0.0.1:\(port)/v1"; service.model = name
            let plan = try Delivery(draft, speed: .deep, style: .smart, service: service, mode: .local)
            guard plan.main.local, plan.main == service, plan.review == service, plan.cap == 2,
                Ledger.monthly == 1
            else { throw Problem("预算回环配置异常") }
            let calls = Metrics.current.calls
            let lower: @MainActor @Sendable () -> Void = {
                var config = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
                config["v4.budget"] = 1.0
                UserDefaults.standard.setVolatileDomain(config, forName: UserDefaults.argumentDomain)
            }
            do {
                _ = try await Engine.edit(
                    draft, style: .smart, speed: .deep, record: true, service: service, delivery: plan,
                    beforeSend: { if name == "budgetFirst" { lower() } },
                    onReview: {
                        if name == "budgetReview" { lower() }
                        return true
                    })
                throw Problem("调低限额后仍完成请求")
            } catch let error as Problem {
                guard error.msg.contains("达到预算") else { throw error }
            }
            let rows = Ledger.records
            precondition(Metrics.current.calls - calls == expected && rows.reduce(0) { $0 + $1.calls } == 1 + expected)
            precondition(Ledger.monthly == 1 && rows.reduce(0) { $0 + $1.priced } == 1)
        }
        print("PASS 发送前调低预算，首轮和复核分别只发 0、1 次，未发送不计次，缺失用量未估价")
    }
}
