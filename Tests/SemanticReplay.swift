import Foundation
// Offline replay of the recorded candidate texts. This never runs Engine.edit or calls a provider.
@main enum SemanticReplay {
    struct Input: Decodable { let id: Int, mode: String, draft: String; let turns: [Turn]? }
    struct Response: Decodable { let id: Int, text: String, turns: Int, action: String }
    static func main() async throws {
        let cases = try JSONDecoder().decode(
            [Input].self, from: Data(contentsOf: URL(fileURLWithPath: "Tests/SemanticTrial.json")))
        let results = try JSONDecoder().decode(
            [Response].self, from: Data(contentsOf: URL(fileURLWithPath: "Tests/SemanticReplay.json")))
        precondition(results.count == 12 && cases.count == 12)
        var fails = 0
        for c in cases {
            let v = results.first { $0.id == c.id }!
            let speed: Speed = c.mode == "quick" ? .quick : c.mode == "deep" ? .deep : .smart
            let limit = Plan.build(c.draft, style: .smart, speed: speed).limit
            let h =
                ContextRules.followUp(c.draft)
                ? ContextRules.prepare(c.turns ?? [], draft: c.draft, scope: .related, budget: limit)
                : .empty("")
            let res = try await Engine.pipeline(c.draft, style: .smart, history: h, speed: speed) {
                previous in
                if previous != nil { return "KEEP" }
                return Material(c.draft).hasParts ? Material(v.text).masked : v.text
            }
            let actual = res.text == c.draft ? "保留" : res.warnings.isEmpty ? "可回填" : "先核对"
            let ok = v.text == res.text && actual == v.action && h.count == v.turns
            if !ok { fails += 1 }
            print(ok ? "PASS" : "FAIL", c.id, h.count, actual, "记录", v.action)
        }
        print("12 条离线重放，失败", fails)
        if fails > 0 { exit(1) }
    }
}
