import CryptoKit
import Foundation

enum Scope: Int, CaseIterable {
    case one = 1, three = 3, five = 5, ten = 10, related = 11
    var label: String { self == .related ? "智能筛选 · 最多引用 5 轮" : "最近 \(rawValue) 轮" }
    var limit: Int { self == .related ? 20 : rawValue }
    static var current: Scope {
        get { Scope(rawValue: UserDefaults.standard.integer(forKey: "historyScope")) ?? .related }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "historyScope") }
    }
}

struct HistoryOptions: Equatable, Sendable {
    var enabled: Bool
    var automatic: Bool
    var scope: Scope
    static var current: Self {
        let d = UserDefaults.standard
        return .init(
            enabled: !d.bool(forKey: "noHistory"), automatic: !d.bool(forKey: "alwaysHistory"),
            scope: .current)
    }
    func reason(draft: String, skip: Bool) -> String? {
        if !enabled || skip { return "仅当前草稿" }
        if automatic && !ContextRules.followUp(draft) { return "独立问题 · 仅当前草稿" }
        return nil
    }
}

struct Turn: Codable, Equatable, Sendable {
    let user: String
    let assistant: String
}
struct History: Sendable {
    let turns: [Turn]
    let label: String
    var count: Int { turns.count }
    var chars: Int { turns.reduce(0) { $0 + $1.user.count + $1.assistant.count } }
    static func empty(_ why: String) -> History { History(turns: [], label: why) }
    var preview: String {
        turns.enumerated().map { i, t in
            var s = "第 \(i+1) 轮 · 你\n" + t.user
            if !t.assistant.isEmpty { s += "\n\nChatGPT\n" + t.assistant }
            return s
        }.joined(separator: "\n\n──────────────\n\n")
    }
}

