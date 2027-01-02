import Foundation
// Synthetic workloads only. Check outputs, never gate on machine speed.
@main enum PerformanceChecks {
    static func main() async throws {
        let svc = ModelService(.custom)
        let d = UserDefaults.standard
        let today = Ledger.today
        let rows = (0..<2048).map { CountRecord(day: today, model: "m\($0)", amount: 0.5) }
        d.setVolatileDomain(
            [
                Ledger.storage: try JSONEncoder().encode(rows), "v4.routing": 0, "v4.privacy": 0,
                "v4.single": false, "v4.mask": false, "v4.route.review": "", "disableProfile3": true,
                "blockedTerms3": "", "noHistory": false,
            ],
            forName: UserDefaults.argumentDomain)
        let draft = (0..<300).map { "请联系 a\($0)@example.org。" }.joined(separator: "\n")
        func now() -> Double { ProcessInfo.processInfo.systemUptime }
        func show(_ name: String, _ t: Double) { print(name, (now() - t) * 1000); fflush(stdout) }
        do {
            let t = now()
            let bill = Ledger.monthly
            precondition(bill == 1024)
            show("ledger", t)
            let en = try Envelope(draft, protect: true)
            let k = now()
            let output = try en.restore(en.body)
            precondition(output == draft)
            show("restore", k)
            let u = now()
            let p = try Delivery(draft, speed: .quick, style: .smart, service: .legacy, mode: .enhanced)
            let preview = try p.preview()
            precondition(!preview.contains("example.org") && preview.contains("⟪隐私299⟫"))
            show("preview", u)
            let v = now()
            let a = String(repeating: "甲", count: 1600), b = String(repeating: "乙", count: 1600)
            let diff = Changes.mark(a, b)
            precondition(diff.0.count == 1600 && diff.1.count == 1600)
            show("diff", v)
        }
        do {
            let stream = AsyncStream<String> { c in
                for _ in 0..<4000 { c.yield(#"data: {"choices":[{"delta":{"content":"你好"}}]}"#) }
                c.yield(#"data: {"choices":[{"finish_reason":"stop"}]}"#)
                c.yield("data: [DONE]"); c.finish()
            }
            let t = now()
            let data = try await V4Transport.readStream(stream, partial: { _ in })
            let result = try Engine.decode(data, 200, service: svc)
            precondition(result == String(repeating: "你好", count: 4000))
            show("stream", t)
        }
        try await editingWorkloads()
    }

    // Use the same synthetic inputs on both sides. No key, saved prompts or service calls.
    private static func editingWorkloads() async throws {
        func now() -> Double { ProcessInfo.processInfo.systemUptime }
        func show(_ name: String, _ t: Double, loops: Int = 1) {
            print(name, (now() - t) * 1000 / Double(loops)); fflush(stdout)
        }
        let draft = "请审阅星桥的迭代计划，列出问题并说明依据。按优先级说明改法和验证方式。"
        let reply = "请审阅星桥的迭代计划，列明问题并说明依据。按优先级给出改法和验证方式。"
        let h = History(turns: [Turn(user: "帮我审阅下一轮迭代计划。", assistant: "可以先找出风险。")], label: "本机")
        let phrase = "请保留计划中的数字、专名和表达口径，先给结论，再列问题和建议。资料不足处请注明，不要猜测。"
        let full = draft + String(String(repeating: phrase, count: 600).prefix(16000 - draft.count))
        let candidate = full.replacingOccurrences(of: "审阅星桥", with: "评审星桥")
        let long = "请审阅下列计划并指出问题。\n" + String(repeating: "这是需要仔细检查的内容，有些事项还没有定。", count: 350)
        _ = try await Engine.pipeline(draft, style: .smart, history: .empty(""), speed: .smart, maxCalls: 1) {
            _ in reply
        }
        var t = now()
        for _ in 0..<8 {
            let result = try await Engine.pipeline(
                draft, style: .smart, history: .empty(""), speed: .smart, maxCalls: 1
            ) { _ in reply }
            precondition(result.text == reply)
        }
        show("auditShort", t, loops: 8)
        t = now()
        for _ in 0..<8 {
            let p = try Delivery(draft, history: h, speed: .deep, style: .smart, service: .legacy)
            let s = try p.preview(); precondition(s.contains("星桥"))
        }
        show("prepareShort", t, loops: 8)
        t = now()
        let p = try Delivery(full, speed: .smart, style: .smart, service: .legacy)
        let preview = try p.preview()
        precondition(preview.contains("星桥"))
        show("prepare16000", t)
        t = now()
        let r = try await Engine.pipeline(
            full, style: .smart, history: .empty(""), speed: .smart, maxCalls: 1
        ) { _ in candidate }
        precondition(!r.text.isEmpty && full.utf16.count == 16000 && candidate.utf16.count == 16000)
        show("audit16000", t)
        t = now()
        let questions = Question.ask(long, deep: true)
        precondition(!questions.isEmpty)
        show("interview", t)
        // A single continuous identifier near the draft limit, with no file extension.
        let token = "NorthernValleyAutumnConcertAnnualCommunityNewsletterEdition2027"
        let run = String(String(repeating: token, count: 300).prefix(15995)) + "。"
        let left = run + " 别猜。", right = run + "不要猜。"
        precondition(left.utf16.count == 16000 && right.utf16.count == 16000)
        t = now()
        let warnings = Audit.reasons(left, right, history: .empty("本机"))
        precondition(warnings.allSatisfy { $0.contains("不要") })
        show("auditIdentifier16000", t)
    }
}
