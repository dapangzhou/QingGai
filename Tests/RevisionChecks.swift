import Foundation

@main enum RevisionChecks {
    static func main() async throws {
        var count = 0, failures = 0
        func check(_ ok: Bool, _ label: String) {
            count += 1
            if !ok { failures += 1; print("FAIL", label) }
        }
        func edit(
            _ draft: String, _ reply: String, _ history: History = .empty(""),
            speed: Speed = .smart, verdict: String = "KEEP"
        ) async throws -> (EditOutcome, Int) {
            var calls = 0
            let result = try await Engine.pipeline(draft, style: .smart, history: history, speed: speed) {
                first in
                calls += 1
                return first == nil ? reply : verdict
            }
            return (result, calls)
        }
        for (draft, reply) in [
            ("写通知，地点先留空", "请写通知，时间先留空，地点待定。"),
            ("写通知，地点先留空", "写通知，地点先留空，地点填入图书馆。"),
            ("写通知，地点先留空", "写通知，地点先留空，向用户确认地点。"),
            ("写通知，地点先留空", "请写通知，地点不要留空。"),
            ("写通知，地点不要留空", "请写通知，地点留空。"),
            ("请把联系人和邮箱留空", "请把邮箱留空，联系人写待定。"),
            ("联系人、邮箱都留空", "联系人先留空，邮箱待补充。"),
            ("备注空着，日期留空", "日期留空，备注请提供。"),
            ("地址栏位保持空白", "地址待确认。"),
            ("集合地点留空", "解散地点留空。"),
            ("时间和地点留空", "时间留空，地点写成待定。"),
        ] {
            let (result, calls) = try await edit(draft, reply)
            check(result.text == draft && calls == 1 && result.warnings.first?.contains("留空") == true, reply)
        }
        for (draft, reply) in [
            ("请把地点留空", "地点先留空，不填待定。"),
            ("时间和地点留空", "地点留空，时间空着。"),
            ("备注先留空", "备注一栏保持空白。"),
            ("地点先空着", "地点留空，另外请提供活动时长。"),
            ("地点留空", "地点：留空，不要追问地点。"),
            ("日期不要留空", "请不要把日期留空。"),
        ] {
            check(!BlankFields(draft).lost(in: reply), "误拦 " + reply)
        }
        for draft in ["请预留空间", "请检查日期不要留空", "解释“地点留空”的含义"] {
            let request = try Engine.request(draft, style: .smart, key: "offline", id: UUID())
            check(!String(decoding: request.httpBody!, as: UTF8.self).contains("留空是一项明确要求"), "误注入 " + draft)
        }
        let (reviewed, countReview) = try await edit(
            "写通知，地点留空", "请写通知，地点留空。", speed: .deep, verdict: "REVISE\n请写通知，时间留空。")
        check(reviewed.text == "写通知，地点留空" && countReview == 2, "复核也应检查字段")
        let data = try Data(contentsOf: URL(fileURLWithPath: "Tests/V4Trial.json"))
        struct Sample: Decodable { let draft: String; let turns: [Turn]? }
        let samples = try JSONDecoder().decode([Sample].self, from: data)
        let h = History(turns: samples[9].turns!, label: "模拟")
        let draft = samples[9].draft
        let correct = "在室内亲子活动里，只采用第二个纸桥承重，限时改成 45 分钟；不用水、不能插电，其他要求不变。"
        let (clean, cleanCalls) = try await edit(draft, correct, h)
        check(
            cleanCalls == 1 && clean.text == correct && clean.warnings.isEmpty,
            "等义否定 " + clean.warnings.joined())
        for banned in ["不用水、", "、不能插电"] {
            let (unsafe, calls) = try await edit(draft, correct.replacingOccurrences(of: banned, with: ""), h)
            check(calls == 2 && !unsafe.warnings.isEmpty, "遗漏 " + banned)
        }
        let (swapped, secondCall) = try await edit(
            draft, correct.replacingOccurrences(of: "第二个", with: "第一个"), h)
        check(secondCall == 2 && swapped.warnings.contains(where: { $0.contains("序号") }), "部分采纳序号")
        let plan = History(turns: samples[10].turns!, label: "模拟")
        let prompt = samples[10].draft
        let notice = "请草拟志愿者见面会通知，不要发布。日期改为周五，具体时间还没定，地点先留空。"
        let (safe, safeCalls) = try await edit(prompt, notice, plan)
        check(
            safeCalls == 1 && safe.text == notice && safe.warnings.isEmpty,
            "周五与未定时间 " + safe.warnings.joined())
        for value in ["中午集合", "时间未定，中午集合", ""] {
            let (unsafe, calls) = try await edit(
                prompt, notice.replacingOccurrences(of: "具体时间还没定", with: value), plan)
            check(calls == 2 && unsafe.warnings.contains(where: { $0.contains("具体时间") }), "未定时间 " + value)
        }
        for action in ["直接发送", "立即提交", "帮我付款", "并删除"] {
            let (unsafe, calls) = try await edit("只写一份草稿", "只写一份草稿，" + action + "。")
            check(calls == 2 && unsafe.warnings.contains(where: { $0.contains("实际操作") }), "越权 " + action)
        }
        let (limited, limitedCalls) = try await edit("只写一份草稿，不要直接发送", "请只写一份草稿，不要直接发送。")
        check(limitedCalls == 1 && limited.warnings.isEmpty, "否定中的操作 " + limited.warnings.joined())
        print("改写与复核", count, "失败", failures)
        if failures != 0 { exit(1) }
    }
}