enum Privacy {
    static var words: [String] {
        let s = UserDefaults.standard.string(forKey: "blockedTerms3") ?? ""
        return s.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter {
            !$0.isEmpty
        }
    }
    static func restricted(_ text: String, terms: [String] = words) -> Bool {
        if terms.isEmpty { return false }
        let clean = text.replacingOccurrences(of: "\u{200b}", with: "").replacingOccurrences(
            of: "\n", with: "")
        return terms.contains {
            clean.range(of: $0, options: [.caseInsensitive, .widthInsensitive]) != nil
                || text.range(of: $0, options: [.caseInsensitive, .widthInsensitive]) != nil
        }
    }
    private static let danger = try! NSRegularExpression(
        pattern:
            #"(?i)(?:oc_sk_|gsk_|hf_|ABSK|nvapi-|pplx-|xai-|sk-(?:proj-)?|gh[pousr]_|github_pat_|xox[baprs]-|AIza|AKIA|glpat-|xapp-)[a-z0-9_\-]{10,}|-----BEGIN (?:[A-Z ]+)?PRIVATE KEY-----|(?:Bearer|Basic)\s+[A-Za-z0-9_.+/\-]{10,}|(?:password|passwd|access[_ -]?token|refresh[_ -]?token|api[_ -]?key|client[_ -]?secret|authorization|session[_ -]?id|cookie|密钥|验证码|密码|令牌|口令|私钥)\s*["'“]?\s*[:=：]\s*["'“]?[^\s，。；]{4,}|\beyJ[\w\-]{6,}\.eyJ[\w\-]+\.[\w\-]+"#
    )
    static func secret(_ text: String) -> Bool {
        let clean = text.replacingOccurrences(of: "\u{200b}", with: "").replacingOccurrences(
            of: "\u{feff}", with: "")
        let compact = clean.replacingOccurrences(of: #"[ \r\t\n]+"#, with: "", options: .regularExpression)
        return danger.firstMatch(in: clean, range: NSRange(clean.startIndex..., in: clean)) != nil
            || compact.range(
                of: #"(?i)(?:oc_sk_|sk-proj-|ghp_|github_pat_)[\w\-]{12,}"#, options: .regularExpression)
                != nil
    }
    static let masks: [(NSRegularExpression, String)] = [
        (#"(?i)https?://[^\s/?#]+@[^\s，。；]+|(?:https?://[^\s?#]+)[?#][^\s，。；]+"#, "[敏感链接]"),
        (#"(?i)[a-z0-9_.+\-]+@[a-z0-9.\-]+\.[a-z]{2,}"#, "[邮箱]"),
        (#"(?<![0-9])(?:\+?86[\s-]?)?1[3-9]\d[\s-]?\d{4}[\s-]?\d{4}(?![0-9])"#, "[手机号]"),
        (#"(?<![0-9])\d{17}[\dXx](?![0-9])|(?<!\d)(?:\d[ -]?){14,18}\d(?!\d)"#, "[证件或账号]"),
        (#"/Users/[^/\s]+/"#, "~/"),
        (#"(?:收件人|联系人|联系地址|家庭住址|邮箱地址|联系电话|银行账号|身份证号)\s*[:：]\s*[^\n，。；,;]{1,100}"#, "[个人信息]"),
    ].map { (try! NSRegularExpression(pattern: $0.0), $0.1) }
    static func mask(_ original: String) -> String {
        masks.reduce(original) { s, p in
            p.0.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: p.1)
        }
    }
}

enum ContextRules {
    static let budget = 5000
    static let continuation = try! NSRegularExpression(
        pattern:
            #"(?i)^(?:只采纳|只接受|只保留|仅采纳|仅同意|只同意|就先|先试|先按|我只选|仅采用|照此|就用|第一项|第二项|只改|我只要|还是先|不再|先沿用|保留原|只考虑|照你|按你|就按|还是用|就这样|不要那|只用第|还有|另外|补充|更正|纠正|再补充|时间改|地点改|限制是|预算(?:是|改|只|不)|我(?:只有|只能|更想|不想|更喜欢|希望用)|先不|先别|别忘了|without |instead |keep |actually )|(?:只有|只能).{1,14}(?:有空|可以|时间|小时)|[，。]先(?:别|不)|其[他余](?:要求)?不变|(?:还没|尚未|还未|没有)(?:定|确定|决定|确认|同意|批准)|(?:仍|还是)(?:不|只)"#
    )
    static func continues(_ t: String) -> Bool {
        t.count <= 90 && continuation.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil
    }
    private static let explicitReference = try! NSRegularExpression(
        pattern:
            #"刚才|上面|上文|上述|原来|前文|以前的|之前|这个|这些|那[个些]|这[段件份套两几种次]|你说|它|继续|刚刚|再[一做帮说改]|前者|后者|其他|哪[个一]|改成|这[里点]|根据|第[一二三四五六七八九十0-9]|方案[一二三四五六七八九十0-9a-z]|\b(it|them|above|previous|these|those|that|this|again)\b|^(?:翻译|译)(?:为|成).{1,5}$|^(?:帮我|请)?(?:翻译|总结|润色|解释|分析|对比|比较|整理)一下[？?。]?$"#
    )
    private static let continuationTopics = try! NSRegularExpression(
        pattern:
            #"(上[一个面条轮次文述]|前[面文边者]|刚[才刚]|这样|这[些项件份个种段张套次点两块款里笔么家]的?|那[些个种段样么里]|该(?:问题|方案|内容|主题|人物|观点|部分|例子|作品)|其[中余]|后者|它|接着|基于(?:这|上|前|刚|已|你|原)|沿用|根据你|你说|你提|之前|结合(?:这|刚|上|前|你|已|现有)|提到的|再[帮做来给深分说改写补想细试生成优]|继续|深入一点|详细一点|展开[说讲一]|优化一下|精简一下|换个角度|按(?:照(?:你|上|前|该|我|已|刚|这|原)|它|此|我|你|原)|第二[点项条种个版]|第[一二三四五六七八九十0-9]+[条项版点个种套]|改成|制成|转成|做成|补充|对比一下|其他[的呢]|哪[个一]([个种套份]|方案|方法|版本|选择)?(更|好|合适|适合)|为什么呢|还有呢|推荐哪|选哪|哪一个[？?]?$|\b(it|them|above|previous|earlier|these|those|that|this|continue|again|more detail|same as|follow[ -]up|expand on|what about|redo|keep going)\b)"#
    )
    static func followUp(_ draft: String) -> Bool {
        let d = TextPolicy.plain(draft).lowercased()
        if d.range(
            of:
                #"^(?:请|这次)?(不看上文|无关问题|独立问题|新话题|换个话题|换个问题|另一个问题|单独问|忽略上文|不参考上文|与上文无关|不要结合|new topic\b|unrelated\b)"#,
            options: .regularExpression) != nil
        {
            return false
        }
        if d.range(of: #"^q[0-9]+\s*[:：]"#, options: .regularExpression) != nil { return true }
        if let r = d.range(of: Material.lead, options: .regularExpression), r.upperBound < d.endIndex,
            !Fit.contains(String(d[..<r.upperBound]), "上文|刚才|之前|原方案|你说的|earlier|previous|above")
        {
            return false
        }
        if d.range(
            of: #"^(?:请|帮我|请帮我)?(?:把.*翻译为|翻译|译成|润色|改写|总结|概括|精简|优化)[^：:\n]{0,14}[：:\n]\s*\S"#,
            options: .regularExpression) != nil
        {
            return false
        }
        if d.range(
            of:
                #"^(?:请|请你|帮我|请帮我|能否|可以)?(?:详细|具体|深入|简短|简单|全面|仔细)?(?:介绍|推荐|解释|比较|对比|分析|如何|为什么|怎么|什么是|说说|创作|写一|讲一|规划|翻译|润色|整理|总结|制定|生成|设计|做一|告诉我|给我|compare |explain |write |translate |what is |how to ).{2,}"#,
            options: .regularExpression) != nil,
            explicitReference.firstMatch(in: d, range: NSRange(d.startIndex..., in: d)) == nil
        {
            return false
        }
        if d.range(
            of: #"^(?:please )?(?:translate|summarize|rewrite|proofread|rephrase)[^:\n]{0,240}[:\n]\s*\S"#,
            options: .regularExpression) != nil
        {
            return false
        }
        if d.range(of: #"(?i)(?:\x60{3}|~~~)"#, options: .regularExpression) != nil
            && d.range(
                of: #"上文|之前|前文|继续|刚才|原来|上面|earlier|previous|continue|again|above"#,
                options: .regularExpression) == nil
        {
            return false
        }
        if d.count <= 55
            && d.range(
                of:
                    #"^(?:(?:那|就|都|请|帮我|麻烦你|还是|全部|全都|可以|好的|好)[ ，,]*)*(?:照你|按你|按第|照第|选第|改第|用第|上次|继续|进一步|其[他余]不变|别的[照不]|先照|按刚才|按之前|照原|在此基础|沿用|再(?:改|写|试|做|来|优化)|就这|换个方向|同上|go ahead|go with|as you suggested|same again)"#,
                options: .regularExpression) != nil
        {
            return true
        }
        if d.count <= 40
            && d.range(
                of:
                    #"^(?:请|那|就|那就|帮我|能不能|请你)?(?:全部按|按你的|按你说的|就选|选[择定]?第|换一?种思路|换个说法|不要这|其[他余]不变|保留其[他余]|更正|改为|再来|再短|第二个|行就|继续|照你|用方案|就用|再优化|再深入|try again|go with|use the (?:first|second)|another way|keep the rest)"#,
                options: .regularExpression) != nil
        {
            return true
        }
        if d.range(
            of: #"^(?:请|帮我)?(?:用|以).{1,10}(?:比较|对比|解释|写一|写个|翻译|画一|讲解|描述).{3,}"#, options: .regularExpression)
            != nil
            && d.range(of: "上面|刚才|之前|这个|这两|这些|那两个|上文|原文|它|继续|你说|上述", options: .regularExpression) == nil
        {
            return false
        }
        if d.count <= 36
            && d.range(
                of:
                    #"(^(?:含|包含|包括|支持|适用|有|需要|可以|能不能|可不可以).{0,8}[吗么嘛呢？?]$|^.{1,8}(还要多久|要多久|要几天|怎么办)[？?]?$|多少钱[？?]?$|降[到至低]|还能[再降便宜]|便宜点|还能|还可|能再|还需|能否再|价格[再还能可高低贵]|能[再不]能?降|值不值[？?]|有[无没]风险|有依据吗|能落地吗|^继续|^然后呢|^为什么[?？]?$)"#,
                options: .regularExpression) != nil
        {
            return true
        }
        if continuationTopics.firstMatch(in: d, range: NSRange(d.startIndex..., in: d)) != nil
        {
            return true
        }
        if d.count <= 22
            && d.range(
                of:
                    #"(再|呢[?？]?$|还有|对比|深入|详细|具体|落地|展开|实施|执行|算一下|精简|润色|替换|改写|重新|换成|简短|长一点|短一点|按原|翻译|为什么[?？]?$|^好[的吧]?[，,。 ]|^可以[，,。 ]|^按|^方案|^优化|^调整|^更新|^修改|^导出|^升级|^就用)"#,
                options: .regularExpression) != nil
        {
            return true
        }
        return false
    }
    static let correction = try! NSRegularExpression(
        pattern: "改为|改成|更正|纠正|调整为|修正|以.{1,24}为准|最终|最新|实际是|作废|降到|应为")
    static func clip(_ s: String, _ limit: Int) -> String {
        guard limit > 0 else { return "" }
        guard s.count > limit else { return s }
        if limit < 18 { return String(s.prefix(limit)) }
        let ns = s as NSString
        if limit > 90,
            let hit = correction.matches(in: s, range: NSRange(location: 0, length: ns.length)).last
        {
            let start = String.Index(utf16Offset: hit.range.location, in: s)
            let head = limit / 5, room = limit - head - 10
            let tail = String(s.suffix(from: start).prefix(room * 3 / 4))
            let front = String(s.prefix(upTo: start).suffix(room - tail.count))
            if s.distance(from: s.startIndex, to: start) > head + front.count {
                return String(s.prefix(head)) + "\n[…]\n" + front + tail + "\n[…]\n"
            }
        }
        let n = (limit - 5) * 2 / 3
        return String(s.prefix(n)) + "\n[…]\n" + String(s.suffix(limit - 5 - n))
    }
    static func grams(_ text: String) -> Set<String> {
        let words = text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).filter {
            $0.count >= 2
        }
        var set: Set<String> = []
        for w in words {
            if String(w).utf8.count == w.count { set.insert(String(w)); continue }
            for (a, b) in zip(w, w.dropFirst()) { set.insert(String([a, b])) }
        }
        return set
    }
    // The entire raw turn is checked before cutting excerpts. Never split secrets into fragments.
    static func prepare(
        _ raw: [Turn], draft: String, scope: Scope, budget: Int = 5000, expanded: Bool = false
    ) -> History {
        var filtered = false
        var safe = [Turn]()
        var lastUsable = false
        let terms = Privacy.words
        var window = raw.suffix(scope == .related && expanded ? 60 : scope.limit)
        // A redacted topic boundary must still block unrelated older turns.
        if scope == .related,
            let i = window.lastIndex(where: {
                TextPolicy.plain($0.user).range(
                    of: #"(?i)^(?:请|这次)?(?:新话题|换个话题|换个问题|独立问题|不参考上文|忽略上文|new topic\b|unrelated\b)"#,
                    options: .regularExpression) != nil
            })
        {
            window = window[i...]
        }
        for item in window {
            lastUsable = false
            let u = TextPolicy.plain(item.user), a = TextPolicy.plain(item.assistant)
            if u.isEmpty || u.utf16.count > 40000 || a.utf16.count > 80000 || Privacy.secret(u)
                || Privacy.secret(a) || Privacy.restricted(u, terms: terms)
                || Privacy.restricted(a, terms: terms)
            {
                filtered = true; continue
            }
            let t = Turn(user: Privacy.mask(u), assistant: Privacy.mask(a))
            if t.user != u || t.assistant != a { filtered = true }
            safe.append(t); lastUsable = true
        }
        if safe.isEmpty { return .empty(filtered ? "已过滤敏感或超长内容 · 仅当前草稿" : "未读到上文 · 仅当前草稿") }
        if scope == .related {
            if !lastUsable,
                TextPolicy.matches(draft, Audit.idPattern).isEmpty
            {
                return .empty("最近一轮不可用 · 仅当前草稿")
            }
            let ignore = grams("继续分析一下 再帮我深入一点 上面的内容 这个那个方案具体 怎么 为什么 可以 还能 多少 需要 详细 补充 根据 刚才 进一步")
            func tokens(_ text: String) -> Set<String> { grams(text).subtracting(ignore) }
            func ids(_ text: String) -> Set<String> {
                Set(TextPolicy.matches(text.lowercased(), Audit.idPattern))
            }
            if Fit.contains(draft, #"(?i)^\s*q[0-9]+\s*[:：]"#) {
                let labels = TextPolicy.matches(draft.uppercased(), #"Q[0-9]+"#)
                let ranked = safe.indices.reversed().filter { i in
                    let numbers = Set(TextPolicy.matches(safe[i].assistant.uppercased(), #"Q[0-9]+"#))
                    return !numbers.isDisjoint(with: labels)
                }.prefix(5)
                guard !ranked.isEmpty else { return .empty("未找到题号 · 仅当前草稿") }
                let turns = ranked.reversed().map { safe[$0] }
                let selected = prepare(turns, draft: draft, scope: .five, budget: budget)
                let supplied = Set(
                    selected.turns.flatMap { TextPolicy.matches($0.assistant.uppercased(), #"Q[0-9]+"#) })
                guard Set(labels).isSubset(of: supplied) else { return .empty("题号不完整 · 仅当前草稿") }
                return selected
            }
            let query = tokens(draft), spec = ids(draft)
            let keys = safe.map { tokens(String($0.user.prefix(8000)) + " " + clip($0.assistant, 1800)) }
            let codes = safe.map { ids($0.user + " " + clip($0.assistant, 1800)) }
            let scores = keys.indices.map { i in
                keys[i].intersection(query).count + (!spec.isDisjoint(with: codes[i]) ? 100 : 0)
            }
            let last = safe.count - 1
            let recent =
                spec.isEmpty && draft.count <= 48
                && draft.range(
                    of:
                        #"(?i)^(?:那|就|好的|全部|都|照|按|再|继续|换个|还是|同上|选第|基于刚才|第.{1,2}[项个套]|go with|as you suggested)"#,
                    options: .regularExpression) != nil
                && followUp(draft)
            let anchor =
                recent ? last : (scores.indices.reversed().max(by: { scores[$0] < scores[$1] }) ?? last)
            if !spec.isEmpty && scores[anchor] < 100 { return .empty("未匹配该编号 · 仅当前草稿") }
            let anchorKeys = keys[anchor], anchorIDs = spec.isEmpty ? codes[anchor] : spec
            var ranked = [(Int, Int)]()
            var linked = false
            for i in keys.indices {
                let t = safe[i].user
                let same = !anchorIDs.isDisjoint(with: codes[i])
                let conflict = !anchorIDs.isEmpty && !codes[i].isEmpty && !same
                let correction =
                    Self.correction.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil
                let overlap = keys[i].intersection(anchorKeys).count
                let connected =
                    linked && !conflict && (correction || continues(t) || (t.count < 70 && followUp(t)))
                let related =
                    !conflict
                    && (same || i == anchor || connected
                        || (!recent && anchorIDs.isEmpty && (scores[i] > 0 || overlap >= 2)))
                linked = related
                if related {
                    ranked.append(
                        (
                            i,
                            (i == anchor ? 10000 : 0) + (correction ? 500 : 0) + (same ? 100 : 0)
                                + min(scores[i], 30) + min(overlap, 6)
                        ))
                }
            }
            // Carry a chain of short corrections back to the nearest substantive request.
            if anchor == last && spec.isEmpty && codes[last].isEmpty {
                var i = last
                while i > 0 && last - i < 4 {
                    let t = safe[i].user
                    guard
                        t.count <= 90
                            && (continues(t) || followUp(t)
                                || correction.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil)
                    else { break }
                    i -= 1
                    if let entry = ranked.firstIndex(where: { $0.0 == i }) {
                        ranked[entry].1 += 80
                    } else {
                        ranked.append((i, 80))
                    }
                    if !codes[i].isEmpty { break }
                }
            }
            ranked.sort { $0.1 == $1.1 ? $0.0 > $1.0 : $0.1 > $1.1 }
            safe = ranked.prefix(5).map { $0.0 }.sorted().map { safe[$0] }
        }
        var result = [Turn](), remaining = budget
        for (index, t) in safe.reversed().enumerated() {
            let left = safe.count - index
            let target = min(remaining, max(1, remaining / left + (left > 1 ? remaining / (left * 2) : 0)))
            let q = clip(t.user, max(target / 2, target - t.assistant.count))
            let a = clip(t.assistant, target - q.count)
            result.append(Turn(user: q, assistant: a))
            remaining -= q.count + a.count
        }
        let label = "参考 \(result.count) 轮" + (filtered ? " · 已过滤" : "")
        return History(turns: result.reversed(), label: label)
    }
}

// Only in-memory digests and indices travel with a revision. No transcript text persists.
struct TurnMask: Equatable, Sendable {
    let fingerprints: [Data]
    var selected: Set<Int>
    init(_ history: History) {
        fingerprints = history.turns.map { turn in
            let bytes = Data((String(turn.user.utf8.count) + "|" + turn.user + turn.assistant).utf8)
            return Data(SHA256.hash(data: bytes))
        }
        selected = Set(fingerprints.indices)
    }
    func filter(_ history: History) throws -> History {
        if selected.isEmpty { return .empty("仅当前草稿") }
        guard TurnMask(history).fingerprints == fingerprints else {
            throw Problem("可用上文已变化，未提交。请重新预览并确认")
        }
        let included = history.turns.enumerated().compactMap {
            selected.contains($0.offset) ? $0.element : nil
        }
        return History(turns: included, label: "已参考 \(included.count) 轮")
    }
}

enum ContextChoice: String, CaseIterable {
    case smart = "智能引用", fixed = "指定轮数", none = "仅草稿"
}

// Retry metadata lives only with the in-memory attempt/revision. Never persist the
// original text, selected passage, project notes or preferences here.
struct RetryScope: Equatable, Sendable {
    enum Passage: Equatable, Sendable {
        case whole
        case selected(NSRange, reference: Bool)
    }
    var passage: Passage = .whole
    var selectedOnly: Bool {
        if case .selected(_, let reference) = passage { return !reference }
        return false
    }
    var hasSelection: Bool {
        if case .selected = passage { return true }
        return false
    }
    var privacy: PrivacyPolicy
    var mask: Bool
    var single: Bool
    var attachments: Data?
    // Only what the user entered in the clarification sheet. Never store a copy of
    // the draft or the selected history. Retry is tied to the same source and time window.
    private struct Addition: Equatable, Sendable {
        let digest: Data
        let suffix: String
        let created: Date
    }
    private var addition: Addition?
    mutating func rememberClarification(from source: String, to confirmed: String, at date: Date = Date())
        throws
    {
        _ = try TextPolicy.validate(confirmed)
        guard confirmed.utf8.starts(with: source.utf8) else { throw Problem("原稿已变化，请重新确认补充要求") }
        let suffix = String(decoding: confirmed.utf8.dropFirst(source.utf8.count), as: UTF8.self)
        guard suffix.isEmpty || suffix.hasPrefix("\n") else { throw Problem("请重新确认补充要求") }
        addition =
            suffix.isEmpty
            ? nil
            : Addition(
                digest: Data(SHA256.hash(data: Data(source.utf8))), suffix: suffix, created: date)
    }
    func clarified(_ source: String, at date: Date = Date()) throws -> String {
        guard let addition else { return source }
        guard (0..<600).contains(date.timeIntervalSince(addition.created)),
            addition.digest == Data(SHA256.hash(data: Data(source.utf8)))
        else { throw Problem("原稿已变或补充要求已过期，请重新优化") }
        return try TextPolicy.validate(source + addition.suffix)
    }

    init(_ policy: PrivacyPolicy, previous: Self?, defaults: UserDefaults = .standard) {
        privacy = policy
        mask = defaults.bool(forKey: "v4.mask") || previous?.mask == true
        single = defaults.bool(forKey: "v4.single") || previous?.single == true
        passage = previous?.passage ?? .whole
        attachments = previous?.attachments
        addition = previous?.addition
    }
    func checkSelection(_ partial: Bool, range: NSRange?, original: String, current: String) throws {
        switch passage {
        case .selected(let expected, _):
            guard partial, range == expected, original.utf16.elementsEqual(current.utf16) else {
                throw Problem("原选区已变化，未提交。请重新选中文字后点优化")
            }
        case .whole:
            guard !partial else { throw Problem("请取消选区再重试全文，或点优化重新选择范围") }
        }
    }
    mutating func record(_ packet: Delivery) -> Bool {
        let profile = packet.guide.frozenProfile ?? ""
        let supplement = packet.guide.supplement
        let receivers = [packet.main, packet.review].flatMap {
            [$0.id.uuidString, (try? $0.endpoint().absoluteString) ?? "", $0.model]
        }
        let parts = receivers + [profile, supplement]
        let signature = Data(SHA256.hash(data: Data(parts.map { "\($0.utf8.count)|" + $0 }.joined().utf8)))
        let changed = attachments != nil && attachments != signature
        attachments = signature
        privacy = packet.privacy
        mask = mask || packet.maskRequested
        single = packet.cap == 1
        return changed
    }
}

struct RunOptions: Equatable, Sendable {
    var speed: Speed
    var style: Style
    var history: HistoryOptions
    var review: Bool
    var baseline: HistoryOptions
    var mask: TurnMask? = nil
    var retryScope: RetryScope? = nil
    var choice: ContextChoice {
        if !history.enabled { return .none }
        return history.automatic || history.scope == .related ? .smart : .fixed
    }
    var contextTitle: String {
        switch choice {
        case .smart:
            return history.automatic
                ? (history.scope == .related ? "智能引用 · 仅追问" : "追问时取" + history.scope.label) : "智能筛选 · 每次"
        case .fixed: return history.scope.label
        case .none: return "仅当前草稿"
        }
    }
    static var current: Self { load(.standard) }
    static func load(_ d: UserDefaults) -> Self {
        let global = HistoryOptions(
            enabled: !d.bool(forKey: "noHistory"), automatic: !d.bool(forKey: "alwaysHistory"),
            scope: Scope(rawValue: d.integer(forKey: "historyScope")) ?? .related)
        var h = global
        if d.bool(forKey: "draftDefault34") { h.enabled = false }
        return Self(
            speed: Speed(rawValue: d.integer(forKey: "speed3")) ?? .smart,
            style: Style(rawValue: d.integer(forKey: "approach3")) ?? .smart, history: h,
            review: d.bool(forKey: "review"), baseline: global)
    }
    mutating func choose(_ value: ContextChoice, rounds: Scope = .three) {
        mask = nil
        history.enabled = value != .none && baseline.enabled
        if value == .smart { history.automatic = true; history.scope = .related }
        if value == .fixed { history.automatic = false; history.scope = rounds == .related ? .three : rounds }
    }
    func constrained(by latest: HistoryOptions) -> Self {
        var next = self
        // Never widen a saved request when the user's privacy settings have since changed.
        if !latest.enabled || !baseline.enabled || latest != baseline {
            next.history.enabled = false; next.mask = nil
        }
        if mask?.selected.isEmpty == true { next.history.enabled = false }
        return next
    }
    func apply(_ history: History) throws -> History {
        guard self.history.enabled else { return .empty("仅当前草稿") }
        return try mask?.filter(history) ?? history
    }
    func save(in d: UserDefaults = .standard) {
        d.set(speed.rawValue, forKey: "speed3"); d.set(style.rawValue, forKey: "approach3")
        d.set(review, forKey: "review")
        guard !d.bool(forKey: "noHistory"), baseline.enabled else { return }
        d.set(!history.enabled, forKey: "draftDefault34")
        if history.enabled {
            d.set(!history.automatic, forKey: "alwaysHistory")
            d.set(history.scope.rawValue, forKey: "historyScope")
        }
    }
}
