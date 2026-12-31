import Foundation
// Synthetic workloads only. Check outputs, never gate on machine speed.
@main enum PerformanceChecks {
    static func main() async throws {
        let svc = ModelService(.custom)
        let d = UserDefaults.standard
        let today = Ledger.today
        let rows = (0..<2048).map { CountRecord(day: today, model: "m\($0)", amount: 0.5) }
        d.setVolatileDomain(
            [Ledger.storage: try JSONEncoder().encode(rows), "v4.routing": 0],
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
    }
}
