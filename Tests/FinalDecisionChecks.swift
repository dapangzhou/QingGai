import Foundation

#if !QINGGAI_TEST
    #error("Offline checks only")
#endif

// Simulated replies include a successful repair, an incorrect approval and an
// unavailable second pass. Exercise the same final decision for every speed.
@main enum FinalDecisionChecks {
    static func main() async throws {
        var count = 0, failures = 0
        func check(_ ok: Bool, _ label: String) {
            count += 1
            if !ok { failures += 1; print("FAIL", label) }
        }
        let empty = History.empty("离线")
        func run(
            _ draft: String, _ reply: String, _ review: String = "KEEP", speed: Speed = .deep,
            cap: Int = 2, error: Error? = nil
        ) async throws -> EditOutcome {
            var calls = 0
            let result = try await Engine.pipeline(
                draft, style: .smart, history: empty, speed: speed, maxCalls: cap
            ) { first in
                calls += 1
                if first == nil { return reply }
                precondition(first == reply)
                if let error { throw error }
                return review
            }
            let expected = speed == .quick || cap == 1 ? 1 : 2
            check(calls == expected, "请求次数 \(calls)/\(expected) " + draft)
            return result
        }

        let draft = "请核对预算 350 元。", bad = "请检查预算 530 元。", good = "请检查预算 350 元。"
        func protected(_ outcome: EditOutcome, _ original: String) {
            check(outcome.keepsOriginal && outcome.text == original, "原稿保护 " + outcome.decision + outcome.text)
        }
        for speed in [Speed.quick, .smart, .deep] {
            for cap in [1, 2] {
                let result = try await run(draft, bad, speed: speed, cap: cap)
                protected(result, draft)
                check(result.warnings.first?.contains("保留原稿") == true, "判定原因")
            }
        }
        for verdict in ["ORIGINAL", "???", "REVISE\n", "REVISE\n核对预算 3500 元。"] {
            protected(try await run(draft, bad, verdict), draft)
        }
        for error in [ReviewUnavailable() as Error, URLError(.timedOut), URLError(.networkConnectionLost)] {
            protected(try await run(draft, bad, error: error), draft)
            let valid = try await run(draft, good, error: error)
            check(!valid.keepsOriginal && valid.text == good, "复核失败时正常初稿仍可用")
        }
        for error in [CancellationError() as Error, URLError(.cancelled)] {
            do {
                _ = try await run(draft, bad, error: error)
                check(false, "取消后仍返回结果")
            } catch is CancellationError { check(true, "取消") }
        }
        let repaired = try await run(draft, bad, "REVISE\n" + good)
        check(!repaired.keepsOriginal && repaired.text == good, "允许复核纠正错误初稿")
        let changed = try await run(draft, good, "REVISE\n" + bad)
        check(changed.text == good || (changed.keepsOriginal && changed.text == draft), "复核引入新错误")
        for (a, b) in [
            ("比较 Nova 和 Atlas。", "请对比 Nova 与 Vega。"),
            ("草拟一封邮件，不要发送。", "拟好邮件，立即发送。"),
            ("核对苹果 12 元、香蕉 20 元。", "请核对香蕉12元、苹果20元。"),
            ("请核对 15 分钟的超时设置。", "请核对 15 秒的超时设置。"),
            ("核对型号 \u{60}LX12\u{60} 的预算 350 元。", "请检查型号 ⟦QG0⟧ 的预算 530 元。"),
            ("把英文术语翻译成通俗中文。", "请把英文术语改写成通俗中文。"),
            ("请翻译成中文。", "这是一句中文。"),
        ] {
            protected(try await run(a, b, speed: .quick), a)
        }
        for (a, b) in [
            ("预算 2 万元。", "预算为 20,000 元。"),
            ("请比较 Nova 和 Atlas。", "请对比 Atlas 与 Nova。"),
            ("草拟一封邮件，不要发送。", "请起草邮件，先别发送。"),
            ("把配置字段翻译成通俗中文说明。", "请把配置字段改写成简洁易懂的中文说明。"),
        ] {
            let result = try await run(a, b, speed: .quick)
            check(!result.keepsOriginal && result.text == b, "误拒 " + b)
        }
        let decide = "把对比方案写清楚，A-17 和 A-18 各列至少 3 条，不要替我选，也不要发布。"
        let compare = "请对比 A-17 和 A-18，各列至少 3 条，别替我做出选择，也不要发布。"
        for extra in ["如给出推荐结论，请说明依据。", "并给出首选方案。", "最后推荐其中一项。"] {
            protected(try await run(decide, compare + extra, speed: .quick), decide)
        }
        for (q, expects) in [
            (decide, true), ("对比一下，别帮我选。", true),
            ("比较这两种办法，请给出推荐方案，但别替我做决定。", false),
            ("先推荐一个，但不要替我选。", false), ("引用“不要替我选”，谈谈意思。", false),
            ("别替我选题，推荐一个播客。", false), ("要不要替我选？", false),
        ] {
            let req = try Engine.request(q, style: .smart, key: "", id: UUID(), history: empty)
            check(String(decoding: req.httpBody!, as: UTF8.self).contains("用户保留决定权") == expects, "决策权范围 " + q)
        }
        for b in [compare, compare + "请不要给出推荐方案。", compare + "如需比较，不用给出首选方案。"] {
            let out = try await run(decide, b, speed: .quick)
            check(out.text == b && !out.keepsOriginal, "保留原有决定权 " + b)
        }
        let recommend = "比较两套做法，给个推荐方案和理由，但不要替我选。"
        let recommendationRequest = try Engine.request(recommend, style: .smart, key: "", id: UUID(), history: empty)
        let requestBody = String(decoding: recommendationRequest.httpBody!, as: UTF8.self)
        check(requestBody.contains("保留推荐请求") && !requestBody.contains("默认主动补全"), "保留推荐和决定权")
        let quote = "请按预算 200 元拟一则通知。"
        for text in ["请按预算“300 元”拟一则通知。", "请按预算「300 元」拟一则通知。"] {
            for speed in [Speed.quick, .deep] {
                protected(try await run(quote, text, speed: speed), quote)
            }
        }
        let opaque = try await run(
            "控制在100字以内，润色：原稿有200字。", "请用一百字以内润色以下内容。⟦QG0⟧", speed: .quick)
        check(opaque.text == "请用一百字以内润色以下内容。原稿有200字。", "原材料数字不参与硬条件判断")
        check(Guidance.local("谢谢")?.keepsOriginal == true, "本机保留也是原稿")
        print("最终决定、调用次数与取消", count, "失败", failures)
        if failures > 0 { exit(1) }
    }
}
