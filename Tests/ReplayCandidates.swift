import Foundation
import CryptoKit

#if !QINGGAI_TEST
    #error("This replay must be built offline with -D QINGGAI_TEST")
#endif

// Only this project's archived synthetic data is eligible. No API client or chat UI is involved.
@main enum ReplayCandidates {
    struct Archive: Decodable { let runs: [Batch] }
    struct Batch: Decodable {
        let group: String
        let blinded: Bool
        let cases: [Prompt]
        let rows: [Saved]
    }
    struct Prompt: Decodable { let draft: String; let turns: [Turn]? }
    struct Saved: Decodable {
        let code: String
        let version: String
        let first: String?
        let review: String?
    }
    struct Local: Encodable {
        let id, group, sourceVersion, draft, first: String
        let turns: [Turn]
        let review: String?
        let calls, usedReplies: Int
        let missingReview: Bool
        let warnings: [String]
        let decision, result: String
        // Omitted if the rule would need a review missing from the archive.
        let finalResult: String?
    }
    struct Output: Encodable {
        let archiveSHA256: String
        let profileDisabled: Bool
        let mode: String
        let liveRequests: Int
        let rows: [Local]
    }
    static func main() async throws {
        let args = CommandLine.arguments
        guard args.count == 2 else { throw Problem("请提供 Build 26 交付版虚构记录 JSON。") }
        let bytes = try Data(contentsOf: URL(fileURLWithPath: args[1]))
        let checksum = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        guard checksum == "c2c218458b4273d37e42e5f256338729968e1e552aacd027cd6a52d03fc99dbc" else {
            throw Problem("与 Build 26 交付版虚构记录校验值不符，已停止。")
        }
        let archive = try JSONDecoder().decode(Archive.self, from: bytes)
        let groups = ["live", "hold", "retest", "formal", "confirm"]
        let batches = archive.runs.filter { $0.blinded }
        guard batches.map({ $0.group }) == groups else { throw Problem("匿名试验批次不符。") }
        let prefs = UserDefaults.standard
        var isolated: [String: Any] = [
            "disableProfile3": true, "blockedTerms3": "", "v4.single": false, "v4.routing": 0,
            "v4.mask": false, "v4.privacy": 0, "v4.route.review": "", "noHistory": false,
        ]
        for item in Profile.allCases { isolated[item.key] = "" }
        let domain = UserDefaults.argumentDomain,
            saved = prefs.volatileDomain(forName: UserDefaults.argumentDomain)
        defer { prefs.setVolatileDomain(saved, forName: domain) }
        prefs.setVolatileDomain(isolated, forName: domain)
        guard prefs.bool(forKey: "disableProfile3"), Profile.allCases.allSatisfy({ $0.value.isEmpty }),
            Profile.matched(Profile.allCases).isEmpty, Privacy.words.isEmpty
        else { throw Problem("偏好隔离失败。") }
        var rows = [Local]()
        for batch in batches {
            guard batch.cases.count == 12, batch.rows.count == 36 else { throw Problem("题数不符。") }
            for index in batch.cases.indices {
                let prefix = String(format: "%02d", index + 1)
                let three = batch.rows.filter { $0.code.hasPrefix(prefix) }
                guard three.count == 3, three.allSatisfy({ $0.code.count == 3 }),
                    Set(three.map { $0.version }) == ["raw", "25", "26"],
                    Set(three.map { String($0.code.suffix(1)) }) == ["A", "B", "C"]
                else { throw Problem("匿名编号或分组错误。") }
                let sample = batch.cases[index]
                let h = History(turns: sample.turns ?? [], label: "模拟")
                for entry in three where entry.version != "raw" {
                    guard let first = entry.first, !first.isEmpty else { throw Problem("改写初稿缺失。") }
                    var calls = 0, missing = false
                    let local = try await Engine.pipeline(
                        sample.draft, style: .smart, history: h, speed: .smart, maxCalls: 2
                    ) { proposed in
                        calls += 1
                        if calls == 1 && proposed == nil { return first }
                        guard calls == 2, proposed?.utf8.elementsEqual(first.utf8) == true else {
                            throw Problem("离线路径不符。")
                        }
                        guard let review = entry.review, !review.isEmpty else {
                            missing = true
                            throw ReviewUnavailable()
                        }
                        return review
                    }
                    rows.append(
                        Local(
                            id: entry.code, group: batch.group, sourceVersion: entry.version,
                            draft: sample.draft, first: first, turns: h.turns, review: entry.review,
                            calls: calls, usedReplies: calls - (missing ? 1 : 0), missingReview: missing,
                            warnings: local.warnings, decision: local.decision, result: local.text,
                            finalResult: missing ? nil : local.text))
                }
            }
        }
        guard rows.count == 120 else { throw Problem("重放数量不符。") }
        let report = Output(
            archiveSHA256: checksum, profileDisabled: true,
            mode: "smart/smart", liveRequests: 0, rows: rows)
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        print(String(decoding: try e.encode(report), as: UTF8.self))
    }
}
