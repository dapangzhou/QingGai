import Foundation
@main enum StreamChecks {
    static func read(_ frames: [String]) async throws -> String {
        let lines = AsyncStream<String> { continuation in
            for f in frames { continuation.yield("data: " + f) }
            continuation.finish()
        }
        let data = try await V4Transport.readStream(lines, partial: { _ in })
        return try Engine.decode(data, 200, service: ModelService(.custom))
    }
    static func main() async throws {
        let one = #"{"choices":[{"delta":{"content":"你好"}}]}"#
        let end = #"{"choices":[{"finish_reason":"stop","delta":{"content":"，朋友"}}]}"#
        let done = "[DONE]"
        let refusal = #"{"choices":[{"delta":{"refusal":"no"}}]}"#
        let call = #"{"choices":[{"delta":{"tool_calls":[]}}]}"#
        let many = #"{"choices":[{"delta":{"content":"1"}},{"delta":{"content":"2"}}]}"#
        let usage = #"{"choices":[],"usage":{"prompt_tokens":35,"completion_tokens":20}}"#
        let success = try await read([one, end, usage, done])
        precondition(success == "你好，朋友")
        let split = [#"{"choices":[{"delta":{"content":"正文<th"}}]}"#,
                     #"{"choices":[{"delta":{"content":"ink>"}}]}"#, end, done]
        let bad = [
            split,
            [one, #"{"choices":"bad"}"#, end, done],
            [one, #"{"choices":[{"delta":true}]}"#, end, done],
            [one, #"{"choices":[{"index":1,"delta":{"content":"额外"}}]}"#, end, done],
            [one, #"{"choices":[{"delta":{"content":42}}]}"#, end, done],
            [one, #"{"choices":[{"delta":{"content":"⛵"}}]}"#, end, done].map {
                $0.replacingOccurrences(of: "⛵", with: String(repeating: "😀", count: 18000))
            },
            [one], [one, end], [one, done], [one, end, end, done], [one, refusal, end, done],
            [one, call, end, done], [many, end, done], [one, "{", end, done],
            [one, #"{"error":"error"}"#, end, done],
            [one, end.replacingOccurrences(of: "stop", with: "length"), done],
            [one.replacingOccurrences(of: "你好", with: "<think>"), end, done],
        ]
        for test in bad {
            let result = try? await read(test)
            precondition(result == nil)
        }
        print("PASS 正常流式拼接与 \(bad.count) 组异常拒收")
        let month = String(Ledger.today.prefix(7))
        let usageRows = [CountRecord(day: month + "-01", model: "A", amount: 0.25),
                         CountRecord(day: month + "-02", model: "B", amount: 0.5),
                         CountRecord(day: "2000-01-01", model: "A", amount: 200)]
        precondition(Ledger.monthlyTotal(usageRows) == 0.75 && Ledger.monthlyTotal([]) == 0)
        let gate = SerialPermit()
        try gate.take()
        do { try gate.take(); fatalError("重复许可") } catch {}
        gate.release()
        try gate.take()
        gate.release()
        print("PASS 串行占用与立即释放")
        for global in PrivacyLevel.allCases {
            for project in PrivacyLevel.allCases {
                for choice in PrivacyLevel.allCases {
                    let policy = PrivacyPolicy(choice, project: project.rawValue, global: global)
                    let layers = [global, project, choice]
                    precondition((policy.level == .local) == layers.contains(.local))
                    precondition(policy.enhanced == layers.contains(.enhanced))
                    precondition(policy.isolated == layers.contains(.isolated))
                }
            }
        }
        print("PASS 64 组全局、项目和本次隐私组合")
        let x = History(
            turns: [Turn(user: "请联系 tester@example.org", assistant: "手机 13800000000")], label: "示例")
        let delivery = try Delivery(
            "如何联系 test@example.org？", history: x, speed: .smart, style: .smart, service: .legacy,
            mode: .enhanced, extra: "不应发送")
        let shown = try delivery.preview()
        precondition(
            !shown.contains("example.org") && !shown.contains("13800000000") && !shown.contains("不应发送")
                && !delivery.guide.preferences)
        let draftOnly = try Delivery(
            "单独改写", history: x, speed: .smart, style: .smart, service: .legacy, onlyDraft: true)
        precondition(draftOnly.history.count == 0 && !draftOnly.guide.preferences)
        let projectOnly = try? Delivery(
            "单独改写", speed: .smart, style: .smart, service: .legacy, mode: .isolated,
            projectPrivacy: PrivacyLevel.local.rawValue)
        precondition(projectOnly == nil)
        for raw in [
            "联系人：张三 a@example.org，联系电话：李四 13800000000。",
            "收件人：小陈（test@example.org），联系地址：西湖区 13800000000",
            "联系人：小陈 a@example.org、b@example.org，备注：正常",
        ] {
            let protected = try Envelope(raw, protect: true)
            let restored = try protected.restore(protected.body)
            precondition(restored.utf16.elementsEqual(raw.utf16))
            for value in ["张三", "李四", "小陈", "西湖区", "example.org", "13800000000"] {
                precondition(!protected.body.contains(value), "复合字段未完全脱敏")
            }
            precondition((try? protected.restore(protected.body + "⟪隐私999⟫")) == nil)
        }
        let mixed = try Delivery("请写通知，联系人：张三 a@example.org。", speed: .quick,
                                 style: .smart, service: .legacy, mode: .enhanced)
        let outbound = try mixed.preview()
        precondition(!outbound.contains("张三") && !outbound.contains("example.org"))
        let tags = try Envelope("给 a@example.org 发信，抄送 b@example.org", protect: true)
        let swapped = tags.body.replacingOccurrences(of: "隐私0", with: "暂存").replacingOccurrences(
            of: "隐私1", with: "隐私0"
        ).replacingOccurrences(of: "暂存", with: "隐私1")
        precondition((try? tags.restore(swapped)) == nil)
        precondition((try? delivery.request(UUID(), key: "", second: "邮箱已被删除")) == nil)
        print("PASS 增强脱敏、选区隔离、项目仅本机禁止远程、标记换序和复核拦截")
        for answer in ["比较选择", "理解原理", "制定计划", "交付成品"] {
            let qs = Question.ask("草稿", deep: true, answers: ["这次最想得到什么？": answer])
            precondition(qs.count > Question.ask("草稿", deep: true).count)
        }
        let raw = "帮我写通知，地点先留空。"
        let edit = try await Engine.pipeline(raw, style: .smart, history: .empty(""), speed: .smart) { _ in
            "请先确认地点，再写通知。"
        }
        precondition(edit.text == raw)
        print("PASS 4 组访谈分支与留空保护")
        let defaults = UserDefaults.standard
        let saved = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        defer { defaults.setVolatileDomain(saved, forName: UserDefaults.argumentDomain) }
        func flags(mask: Bool, single: Bool) {
            defaults.setVolatileDomain(["v4.mask": mask, "v4.single": single], forName: UserDefaults.argumentDomain)
        }
        flags(mask: false, single: false)
        let pending = try Delivery("请联系 test@example.org", speed: .deep, style: .smart, service: .legacy)
        let unmasked = try pending.preview()
        precondition(unmasked.contains("example.org"))
        flags(mask: true, single: false)
        precondition((try? pending.request(UUID(), key: "")) == nil)
        flags(mask: false, single: true)
        precondition((try? pending.request(UUID(), key: "", second: "请发邮件")) == nil)
        precondition((try? pending.request(UUID(), key: "")) != nil)
        print("PASS 预览后开启脱敏、单次调用限制")
    }
}
