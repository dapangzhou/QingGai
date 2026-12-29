import Foundation
import Security
// Explicit live acceptance only. Same approved profile, synthetic samples, one shared request ledger.
struct Sample: Decodable { let draft: String; let turns: [Turn]? }
@main enum Acceptance {
    static let dir = URL(fileURLWithPath: CommandLine.arguments[1])
    static func file(_ name: String) -> URL { dir.appendingPathComponent(name) }
    static func main() async {
        guard CommandLine.arguments.count >= 3, CommandLine.arguments.contains("--live-acceptance"),
            !FileManager.default.fileExists(atPath: file("stop").path)
        else { print("未启用真实验收或本轮已结束"); exit(2) }
        do {
            let samples = try JSONDecoder().decode(
                [Sample].self, from: Data(contentsOf: URL(fileURLWithPath: "Tests/V4Trial.json")))
            guard samples.count == 12, Profile.allCases.allSatisfy({ $0.value.isEmpty }) else {
                throw Problem("测试配置未隔离")
            }
            let service = ModelService.legacy
            let key = try Vault.localGoKey()
            #if NEXT
                let version = "4"
            #else
                let version = "3"
            #endif
            for (i, x) in samples.enumerated() {
                let followup = CommandLine.arguments.contains("--targeted") && version == "4"
                if followup && ![1, 8, 10].contains(i) { continue }
                let history = History(turns: x.turns ?? [], label: "样例")
                let roles = version == "3" ? ["0", "3"] : (followup ? ["4-check"] : ["4"])
                for role in roles {
                    let id = "\(i)-\(role)"
                    if FileManager.default.fileExists(atPath: file(id + ".json").path) { continue }
                    var tokens = 0, calls = 0, reports = 0
                    func send(_ r: URLRequest) async throws -> String {
                        guard
                            r.url?.absoluteString
                                == "https://opencode.ai/inference/go/openai/v1/chat/completions",
                            !FileManager.default.fileExists(atPath: file("stop").path)
                        else { throw Problem("已停止") }
                        guard
                            let slot = (1...96).first(where: {
                                !FileManager.default.fileExists(atPath: file("slot-\($0)").path)
                            })
                        else { throw Problem("已达到请求上限") }
                        try Data(id.utf8).write(to: file("slot-\(slot)"), options: .withoutOverwriting)
                        calls += 1
                        let (body, response) = try await Engine.session.data(for: r)
                        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                        guard status == 200 else { throw Problem("HTTP \(status)") }
                        if let json = try JSONSerialization.jsonObject(with: body) as? [String: Any],
                            let usage = json["usage"] as? [String: Any], let t = usage["total_tokens"] as? Int
                        {
                            tokens += t; reports += 1
                        }
                        return try Engine.decode(body, status, service: service)
                    }
                    let start = Date()
                    let edit: EditOutcome
                    if role == "0" {
                        edit = EditOutcome(text: x.draft, warnings: [], decision: "未改写")
                    } else {
                        edit = try await Engine.pipeline(
                            x.draft, style: .smart, history: history, speed: .smart
                        ) { review in
                            try await send(
                                Engine.request(
                                    x.draft, style: .smart, key: key, id: UUID(), history: history,
                                    speed: .smart, review: review))
                        }
                    }
                    let seconds = Date().timeIntervalSince(start)
                    let input = history.turns.map { "用户：" + $0.user + "\n助手：" + $0.assistant }.joined(
                        separator: "\n")
                    let answer = try await send(
                        ModelAPI.request(
                            service, key: key, id: UUID(), system: "根据给出的对话和最新请求直接回答。控制在220个汉字以内。",
                            input: input + "\n最新请求：" + edit.text, limit: 2400))
                    let record: [String: Any] = [
                        "draft": edit.text, "answer": answer, "flags": edit.warnings, "elapsed": seconds,
                        "tokens": tokens, "reports": reports, "calls": calls,
                    ]
                    try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]).write(
                        to: file(id + ".json"), options: .atomic)
                    print(id, calls, tokens)
                }
            }
        } catch {
            print((error as? Problem)?.msg ?? "测试中止 " + String((error as NSError).code));
            try? Data().write(to: file("stop")); exit(1)
        }
    }
}
