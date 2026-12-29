import Foundation

@main enum QualityChecks {
    static func main() async throws {
        var counts = [String: Int](), failures = 0
        func test(_ group: String, _ label: String, _ ok: Bool) {
            let n = counts[group, default: 0] + 1
            counts[group] = n
            if !ok { failures += 1; print("FAIL", group, n, String(label.prefix(60))) }
        }
        func plan(_ s: String, _ speed: Speed = .smart) -> Plan { Plan.build(s, style: .smart, speed: speed) }
        // Each case has a concrete local expectation. No network or model oracle.
        for s in [
            "一米等于多少厘米？", "本月有多少天？", "能否用铅笔画？", "今天星期几？", "从哪里出发？", "高铁上能喝水吗？", "是否可以离线？", "水的沸点是多少？",
            "怎样拼这个字？", "海水咸吗？",
        ] {
            test("简单", s, plan(s).depth == .preserve)
        }
        for s in [
            "想旅游，做个攻略", "制定健身计划", "规划一下行程", "我需要一个学习计划", "安排一次聚会", "帮我做个方案设计", "给我路线", "推荐些书", "我想学一种乐器",
            "想做个新的东西",
        ] {
            let p = plan(s)
            test("模糊", s, p.depth == .clarify && p.instructions.contains("关键") && p.profile.isEmpty)
        }
        let multi: [(String, [Intent.Kind])] = [
            ("用简短的话比较跑步和游泳，告诉我哪个更适合长期坚持。", [.compare, .decide]),
            ("翻译这句话并总结要点", [.translate, .summary]), ("先评估难度再列出步骤", [.analyze, .organize]),
            ("查证来源再写一段摘要", [.research, .summary]), ("分析原因再制定计划", [.analyze, .plan]),
            ("先解释原理，再给代码", [.explain, .code]), ("排查报错，整理成清单", [.debug, .organize]),
            ("整理成表格再比较优缺点", [.organize, .compare]), ("写首诗并解释意象", [.create, .explain]),
            ("画一只猫，再创作故事", [.visual, .create]),
        ]
        for (s, tasks) in multi {
            let i = Intent(s); test("多意图", s, i.tasks.starts(with: tasks) && (!s.contains("简短") || i.brief))
        }
        for s in [
            "研究这个观点的证据", "为什么早起一定更健康？", "比较两种笔记法", "怎么选旅行路线？", "查证海报出处", "深入分析失眠原因", "验证结论是否成立", "评估两条路线的可行性",
            "查找数据来源，分析趋势", "哪个更适合长途跑步？",
        ] {
            let p = plan(s);
            test("分析", s, p.analysis && p.complex && p.depth == .reason && p.instructions.contains("待验证"))
        }
        for s in [
            "写一个睡前故事", "讲一段童话", "创作小说", "画一张海报", "续写开头", "给我一组分镜", "写首小诗", "构思奇幻角色", "虚构一颗星球", "角色扮演一棵树",
        ] {
            let p = plan(s, .deep); test("创作", s, p.style == .creative && !p.analysis && p.depth == .light)
        }
        let anchor = Turn(user: "新话题，我想练习折纸", assistant: "可选纸鹤或纸船。")
        let newer = Turn(user: "改为纸船", assistant: "可以。")
        let old = Turn(user: "纸船的历史", assistant: "介绍纸船。")
        for s in ["继续", "再深入一点", "全部按你的建议", "那就按你的建议", "换一种思路", "不要这个", "保留其他不变", "再优化一下", "第二个方案", "就选蓝色"] {
            let h = ContextRules.prepare([old, anchor, newer], draft: s, scope: .related)
            test(
                "连续追问", s,
                ContextRules.followUp(s) && h.turns == [anchor, newer]
                    && Plan.build(s, style: .smart, speed: .smart, history: h).depth == .clarify)
        }
        for s in [
            "新话题，继续说别的", "请翻译成英文：请他明天再来", "帮我润色：我同意刚才的意见", "用简短的话比较骑车和跑步，哪个更好", "什么是星云", "写一个童话", "解释海浪的形成",
            "独立问题，继续有什么含义？", "另一个问题，怎么翻译", "总结：之前我说错了",
        ] {
            test("短句独立", s, !ContextRules.followUp(s))
        }
        for s in [
            "解释下面的代码\n```swift\nlet a = 1\n```", "请说明 \u{60}x += 1\u{60} 的作用",
            "请读\n{\"items\":[1,2],\"ok\":true}", "解释 <root><a>hello</a></root>",
            "请看 https://example.org/a?b=c", "如何打开 /tmp/示例.json", "翻译「请保留这段话」", "解释 $$a^2+b^2=c^2$$",
            "说明下面的表格\n|a|b|\n|---|---|\n|x|y|", "核查原文\n“" + String(repeating: "原始材料", count: 3000) + "”",
        ] {
            let m = Material(s)
            let req = try Engine.request(s, style: .smart, key: "unit", id: UUID())
            let body = try JSONSerialization.jsonObject(with: req.httpBody!) as! [String: Any]
            let input = (body["messages"] as! [[String: String]])[1]["content"]!
            test(
                "原文保护", s,
                m.hasParts && m.restore(input) == s && m.restore(input + input) == nil
                    && m.restore("省略") == nil)
        }
        let risky = [
            ("请小王通知小李", "请小李通知小王"), ("如果预算够再买", "预算够了，买吧"), ("能不能线上开会", "直接线上开会"), ("尽量早点去", "必须早点去"),
            ("仅改标题", "改写全文"), ("先别取消场地", "取消场地"), ("支持这个提案", "反对这个提案"), ("分析可能性", "请直接执行"),
            ("时间暂定周末", "时间已确认"), ("帮我看看", "作为一名专家，帮我看看"),
        ]
        for (a, b) in risky { test("语义变化", a, !Audit.reasons(a, b, history: .empty("")).isEmpty) }
        let foreign: [(String, Intent.Kind)] = [
            ("Explain a solar eclipse", .explain), ("Compare tea and coffee", .compare),
            ("Plan a trip", .plan), ("Translate into French", .translate), ("请 debug 这段函数", .debug),
            ("Summarize the text", .summary), ("Write a poem about spring", .create),
            ("翻訳してください", .translate), ("Traduire ce texte", .translate), ("Draw a landscape", .visual),
        ]
        for (s, t) in foreign { test("多语言", s, Intent(s).tasks.first == t) }
        print(
            "离线样例", counts.keys.sorted().map { "\($0) \(counts[$0]!)" }.joined(separator: " · "),
            counts.values.reduce(0, +))
        precondition(counts.count == 10 && counts.values.allSatisfy { $0 >= 10 })
        let base = counts.values.reduce(0, +)
        func check(_ s: String, _ ok: Bool) { test("流程", s, ok) }
        let empty = History.empty("")
        func simulate(_ s: String, _ speed: Speed, _ replies: [String], repeated: Bool = false) async throws
            -> (EditOutcome, Int)
        {
            var n = 0
            let edit = try await Engine.pipeline(
                s, style: .smart, history: empty, speed: speed, repeated: repeated, maxCalls: replies.count
            ) { prev in
                precondition(n < replies.count && (n == 0 ? prev == nil : prev == replies[0]))
                defer { n += 1 }
                switch replies[n] {
                case "@timeout": throw URLError(.timedOut)
                case "@cancel": throw CancellationError()
                default: return replies[n]
                }
            }
            return (edit, n)
        }
        let simple = "帮我比较跑步和游泳，整理成表格。"
        check("简单比较控制篇幅", plan(simple).compactComparison && plan(simple).instructions.contains("少数比较维度"))
        check("详细分析保留深度", !plan("详细比较跑步和游泳").compactComparison && !plan(simple, .deep).compactComparison)
        check("不省略决策", !plan("比较两个方案并告诉我怎么选").compactComparison)
        let oversized = try await Engine.pipeline(simple, style: .smart, history: .empty(""), speed: .smart) { _ in
            "请用表格比较跑步和游泳。" + String(repeating: "比较身体负荷和场地需求。", count: 12)
        }
        check("长比较需核对", oversized.warnings.contains("改写扩展较多，请确认新增内容"))
        let d = "比较看书和听书", v = "请比较看书和听书。", z = "请比较看书和听书各自的优点。"
        for speed in [Speed.quick, .smart] {
            let (edit, n) = try await simulate(d, speed, [v])
            check(speed.title, edit.text == v && n == 1 && edit.warnings.isEmpty)
        }
        for (verdict, target, review) in [
            ("KEEP", v, false), ("ORIGINAL", d, false), ("REVISE\n" + z, z, false), ("REVISE\n必须比较", v, true),
            ("@timeout", v, true), ("格式错误", v, true),
        ] {
            let (e, n) = try await simulate(d, .deep, [v, verdict])
            check(verdict, n == 2 && e.text == target && review == !e.warnings.isEmpty)
        }
        let (unchanged, n) = try await simulate(d, .deep, [d]); check("无需复核", n == 1 && unchanged.text == d)
        do {
            _ = try await simulate(d, .deep, [v, "@cancel"]); check("取消失效", false)
        } catch is CancellationError { check("停止复核", true) }
        for (s, answer) in [
            ("为什么天蓝？", "因为散射。"), ("解释「原话」", "解释别的"), ("写个故事", "好的，这是故事。"), ("写篇短文", "[手机号]"),
            ("介绍天气", "REVISE\n写诗"),
        ] {
            let e = try? await simulate(s, .smart, [answer])
            check("拒绝 " + answer, e == nil)
        }
        let (e, _) = try await simulate(v, .smart, [z + "顺便逐条分析原因。"], repeated: true)
        check("重复优化抑制", e.text == v)
        let hypothesis = History(turns: [Turn(user: "如果我有 5000 元", assistant: "好的")], label: "")
        check("假设不当事实", !Audit.reasons("继续", "我的预算为 5000 元。", history: hypothesis).isEmpty)
        check("不自动反驳指定立场", !plan("站在支持方分析这件事").analysis)
        check("超长原稿不截断", (try? TextPolicy.validate(String(repeating: "甲", count: 16001))) == nil)
        check(
            "关闭上下文",
            HistoryOptions(enabled: false, automatic: false, scope: .ten).reason(draft: "继续", skip: false)
                != nil)
        struct Input: Decodable { let id: Int, mode: String, draft: String; let turns: [Turn]? }
        struct Reply: Decodable { let id: Int, text: String }
        let inputs = try JSONDecoder().decode(
            [Input].self, from: Data(contentsOf: URL(fileURLWithPath: "Tests/AB35.json")))
        let replies = try JSONDecoder().decode(
            [Reply].self, from: Data(contentsOf: URL(fileURLWithPath: "Tests/Replay35.json")))
        precondition(replies.count == 11 && Set(replies.map { $0.id }) == Set(1...12).subtracting([5]))
        print("以下为离线回放，用原候选模拟模型输出，深度复核模拟 KEEP")
        for r in replies {
            let item = inputs.first { $0.id == r.id }!
            let h = ContextRules.prepare(item.turns ?? [], draft: item.draft, scope: .related)
            let speed: Speed = item.mode == "deep" ? .deep : item.mode == "quick" ? .quick : .smart
            let source = Material(item.draft)
            let outcome = try await Engine.pipeline(item.draft, style: .smart, history: h, speed: speed) {
                prev in
                if prev != nil { return "KEEP" }
                return source.hasParts ? Material(r.text).masked : r.text
            }
            print("题", item.id, "选取", h.count, "轮", outcome.decision, outcome.warnings)
            let label = "回放 \(item.id)"
            switch item.id {
            case 9: check(label, outcome.warnings.contains(where: { $0.contains("收件人") }))
            case 11:
                check(
                    label,
                    h.count == 2 && outcome.warnings.contains(where: { $0.contains("假设数值") })
                        && outcome.warnings.contains(where: { $0.contains("核心对象") }))
                let req = try Engine.request(
                    item.draft, style: .smart, key: "unit", id: UUID(), history: h, speed: .deep,
                    review: r.text)
                let body = String(decoding: req.httpBody!, as: UTF8.self)
                check("复核收到具体风险类型", body.contains("假设数值") && body.contains("核心对象"))
            case 12: check(label, outcome.text == item.draft)
            case 6: check(label, h.count == 2 && outcome.text == r.text && outcome.warnings.isEmpty)
            default: check(label, outcome.text == r.text && outcome.warnings.isEmpty)
            }
        }
        for (a, b) in [
            ("张三通知李四", "请李四通知张三"), ("Alice tells Bob", "Bob tells Alice"), ("周五前反馈", "周五后反馈"),
            ("限制三句话", "限制五句话"), ("不要对外公开", "请公开"), ("If it rains, wait.", "It rains. Wait."),
            ("只改标点，其他不变", "改写内容"),
        ] {
            check(a, !Audit.reasons(a, b, history: empty).isEmpty)
        }
        let exact = Material("请翻译成法语：Good morning, world!")
        check(
            "冒号后保护",
            !exact.masked.contains("morning") && exact.restore(exact.masked) == "请翻译成法语：Good morning, world!")
        let num = try? await simulate("一加一等于多少？", .smart, ["2"])
        check("直接答题", num == nil)
        check("整段代码不串上文", !ContextRules.followUp("Explain this code.\n```js\nvar x = 3\n```"))
        check("英文独立改写", !ContextRules.followUp("Rewrite this: keep it short"))
        let full = try await simulate("说明「a」和「b」", .deep, ["请说明⟦QG0⟧和⟦QG1⟧。", "REVISE\n请说明⟦QG1⟧和⟦QG0⟧。"])
        check("复核调换保护片段", !full.0.warnings.isEmpty && full.0.text == "请说明「a」和「b」。")
        let secret = "oc_" + "sk_" + String(repeating: "A", count: 42)
        let blocked = try? await simulate(d, .deep, [v, "REVISE\n" + secret])
        check("复核凭据不得返回初稿", blocked == nil)
        print("流程检查", counts.values.reduce(0, +) - base, "失败", failures)
        if failures > 0 { exit(1) }
    }
}
