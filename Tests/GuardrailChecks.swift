import Foundation

// All completions are local fixtures. The same checks must run before and after KEEP/REVISE.
@main enum GuardrailChecks {
    static func main() async throws {
        var count = 0, failures = 0
        func check(_ ok: Bool, _ label: String) {
            count += 1
            if !ok { failures += 1; print("FAIL", label) }
        }
        func evaluate(
            _ draft: String, _ reply: String, speed: Speed = .smart, turns: [Turn] = [],
            verdict: String = "KEEP", cap: Int = 2
        ) async throws -> EditOutcome {
            var calls = 0
            let out = try await Engine.pipeline(
                draft, style: .smart, history: History(turns: turns, label: "模拟"),
                speed: speed, maxCalls: cap
            ) { first in
                calls += 1
                return first == nil ? reply : verdict
            }
            precondition(calls <= (speed == .quick ? 1 : cap))
            return out
        }
        let unsafe = [
            ("比较 Nova 与 Atlas 的使用体验。", "比较 Nova 与 Orion 的使用体验。"),
            ("项目代号青松，保留代号。", "项目代号白松，请保留代号。"),
            ("请整理青松项目的下一版说明。", "请整理白松项目的下一版说明。"),
            ("只提出建议，先不要直接修改现有代码。", "仅提出建议，禁止直接修改现有代码。"),
            ("请比较 ChatGPT 和 Codex 的使用体验。", "请比较 ChatGPT 和 Gemini 的使用体验。"),
            ("请比较晨星和北辰的使用体验。", "请比较晨星和北斗的使用体验。"),
            ("请比较 Atlas 和 Vega。", "请比较 Atlas、Vega 和 Nova。"),
            ("请整理甲款 12 元、乙款 20 元的报价。", "请整理乙款 12 元、甲款 20 元的报价。"),
            ("核对苹果 12 元、香蕉 20 元。", "请核对香蕉12元、苹果20元。"),
            ("请检查枫叶的下一版。", "请检查枫林的下一版。"),
            ("请审阅星桥，给出改进建议。", "请审阅星河，给出改进建议。"),
            ("只需提供改进建议。", "请应用补丁并修改文件。"),
            ("按优先级列出问题，给出修改位置和验证步骤。", "列出问题，给出修改位置和验证步骤。"),
            ("核对红款 8 套，蓝款 16 套。", "核对蓝款 8 套，红款 16 套。"),
            ("甲方 7 万元，乙方 9 万元。", "乙方 7 万元，甲方 9 万元。"),
            ("请核对电池容量 50 kWh。", "请核对电池容量 50 Wh。"),
            ("请核对功率 85 kW。", "请核对功率 85 kWh。"),
            ("请核对容量 100 mAh。", "请核对容量 100 Ah。"),
            ("只需审阅并提出建议。", "请审阅并直接修改文件。"),
            ("请审阅轻改，给出修改建议。", "请审阅轻改，修改源代码并验证。"),
            ("必须在周五交付。", "尽量在周五交付。"),
            ("交付必须按时，包装尽量简单。", "交付尽量按时，包装必须简单。"),
            ("审查报价不代表我是买方。", "审查报价不代表我是卖方。"),
            ("请列出甲款 15 元、乙款 18 元。", "请列出丙款 15 元、乙款 18 元。"),
            ("帮我检查这个报价，不代表我是买方。", "请检查这个报价，我不是买方。"),
            ("不代表我们是卖方。", "我们就是卖方。"),
            ("先给总体结论，再列问题和建议。", "先列问题和建议，再给总体结论。"),
            ("请针对星桥的下一轮迭代提出建议。", "请针对星河的下一轮迭代提出建议。"),
            ("按优先级排序，说明修改位置、改法和验证方式。", "按优先级排序，说明修改位置和改法。"),
            ("说明信息缺口，禁止推测。", "禁止推测。"),
        ]
        for (a, b) in unsafe {
            for speed in [Speed.quick, .smart, .deep] {
                let out = try await evaluate(a, b, speed: speed)
                check(out.text == a || !out.warnings.isEmpty, speed.title + " " + b)
            }
        }
        for (a, b) in [
            ("请比较 Alpha 和 Beta 的差别。", "请对比 Alpha 与 Beta 的差异。"),
            ("请对比宁波和苏州的气候。", "请比较宁波与苏州两地的气候。"),
            ("产品代号为初夏，保留代号。", "请保留产品代号初夏。"),
            ("比较 Nova 和 Atlas 的使用体验。", "请对比 Nova 与 Atlas 的使用体验。"),
            ("请整理甲款 12 元、乙款 20 元的报价。", "请整理报价，甲款12元、乙款20元。"),
            ("电量 1.2 kWh。", "请确认电量 1.2kWh。"),
            ("必须在周五交付。", "务必在周五交付。"),
            ("交付必须按时，包装尽量简单。", "请务必按时交付，包装尽量简单。"),
            ("核对报价不代表我是买方。", "请核对报价，这不代表我是买方。"),
            ("请审阅并提出修改建议。", "请审阅后给出改进建议。"),
            ("先给结论，再列问题和建议。", "先给出总体结论，再逐项说明问题和建议。"),
            ("请针对星桥的下一轮迭代提出建议。", "请为星桥的下一轮迭代提供建议。"),
        ] {
            let r = try await evaluate(a, b)
            check(r.text == b && r.warnings.isEmpty, "误判 " + b + r.warnings.joined())
        }
        let good = "请比较 Nova 与 Atlas 的使用体验。"
        let bad = unsafe[0]
        let changed = try await evaluate(bad.0, good, speed: .deep, verdict: "REVISE\n" + bad.1)
        check(changed.text != bad.1 || !changed.warnings.isEmpty, "复核引入错误")
        let fixed = try await evaluate(bad.0, bad.1, verdict: "REVISE\n" + good)
        check(fixed.text == good && fixed.warnings.isEmpty, "复核重新检查已纠正的版本")
        let one = try await evaluate(bad.0, bad.1, cap: 1)
        check(!one.warnings.isEmpty || one.text == bad.0, "强制单次")
        let follow = "那就按这个写，其他不变。"
        let h = Turn(user: "草拟通知，地点和时间先留空。", assistant: "图书馆，下午。")
        let newTime = Turn(user: "时间改为下午。", assistant: "地点就写图书馆。")
        let newPlace = Turn(user: "地点改为图书馆。", assistant: "好的。")
        let safe = "请草拟通知，时间改为下午，地点留空，其他不变。"
        let filled = "请草拟通知，时间改为下午，地点写图书馆，其他不变。"
        for value in ["地点待定", "地点先问用户", "地点写图书馆", "地点留空，地点写图书馆", "地点不要留空"] {
            let r = try await evaluate(
                follow, safe.replacingOccurrences(of: "地点留空", with: value), turns: [h, newTime])
            check(r.text == follow && r.warnings.first?.contains("留空") == true, "继承 " + value)
        }
        for turns in [[h, newTime, newPlace], [newTime], [Turn]()] {
            let r = try await evaluate(follow, filled, turns: turns)
            check(r.text == filled && r.warnings.isEmpty, "新指令、未勾选或无上文 " + r.warnings.joined())
        }
        let retained = try await evaluate(follow, safe, turns: [h, newTime])
        check(retained.text == safe && retained.warnings.isEmpty, "部分覆盖 " + retained.warnings.joined())
        for command in ["地点不再留空，改为图书馆。", "取消地点留空，地点定为图书馆。", "撤销地点留空要求，地点填图书馆。"] {
            let r = try await evaluate(
                follow, filled, turns: [h, newTime, Turn(user: command, assistant: "好的。")])
            check(r.text == filled && !r.warnings.contains(where: { $0.contains("留空") }), "明确撤销 " + command)
        }
        let inherited = History(turns: [h, newTime], label: "勾选")
        let request = try Engine.request(follow, style: .smart, key: "", id: UUID(), history: inherited)
        check(String(decoding: request.httpBody!, as: UTF8.self).contains("留空是一项明确要求"), "请求继承留空")
        check(!BlankFields("新话题，请写通知。", history: inherited).active, "换话题")
        var mask = TurnMask(inherited); mask.selected = [1]
        let remaining = try mask.filter(inherited)
        check(!BlankFields(follow, history: remaining).active, "已取消勾选")
        for text in [
            "地点改为图书馆？", "地点改为图书馆吗", "地点改为图书馆，行吗？", "地点改成图书馆的话会如何？", "地点是否改为图书馆？", "如果地点改为图书馆呢？",
            "暂时不要把地点改为图书馆。", "建议地点改为图书馆，尚未确认。",
        ] {
            let ambiguous = History(turns: [h, newTime, .init(user: text, assistant: "好")], label: "测试")
            check(BlankFields(follow, history: ambiguous).lost(in: filled), "未明确撤销 " + text)
        }
        let revised = try await evaluate(
            follow, safe, speed: .deep, turns: [h, newTime], verdict: "REVISE\n" + filled)
        check(revised.text != filled, "复核不得重新填写")
        for draft in [
            "请检查报价，不代表我是买方。", "请解释 PPT 是什么意思。", "比较购买与租赁。", "解释旅行的含义。", "审阅这份旅游攻略。",
            "分析“帮我买台电脑”这句话。", "请不要帮我做 PPT。", "我想买一台办公电脑，预算 5000 元。",
        ] { check(Question.ask(draft).isEmpty, "多问 " + draft) }
        for (draft, n) in [("帮我买一台电脑。", 2), ("规划一次旅行。", 1), ("做个 PPT。", 2)] {
            check(Question.ask(draft).count == n, "漏问 " + draft)
        }
        let slides = Question.ask("制作一份介绍旅游行业的 PPT，给同事看。")
        check(slides.isEmpty, "制作旅游主题演示无需问行程长短")
        print("保真、留空和澄清", count, "失败", failures)
        if failures > 0 { exit(1) }
    }
}
