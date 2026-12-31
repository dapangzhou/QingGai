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
    }
}
