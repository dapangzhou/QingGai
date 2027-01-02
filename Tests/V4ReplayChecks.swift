import Foundation
#if !QINGGAI_TEST
    #error("Only run this suite offline")
#endif
// Frozen 4.0 first-round final rewrites. Not a new provider trial or an answer score.
@main enum V4ReplayChecks {
    struct Input: Decodable { let draft: String; let turns: [Turn]? }
    struct Recorded: Decodable { let id: Int; let draft: String; let text: String }
    enum Result: String { case original = "保留原稿", review = "提示核对", changed = "无警告改写" }

    static func main() async throws {
        let inputs = try JSONDecoder().decode(
            [Input].self, from: Data(contentsOf: URL(fileURLWithPath: "Tests/V4Trial.json")))
        let fixed = try JSONDecoder().decode(
            [Recorded].self, from: Data(contentsOf: URL(fileURLWithPath: "Tests/V4Replay.json")))
        let expected: [Result] = [
            .original, .changed, .review, .original, .review, .review, .review, .original,
            .changed, .changed, .original, .changed,
        ]
        precondition(fixed.count == 12 && inputs.count == 12)
        var results = [Result]()
        for (i, trial) in inputs.enumerated() {
            let row = fixed[i], source = Material(trial.draft)
            precondition(row.id == i + 1 && row.draft.utf16.elementsEqual(trial.draft.utf16))
            let completion = source.hasParts ? Material(row.text).masked : row.text
            precondition(source.restore(completion)?.utf16.elementsEqual(row.text.utf16) == true)
            let plan = Plan.build(trial.draft, style: .smart, speed: .smart)
            let turns = trial.turns ?? []
            let history =
                ContextRules.followUp(trial.draft)
                ? ContextRules.prepare(turns, draft: trial.draft, scope: .related, budget: plan.limit)
                : History.empty("")
            precondition(history.turns == turns)
            let edited = try await Engine.pipeline(
                trial.draft, style: .smart, history: history, speed: .smart
            ) {
                candidate in candidate == nil ? completion : "KEEP"
            }
            let kind: Result =
                edited.text == trial.draft ? .original : edited.warnings.isEmpty ? .changed : .review
            results.append(kind)
            print("4.0 固定回放", row.id, kind.rawValue, edited.warnings.joined(separator: " / "))
            precondition(kind == expected[i] && (kind == .original || edited.text == row.text))
            if row.id == 11 { precondition(edited.warnings.contains { $0.contains("留空") }) }
        }
        print("PASS 4.0 固定回放", results.count, "条，未调用模型，未重评实际回答")
    }
}
