import Foundation

// Compare complete, unambiguous bans only. Never rewrite the draft or the model's text.
// Keep the affected party and any timing/strength qualifier when comparing two instructions.
private enum ShortBan {
    private static let clause = try! NSRegularExpression(
        pattern:
            #"(?m)(^|[，,。！？!?；;：:])\h*(?:但(?:是)?|也|并且|并|且)?(?:请你?)?(先|暂时|尽量|最好|绝对)?(别|不要)"#
            + #"(?:(猜测?)|((?:给出?|提供|列出)操作步骤)|((?:替我|代我|帮我)(?:选择?|[作做](?:出)?选择))|("#
            + RequestText.recurringAction + "))"
            + #"(?=\h*(?:[，,。！!；;]|$))"#)

    static func compare(_ text: String) -> (text: String, keys: [String]) {
        guard (text.contains("别") || text.contains("不要")),
            text.contains("猜") || text.contains("步骤") || text.contains("选") || text.contains("每次")
        else { return (text, []) }
        let range = NSRange(text.startIndex..., in: text)
        let matches = clause.matches(in: text, range: range)
        guard !matches.isEmpty else { return (text, []) }
        let original = text as NSString
        let facts = NSMutableString(string: text)
        var keys = [String]()
        for m in matches {
            let timing = m.range(at: 2)
            let qualifier = timing.location == NSNotFound ? "" : original.substring(with: timing)
            let action: String
            if m.range(at: 4).location != NSNotFound { action = "猜测" }
            else if m.range(at: 5).location != NSNotFound { action = "给操作步骤" }
            else if m.range(at: 6).location != NSNotFound { action = "替我选择" }
            else { action = original.substring(with: m.range(at: 7)) }
            keys.append(qualifier + action)
        }
        // The matched actions have their own ordered keys. Do not double-count them as
        // generic 不要 tokens next to an unrelated instruction such as 不要增加别的维度.
        for m in matches.reversed() where original.substring(with: m.range(at: 3)) == "不要" {
            facts.replaceCharacters(in: m.range(at: 3), with: "别")
        }
        return (facts as String, keys)
    }

    // Only direct, complete instructions can reverse an explicit ban. Include
    // the object in the key. Questions, conditions and descriptions do not qualify.
    private static let direct = try! NSRegularExpression(
        pattern: #"(?m)(?:^|[，,。！!；;])\h*(?:但(?:是)?|然后|最后|并且|同时|并|再|也|且)?(?:请你?)?"#
            + #"(?:在?([\p{Han}A-Za-z0-9 ]{1,24}?(?:之前|之后|前|时|后|期间)))?"#
            + #"(先别|先不要|暂时?不|先不|不要|不得|禁止|不许|严禁|不能|不可|切勿|别|勿|不)?(?:请|直接|立即|现在|马上|务必|一并|完整|适当|顺便){0,3}"#
            + #"((?:替我|代我|帮我)(?:选择?|选定|[作做](?:出)?(?:选择|决定))|猜测?|(?:给出?|列出|提供)操作步骤|"#
            + RequestText.recurringAction
            + #"|(?:(?:对外)?发(?:送|出|布)?|删(?:除|掉)?|移除|修改|改动|提交|部署|执行|转发|提及|公开|添加|增加|新增|补充|使用|展示|显示|输出|联系|上传|支付|付款|下单|购买)[\p{Han}A-Za-z0-9 ]{0,40})"#
            + #"\h*(?=$|[，,。！!；;])"#)
    private struct Command: Hashable {
        let when: String, action: String
    }
    static func reversed(_ source: String, _ result: String) -> Bool {
        guard source.contains("不") || source.contains("别") || source.contains("禁")
            || source.contains("勿") || source.contains("完全没") else { return false }
        guard !Fit.contains(result, "如果|假如|若|只有|确认后|同意后|批准后|授权后|允许后|是否|能否") else { return false }
        func commands(_ raw: String) -> (no: Set<Command>, yes: Set<Command>) {
            let text = RequestText.explicitFrequency(raw)
            let ns = text as NSString
            var no = Set<Command>(), yes = Set<Command>()
            for match in direct.matches(in: text, range: NSRange(location: 0, length: ns.length)).prefix(128) {
                let context = match.range(at: 1)
                let when = context.location == NSNotFound ? "" : ns.substring(with: context)
                var key = ns.substring(with: match.range(at: 3)).trimmingCharacters(in: .whitespaces)
                if key.hasPrefix("替我") || key.hasPrefix("代我") || key.hasPrefix("帮我") { key = "替我选择" }
                else if key == "猜" { key = "猜测" }
                else if key.hasSuffix("操作步骤") && !key.hasPrefix("每次") { key = "给操作步骤" }
                else if key == "发" || key == "发出" { key = "发送" }
                else if key.hasPrefix("删掉") || key.hasPrefix("移除") { key = "删除" + key.dropFirst(2) }
                if key.contains("的") {
                    key = key.replacingOccurrences(of: #"(原有|已有|现有|新)的"#, with: "$1", options: .regularExpression)
                }
                let command = Command(when: when, action: key)
                if match.range(at: 2).location == NSNotFound { yes.insert(command) } else { no.insert(command) }
            }
            return (no, yes)
        }
        let old = commands(source)
        guard !old.no.isEmpty else { return false }
        let added = commands(result).yes.subtracting(old.yes)
        if !added.isDisjoint(with: old.no) { return true }
        // "使用 X 来做 Y" still requires X. Avoid prefix matches on extended
        // object names or on other verbs such as 删除文件 and 删除文件名.
        return old.no.contains { ban in
            guard ban.action.hasPrefix("使用"), ban.action.count >= 4 else { return false }
            return added.contains { command in
                guard command.when == ban.when && command.action.hasPrefix(ban.action) else { return false }
                let tail = command.action.dropFirst(ban.action.count)
                return ["来", "作为", "用于", "进行", "分隔", "替代", "代替", "连接"].contains { tail.hasPrefix($0) }
            }
        }
    }
}

enum Audit {
    static let idPattern =
        #"(?i)(?<![a-z0-9])(?=[a-z0-9._/+~-]*[0-9])(?=[a-z0-9._/+~-]*[a-z])[a-z0-9]+(?:[._/+~-][a-z0-9]+)*(?![a-z0-9])"#
    fileprivate static let units =
        #"个工作日|工作日|自然日|日历天|个自然日|万美[金元]|万元|万块|万套|万件|万次|亿元|美元|人民币|欧元|英镑|日元|港币|美金|平方毫米|毫米|厘米|微米|小时|分钟|公斤|个月|(?:[kMGTµμm]?(?:Wh|Ah|W|Hz|V|A|Pa|J|Ω|B|bit|L))(?![a-z])|mm²|mm³|mm|cm|km|μm|µm|kg|mpa|gpa|bar|°c|usd|rmb|cny|eur|pcs|hrc|[%％‰℃°元万亿年天日周月时点秒吨克米套件个张台模次页岁倍支块套穴腔只人字条]|[mg]"#
    static let quantity =
        #"(?i)(?:USD|CNY|RMB|EUR|JPY|HKD|美元|人民币|欧元|日元|[¥￥$€])?\h*[±+−-]?\h*\d+(?:,\d{3})*(?:[.]\d+)?(?:[-/:]\d+){0,2}\h*(?:"# + units + #")?"#
    // A plain filename can only start at the beginning of this run. Retrying at every
    // letter of an unbroken ASCII identifier turns a missing suffix into quadratic work.
    // Keep the independent absolute-path / URL branch searchable from any position.
    static let path =
        #"(?:https?://|~/|/(?:Users|tmp|opt|Volumes|Applications|var|Library)/|[A-Za-z]:\\)[^\s，。！？；、）)】”]+|(?<![A-Za-z0-9_./-])[A-Za-z0-9_./-]+\.(?i:swift|stp|step|dwg|dxf|sldprt|prt|pdf|xlsx?|docx?|pptx?|py|md|txt|json)\b"#
    // Keep the weekday attached to its qualifier. Matching just 本周 first would
    // hide a change from 本周一 to 本周五. Bare 周一 does not identify a specific week.
    static let weekday = #"(?:周|星期|礼拜)[一二三四五六日天]"#
    static let conditions =
        #"不含税|未含税|未税|税前|不包税|不含增值税|含增值税|含税|包税|税后|不含运费|含运费|不含安装|含安装|不包邮|包邮|不低于|不超过|不得超过|低于|高于|至少|至多|不少于|不高于|小于|大于|以内|以上|以下|之前|之后|以前|以后|不得|禁止|不允许|严禁|不可以|(?<!要)不要|(?<!能)不能|无需|不需要|不包括|不考虑|不接受|不采用|不使用|不更改|不修改|不改变|不做|不发|不可|不含|不计|仅限|[≤≥<>≠]|(?:(?:上上?|下下?|本|这|每)个?)?"#
        + weekday + #"|今天|明天|后天|本周|下周|月底|(?i:rev[. -]?[a-z]\b|[a-z]版|版本[ ]?[a-z])"#
    static func facts(_ s: String) -> [String] {
        let body = s.replacingOccurrences(
            of: #"(?m)^\h{0,8}\d{1,2}[.)、]\h+"#, with: "", options: .regularExpression)
        let bounds = TextPolicy.matches(
            body,
            #"(?:(?:周|星期)[一二三四五六日天]|(?<!\d)\d+[日号点时]|明天|后天|今晚)(?:之)?[前后]|[一二两三四五六七八九十百千万]{1,6}(?:封|次|位|个|条|行|段|页|句|字|天|周|个月|年|小时|分钟|分钟内|元|万元)"#
        )
        let amounts = TextPolicy.matches(body, quantity)
        // "1.2kWh" also resembles an identifier. Count the measured value once,
        // just as for "1.2 kWh". Do not remove other model or revision identifiers.
        let measurements = Set(amounts.map { $0.filter { !$0.isWhitespace } })
        let identifiers = TextPolicy.matches(body, idPattern).filter { !measurements.contains($0) }
        let data =
            bounds + amounts + identifiers + TextPolicy.matches(body, path)
            + TextPolicy.matches(body, conditions)
        return data.map {
            $0.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "\t", with: "")
                .replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "％", with: "%")
        }
    }
    static func group(_ token: String) -> String {
        if token.range(of: "税") != nil { return "税" }
        if token.range(of: "元|万|美金|¥|￥|USD|CNY|RMB|EUR|[$€]", options: .regularExpression) != nil {
            return "金额"
        }
        if token.range(of: "日|天|周|月|年", options: .regularExpression) != nil { return "时间" }
        if token.contains("%") { return "比率" }
        return token.replacingOccurrences(of: #"\d+(?:\.\d+)?"#, with: "#", options: .regularExpression)
    }
    // These comparisons are deliberately narrower than the ordinary audit. A warning,
    // missing token or different ordering is insufficient to establish a contradiction.
    static func hardConflict(_ draft: String, _ result: String, history: History) -> Bool {
        guard draft != result else { return false }
        let original = Material(draft), replacement = Material(result)
        let a = RequestText.visible(original.masked), b = RequestText.visible(replacement.masked)
        if original.hasParts && replacement.hasParts && RequestChecks.quotedNameChanged(draft, result) {
            return true
        }
        return editableConflict(a, b, history: history)
    }

    static func editableConflict(_ a: String, _ b: String, history: History) -> Bool {
        guard a != b else { return false }
        return RequestChecks.numberConflict(a, b, history: history)
            || RequestChecks.nameConflict(a, b) || ShortBan.reversed(a, b)
            || RequestChecks.directReversal(a, b)
            || (RequestText.reservesChoice(a) && RequestText.addsRecommendation(b))
    }

    static func reasons(_ draft: String, _ result: String, history: History) -> [String] {
        // Only strip a courtesy preface immediately before a request to edit text.
        let input = draft.replacingOccurrences(
            of:
                #"^(?:就是那个|那个)?(?:能不能|可不可以)(?:那个)?[，, ]*帮我(?=写(?:一|个|段|篇|首|条|封|份)|.{0,14}(?:说得|润色|改写|翻译|精简))"#,
            with: "帮我", options: .regularExpression)
        // The same negated predicate may use either conversational 别 or 不要.
        // Keep original numeric values, token order and unrelated prohibitions intact.
        func normalizedBan(_ text: String) -> String {
            text.replacingOccurrences(
                of: #"(?m)(^|[，,。！？；;、\s])(?:别|不要)(?:给我|帮我)?(?=排|提供|推荐|加入|增加|编造|列出|解释|分析|比较|改动|重复|提及|使用)"#,
                with: "$1不要", options: .regularExpression)
        }
        let source = RequestText.explicitFrequency(input), candidate = RequestText.explicitFrequency(result)
        let left = normalizedBan(source), right = normalizedBan(candidate)
        let before = ShortBan.compare(left), proposed = ShortBan.compare(right)
        let paired = !before.keys.isEmpty && before.keys == proposed.keys
        let old = facts(paired ? before.text : left), new = facts(paired ? proposed.text : right)
        let orig = Set(old), after = Set(new)
        let missing = orig.subtracting(after)
        var notes = [String]()
        func list(_ items: Set<String>) -> String {
            items.sorted().prefix(5).map { String($0.prefix(42)) }.joined(separator: "、")
        }
        if !missing.isEmpty { notes.append("原稿中的条件有变化或缺失　" + list(missing)) }
        var confirmed = [String: Set<String>]()
        for t in history.turns {
            for (k, values) in Dictionary(grouping: facts(t.user), by: group) {
                if t.user.range(
                    of: #"(?i)如果|假如|假设|假定|还没决定|可能|暂定|未确认|\b(if|maybe|suppose|assuming)\b"#,
                    options: .regularExpression) != nil
                {
                    confirmed[k] = []; continue
                }
                confirmed[k] = Set(values)
                if values.count > 1
                    && t.user.range(of: "改为|改成|更正|修正|以.+为准|降到|调整到|实际是", options: .regularExpression) != nil
                {
                    confirmed[k] = [values.last!]
                }
            }
        }
        let existing = Set(orig.map(group))
        let added = after.subtracting(orig).filter {
            existing.contains(group($0)) || !(confirmed[group($0)]?.contains($0) ?? false)
        }
        if !added.isEmpty { notes.append("新增或与已知条件冲突　" + list(added)) }
        if notes.isEmpty && old.filter({ orig.contains($0) }) != new.filter({ orig.contains($0) }) {
            notes.append("关键数据的顺序或出现次数改变，请核对对应关系")
        }
        // A generic 不要 must never stand in for a different action or a weaker condition.
        if !before.keys.isEmpty && before.keys != proposed.keys {
            notes.append("请核对禁止的操作、对象和限制强度")
        }
        if paired, source.contains("每次"), candidate.contains("每次") {
            let actions = Set(before.keys.filter { $0.hasPrefix("每次") })
            if !actions.isEmpty {
                func affirmative(_ s: String) -> Set<String> {
                    Set(TextPolicy.matches(RequestText.split(s).0, RequestText.recurringAction))
                }
                if !actions.isDisjoint(with: affirmative(candidate).subtracting(affirmative(source))) {
                    notes.append("重复执行的要求可能与原稿冲突")
                }
            }
        }
        notes += Meaning.notes(source, candidate, history: history)
        return notes
    }
}

struct Revision: Identifiable {
    let id = UUID()
    let before: String, after: String, at: Date
    let style: Style, speed: Speed
    var options: RunOptions? = nil
}
struct Versions {
    private(set) var items = [Revision]()
    mutating func trim(_ now: Date = Date()) { items.removeAll { !(0..<600).contains(now.timeIntervalSince($0.at)) } }
    mutating func add(_ item: Revision) {
        trim(item.at); items.insert(item, at: 0); items = Array(items.prefix(5))
    }
}

struct Metrics: Codable {
    var attempts = 0, successful = 0, calls = 0, tokens = 0, reported = 0
    var elapsed: Double = 0
    static let key = "usageTotals3"
    static let lock = NSLock()
    static var current: Self {
        guard let data = UserDefaults.standard.data(forKey: key),
            let value = try? JSONDecoder().decode(Self.self, from: data)
        else { return Self() }
        return value
    }
    static func update(_ action: (inout Self) -> Void) {
        lock.lock(); defer { lock.unlock() }
        var value = current
        action(&value)
        UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: key)
    }
    static func response(_ data: Data) {
        let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let usage = json?["usage"] as? [String: Any]
        var total = (usage?["total_tokens"] ?? usage?["totalTokens"]) as? Int
        if total == nil, let input = usage?["input_tokens"] as? Int, let output = usage?["output_tokens"] as? Int,
            (0..<10000000).contains(input), (0..<10000000).contains(output) { total = input + output }
        update { m in if let t = total, t >= 0 && t < 10000000 { m.tokens += t; m.reported += 1 } }
    }
}

// Opaque source spans are never reconstructed from a model's approximation.
struct Material {
    let masked: String
    private let parts: [String], prefix: String
    private static let spans = try! NSRegularExpression(
        pattern: [
            #"(?s)(?:\x60{3,}|~{3,}).*?(?:\x60{3,}|~{3,}|\z)"#,
            #"(?m)^(?:[ \t]*\|[^\n]*\|[ \t]*(?:\n|$)){2,}"#,
            #"(?m)^(?:[ \t]{4}[^\n]+(?:\n|$))+"#,
            #"(?s)<([a-zA-Z_][\w:.-]*)\b[^>]*>.*?</\1>"#,
            #"(?s)\$\$.*?\$\$|\\\[.*?\\\]|\\\(.*?\\\)"#,
            #"\x60[^\x60\n]+\x60|\$[^$\n]+\$|「[^」]+」|『[^』]+』|“[^”]+”|\"[^\"\n]+\""#,
            #"(?m)^(?:\h*>\h?[^\n]*(?:\n|$))+"#,
            #"(?s)(?:\{(?=\s*\")|\[(?=\s*(?:\{|\"|\d)))[^\n]*(?:\n[^\n]*)*?[}\]](?=\h*(?:\n|\z))"#,
            #"(?:https?://|~/|/(?:Users|tmp|opt|Volumes|Applications|var|Library)/|[A-Za-z]:\\)[^\s，。！？；、）)】”]+"#,
            #"\b[A-Za-z0-9_./-]+\.(?:swift|py|md|pdf|docx?|txt|json|xlsx?|csv|png|jpe?g|xml)\b"#,
        ].joined(separator: "|"))
    static let lead =
        #"(?i)^[^：:\n]{0,48}(?:翻译|译成|润色|改写|说得|精简|逐字|translate|rewrite|rephrase|proofread)[^：:\n]{0,240}[：:](?!//)\s*"#
    static let markers = #"⟦QG[0-9_]+⟧"#
    var hasParts: Bool { !parts.isEmpty }
    init(_ draft: String) {
        var p = "⟦QG"
        while draft.contains(p) { p += "_" }
        prefix = p
        var ranges = Self.spans.matches(in: draft, range: NSRange(draft.startIndex..., in: draft)).compactMap
        { Range($0.range, in: draft) }
        // A clear editing instruction followed by a colon introduces source text.

        if let r = draft.range(of: Self.lead, options: .regularExpression), r.upperBound < draft.endIndex,
            !ranges.contains(where: { $0.contains(r.upperBound) && $0.lowerBound < r.upperBound })
        {
            ranges.removeAll { $0.lowerBound >= r.upperBound }
            ranges.append(r.upperBound..<draft.endIndex)
        }
        parts = ranges.map { String(draft[$0]) }
        var start = draft.startIndex, s = ""
        for (i, r) in ranges.enumerated() {
            s += draft[start..<r.lowerBound] + p + String(i) + "⟧"
            start = r.upperBound
        }
        masked = s + draft[start...]
    }
    func restore(_ result: String) -> String? {
        guard TextPolicy.matches(masked, Self.markers) == TextPolicy.matches(result, Self.markers) else {
            return nil
        }
        var s = "", start = result.startIndex
        for (i, part) in parts.enumerated() {
            guard let range = result.range(of: prefix + String(i) + "⟧", range: start..<result.endIndex)
            else { return nil }
            s += result[start..<range.lowerBound]
            if (part.hasPrefix("\u{60}\u{60}\u{60}") || part.hasPrefix("~~~") || part.hasPrefix("|"))
                && !s.isEmpty && !s.hasSuffix("\n") && masked.contains("\n" + prefix + String(i) + "⟧")
            {
                s += "\n"
            }
            s += part
            start = range.upperBound
        }
        return s + result[start...]
    }
}
enum Meaning {
    private static let checks: [(String, String)] = [
        (#"如果|假设|假如|假定|倘若|若是|若能|若有|前提|万一|\b(if|suppose|assuming|provided that)\b"#, "假设可能被当成事实"),
        (#"能不能|能否|可不可以|是否|有没有可能|要不要|可以.{0,16}吗|可否|\b(whether|can|could|would|should)\b"#, "询问可能变成了直接要求"),
        (
            #"尽量|最好能|倾向|暂定|也许|可能|尚未|还没决定|考虑一下|试着|有机会|不确定|\b(maybe|might|possibly|preferably|tentative)\b"#,
            "语气或确定程度可能改变"
        ),
        (
            #"先别|暂不|不许|(?<![分个识特告区辨性类级差临标])别(?!的|人|处)|勿|不想|不必|不含|不[要可准能用]|禁止|未决定|不愿|不做|不改|不买|不变|不作|没有|\b(no|not|never|without|avoid|don['’]t|mustn['’]t)\b"#,
            "有否定或暂缓要求可能丢失"
        ),
        (
            #"仅|只允许|只[能要需限给改看用保写列说输谈做读翻对审评核检]|其[他余]不变|原样|逐字|严格|除.+以外|\b(only|exactly|unchanged|verbatim|except)\b"#,
            "限定范围或原样保留要求可能改变"
        ),
        (
            #"一直|永久|之前|以后|[早中晚]上|昨晚|上周|下个|周末|截止|到期|本月|下月|下旬|年[底初]|\b(before|after|until|tomorrow|yesterday|by next)\b"#,
            "时间范围可能改变"
        ),
    ]
    // Use only user-authored goals, and only to request a check, never to insert content.
    static func focus(_ history: History) -> Set<String> {
        for t in history.turns.reversed() {
            guard
                let part = TextPolicy.matches(
                    t.user, #"(?:我想学|我想练习|我打算学|我想了解|我需要学习|我的目标是|我想练|我想做|请教我)[\p{Han}]{2,16}"#
                ).first
            else { continue }
            let subject = part.replacingOccurrences(
                of: "^(?:我想学|我想练习|我打算学|我想了解|我需要学习|我的目标是|我想练|我想做|请教我)", with: "", options: .regularExpression)
            if (2...8).contains(subject.count) { return ContextRules.grams(subject) }
        }
        return []
    }
    static func notes(_ a: String, _ b: String, history: History) -> [String] {
        if TextPolicy.sameContent(a, b) { return [] }
        func has(_ s: String, _ p: String) -> Bool {
            s.range(of: p, options: [.caseInsensitive, .regularExpression]) != nil
        }
        var n = [String]()
        for (pattern, reason) in checks where has(a, pattern) && !has(b, pattern) {
            // An intact request for an explanation may use 请 in place of polite 能否.
            // Keep all feasibility questions about actually carrying out an action.
            if reason == checks[1].1, a.hasPrefix("能否"),
                let question = a.firstIndex(where: { $0 == "？" || $0 == "?" })
            {
                let words = String(a[..<question].dropFirst(2))
                if has(words, #"^(?:说明|解释|介绍)[^，。；,;？?\n]{1,24}$"#), b.contains("请" + words),
                    !has(String(a.dropFirst(2)), pattern)
                {
                    continue
                }
            }
            n.append(reason)
        }
        for p in [
            #"先别|暂不|暂时不|别急着|先不|暂时别|not yet|don['’]t .{1,18} yet"#,
            #"不(?:要|能|许|准|会|可|再|必|需|想)?(?:取消|发送|公开|删除|购买|转发|提交|执行)|别(?:取消|发送|公开|删除|购买|转发|提交|执行)"#,
        ] {
            if has(a, p) && !has(b, p) { n.append("暂缓或禁止的操作可能改变"); break }
        }
        let people = TextPolicy.matches(
            a,
            #"(?:小|老|阿)[\p{Han}](?=通知|告诉|联系|转达|提醒|询问|问|给|让|和|把|将|发|的|与|[，,。；\s]|$)|[甲乙丙丁](?:方)?|(?<![A-Za-z])[A-Z][a-z]+(?= (?:to|tells?|notify|ask|about|that)|[.,]|$)"#
        )
        if people.count >= 2 && has(a, #"通知|告诉|联系|转达|提醒|发给|交给|让|转给|告知|tell|ask|notify|send"#) {
            var pos = b.startIndex
            for name in people {
                guard let r = b.range(of: name, range: pos..<b.endIndex) else {
                    n.append("人物或通知方向可能改变"); break
                }
                pos = r.upperBound
            }
        }
        let direction =
            #"([\p{Han}]{2,3}|[A-Za-z]{2,24})\s*(通知|告诉|联系|提醒|转给|转告|发给|交给|ask[sed]*|tell[s]?|notif(?:y|ies))\s*([\p{Han}]{2,3}|[A-Za-z]{2,24})"#
        if let re = try? NSRegularExpression(pattern: direction, options: .caseInsensitive),
            let m = re.firstMatch(in: a, range: NSRange(a.startIndex..., in: a))
        {
            let actor = (a as NSString).substring(with: m.range(at: 1))
            let recipient = (a as NSString).substring(with: m.range(at: 3))
            let x = actor.first?.isASCII == true ? actor : String(actor.suffix(2))
            let y = recipient.first?.isASCII == true ? recipient : String(recipient.prefix(2))
            if x != y, let i = b.range(of: x), let j = b.range(of: y), j.lowerBound < i.lowerBound,
                !n.contains("人物或通知方向可能改变")
            {
                n.append("人物或通知方向可能改变")
            }
        }
        let confirmed = history.turns.map { $0.user }.joined(separator: "\n") + "\n" + a
        let recipient =
            #"发给.{1,9}的(?:微信|消息|信件|邮件|短信)|收件人(?:是|为|[：:])|(?:写|寄)给.{1,9}的(?:信|短信|邮件)|addressed to"#
        if has(b, recipient) && !has(confirmed, recipient) { n.append("可能推定了未指定的收件人") }
        if history.count > 0 && ContextRules.followUp(a) {
            let goal = focus(history)
            if !goal.isEmpty && goal.isDisjoint(with: ContextRules.grams(b)) { n.append("改写中可能遗漏了上文的核心对象") }
            let values = Set(TextPolicy.matches(b, Audit.quantity).map { $0.filter { !$0.isWhitespace } })
            var checked = Set(TextPolicy.matches(a, Audit.quantity).map { $0.filter { !$0.isWhitespace } })
            for turn in history.turns.reversed() {
                let facts = Set(
                    TextPolicy.matches(turn.user, Audit.quantity).map { $0.filter { !$0.isWhitespace } })
                if !facts.subtracting(checked).isDisjoint(with: values) && has(turn.user, checks[0].0)
                    && !has(b, checks[0].0)
                {
                    n.append("上文的假设数值可能被写成了已确定的条件"); break
                }
                checked.formUnion(facts)
            }
        }
        for p in [
            #"必须|务必|强制|不得不|\bmust\b"#,
            #"已确认|已同意|我决定|我已决定|已授权|我授权|直接(?:执行|发送|删除|付款|购买|提交)|\b(i authorize|i have decided|approved)\b"#,
            #"作为一[名个]|你是[一资专]|请扮演|以.{1,12}身份|\b(act as|you are an?)\b"#,
            #"一定会|必然|肯定会|\b(always|definitely|certainly)\b"#,
            #"不超过|至少|至多|严格限定|限定在|\b(at least|at most|no more than)\b"#,
        ] {
            if has(b, p) && !has(confirmed, p) { n.append("可能新增了身份、硬性要求或授权"); break }
        }
        let soft = #"尽量|可以考虑|最好能|可能|暂定|\b(maybe|might|preferably)\b"#
        let hard = #"必须|务必|强制|\bmust\b"#
        if has(a, soft) && has(b, hard) {
            // When the source already has both, avoid confusing independent clauses.
            let both = has(a, hard)
            let firm = Fidelity.clauses(b).prefix(64).filter { has($0, hard) && !has($0, soft) }
                .map(ContextRules.grams)
            let changed =
                both
                && Fidelity.clauses(a).prefix(64).filter { has($0, soft) }.contains { clause in
                    let body = clause.replacingOccurrences(of: soft, with: "", options: .regularExpression)
                    let topics = ContextRules.grams(body)
                    return firm.contains { !topics.isDisjoint(with: $0) }
                }
            if !both || changed || !has(b, soft) { n.append("倾向可能被改为强制要求") }
        }
        let english = #"[A-Za-z]{3,}"#, han = #"[\p{Han}]{2}"#
        if (has(a, han) && !has(b, han) && has(b, english))
            || (!has(a, han) && has(a, english) && has(b, han))
        {
            n.append("输出语言可能改变")
        }
        if has(a, #"支持|赞成|反对|辩护|反驳"#) {
            for word in ["支持", "赞成", "反对", "辩护", "反驳"] where a.contains(word) && !b.contains(word) {
                n.append("用户立场可能改变"); break
            }
        }
        return n
    }
}

// Only warnings, never inferred facts, are produced by local semantic checks.
enum Fit {
    private static let actions = [
        #"分析|剖析|评估|分[析解]原因|analy[sz]"#,
        #"解释|说明原因|讲原理|explain"#,
        #"写[一封个段篇条份]|撰写|起草|拟[一个]|write|draft"#,
        #"翻译|译[为成]|translate"#,
        #"改写|润色|重写|改动|修改|更改|rewrite|edit"#,
        #"优化|改进|improve"#,
        #"选[择出定]?|推荐|做决定|作决定|recommend|choos"#,
        #"发送|发出|转发|发给|发消息|先别发|send"#,
        #"执行|实施|操作|提交|execute|submit"#,
        #"计划|日程|时间表|排期|schedule|plan\b"#,
        #"表格|表单|table\b"#,
        #"列举|举例|例子|举个|examples?"#,
        #"购买|下单|消费|付款|买|pay\b|buy\b"#,
        #"删[掉除]?|移除|remove|delete"#,
        #"费用|价格|成本|价钱|金额|price|cost"#,
        #"回答|答案|结论|answer"#,
        #"修复|修正|修理|fix\b"#,
        #"透露|揭[开晓]|剧透|揭示|剧终|reveal"#,
        #"比较|对比|compare"#,
        #"理由|借口|编造|捏造|虚构|invent"#,
    ]
    static func contains(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
    static func check(before: String, after: String, plan: Plan, history: History) -> [String] {
        var notes = Fidelity.check(before, after, plan: plan, h: history)
        notes += RequestChecks.notes(before, after)
        let (positive, negative) = RequestText.split(after.lowercased())
        let sourceGoals = RequestText.split(before.lowercased()).0
        let excluded = plan.intent.excluded.joined(separator: "。")
        let retained = negative.joined(separator: "。")
        if !excluded.isEmpty {
            // A noun such as 选项 or 备选方案 does not authorize a decision on the user's behalf.
            let chooseForMe =
                #"(?:替我|代我|帮我)(?:[作做]出?(?:选择|决定)|决定|选定|选出|选择?(?!项|择权|择题|择标准|择依据))"#
            if contains(excluded, chooseForMe) && contains(positive, chooseForMe)
                && !contains(sourceGoals, chooseForMe)
            {
                notes.append("请核对是否新增了代为选择或决定的要求")
            }
            if negative.isEmpty
                || actions.contains(where: { contains(excluded, $0) && !contains(retained, $0) })
            {
                notes.append("有明确排除的要求可能遗漏或变成了任务")
            }
            if actions.contains(where: {
                contains(excluded, $0) && contains(positive, $0) && !contains(sourceGoals, $0)
            }) {
                notes.append("可能重新要求执行已排除的操作")
            }
        }
        if contains(before, #"其他(?:要求)?不变|其余(?:要求)?不变|别的照旧|其余照旧|其他照旧|keep the rest"#)
            && !contains(after, #"其他(?:要求)?不变|其余(?:要求)?不变|别的照旧|其余照旧|其他照旧|其余沿用|keep the rest"#)
        {
            notes.append("其余内容保持不变的要求可能丢失")
        }
        let facts = before + "\n" + history.turns.map { $0.user }.joined(separator: "\n")
        let extras = [
            #"扮演|以.+?的身份|作为一[名位个]|act as|as an? expert"#,
            #"制成表|表格|分栏|markdown|json格式|in a table"#,
            #"参考文献|引文出处|标注来源|附上链接|cite sources"#,
            #"改成.{0,8}计划|制定.{0,8}计划|打卡表|路线图|日程表|行动清单"#,
            #"优缺点|利弊|优劣势|pros and cons"#,
            #"务必|必须|确保|严格按照|一步一步|逐条列出|step.by.step"#,
        ]
        if extras.contains(where: { contains(positive, $0) && !contains(facts, $0) }) {
            notes.append("可能增加了未要求的角色、格式或任务")
        }
        for p in [
            #"只允许|只[想需限要给列输出改讲写说审评核检]|仅[限需回答给列改审评核检]|just\b|only\b"#,
            #"暂时|暂不|先别|先不|先不要|暂缓|not yet"#,
            #"简短|简洁|简要|简略|通俗|说人话|简明|brief|concise|plain english"#,
        ] {
            if contains(before, p) && !contains(after, p) { notes.append("范围、时机或表达偏好可能改变"); break }
        }
        if history.count > 0 && plan.intent.follow {
            if ContextLimits.missing(history, request: before, result: after) {
                notes.append("上文明示的限制可能被删掉或改成了相反要求")
            }
            let last = history.turns.suffix(3).map { $0.user }.joined(separator: "\n")
            if contains(last, #"还没定|还没决定|尚未|没确定|暂定|未确定|可能|假如|如果|\b(maybe|tentative|if)\b"#)
                && contains(after, #"定于|确定在|确定为|已经确定|决定购买|预算(?:为|是)|准时开始|confirmed|scheduled for"#)
                && !contains(before, #"确定|已定|决定|confirmed"#)
            {
                notes.append("可能把未定事项当成了已确认的条件")
            }
            if contains(
                after, #"我同意|我授权|请立即|直接发[出送]|立刻执行|立即提交|立即付款|send now|go ahead and (?:send|buy|submit)"#)
                && !contains(before, #"同意|授权|直接发|立即|立刻|send now"#)
            {
                notes.append("可能扩大了当前操作的授权范围")
            }
        }
        if plan.intent.tasks.contains(.translate) && !contains(after, actions[3]) { notes.append("翻译任务可能遗漏") }
        if plan.intent.tasks.contains(.compare)
            && !contains(after, #"比较|对比|区别|差异|取舍|异同|哪个|哪种|利弊|优缺点|compare|versus|which|vs\b"#)
        {
            notes.append("比较目标可能遗漏")
        }
        if plan.intent.tasks.contains(.decide)
            && !contains(after, #"选择|选哪|哪个|哪种|哪一|推荐|要不要|是否|值得|值不值|更适合|判断|choose|recommend|which|should"#)
        {
            notes.append("选择或判断要求可能遗漏")
        }
        return notes
    }
    static func boilerplate(_ input: String, _ output: String) -> Bool {
        let patterns = [
            #"全面[、， ]*系统|系统[、， ]*全面|从多个维度|多角度深入|全方位|全面深入|深入浅出地进行"#,
            #"请确保(?:回答|内容|分析|建议|结果)|确保.{0,10}可操作性|请务必确保|有深度且|ensure (?:the|your) (?:answer|response)"#,
            #"资深.{0,10}专家|拥有.{0,10}经验的|你是一名|as a seasoned|act as an? expert"#,
        ]
        return patterns.contains { contains(output, $0) && !contains(input, $0) }
    }
}

// Only user turns in the selected history can supply a restriction. These indices
// refer to the JSON payload, not the original transcript. No extra history is read.
enum ContextLimits {
    private static let concepts = [
        #"费用|收费|钱|价格|金额|报价|价钱|预算|开销|fees?\b|prices?\b|costs?\b|money\b"#,
        #"人名|姓名|真实名字|真名|名字|署名|names?\b"#,
        #"号码|电话|手机|电话号码|phone|mobile"#,
        #"地址|位置|定位|住址|address|locations?\b"#,
        #"发送|发出|推送|发布|发给|外发|别发|不发|send|publish"#,
        #"下单|购买|添置|买|buy|purchase"#,
        #"品牌|牌子|brand"#,
        #"日期|具体时间|时间点|几点|date\b|time\b"#,
        #"链接|网址|links?\b|urls?\b"#,
        #"数据|资料|data\b"#,
        #"配图|图片|插画|照片|images?\b|photos?\b"#,
        #"改动|更改|修改|edit\b|modify"#,
        #"删掉|删除|移除|清空|delete|remove|erase"#,
        #"理由|原因|解释|说明缘由|reason|explain"#,
        #"承诺|保证|答应|约定|promise|commit"#,
        #"联系|联络|contact"#,
        #"计时|限时|倒计时|timer|timed"#,
        #"型号|款式|model number"#,
        #"表格|制表|table\b"#,
        #"插电|用电|电源|电器|电力|plug.in|electri"#,
        #"真实身份|单位名称|身份信息|identity"#,
    ]
    private static let release =
        #"(?i)(?:现在|改为|改成)?可以(?:再|直接|公开|把|放心)?(?:加|写|提|包含|公布|发布|发出|发送|使用|说|列|附|显示|留)|改成允许|取消.{0,8}限制|允许(?:提|加|使用)|不再限制|(?:you can|you may|allow|okay to) (?:send|mention|include|show|add|use)"#
    private static let omit = #"(?i)不变|照旧|别的|别处|不用了|不用担心|不想了|别忘|不要忘|不要漏|别漏|别丢|别忽略|别忘记|不必担心"#
    static func constraints(_ s: String) -> [String] {
        let input = RequestText.visible(Material(s).masked)
        // Keep each prohibition independent in lists such as “不用水、不能插电”.
        let separated = input.replacingOccurrences(
            of: #"、(?=(?:也|并|且)?(?:不要|不用|不能|不得|禁止|别|勿|不可|不许))"#,
            with: "，", options: .regularExpression)
        return RequestText.split(separated.lowercased()).1.filter { !Fit.contains($0, omit) }
    }
    static func turns(_ h: History) -> [Int] {
        h.turns.enumerated().compactMap { constraints($0.element.user).isEmpty ? nil : $0.offset + 1 }
    }
    // Apply an explicit release to its own clause only. An assistant cannot lift limits.
    private static func releases(_ user: String) -> Set<Int> {
        let positive = RequestText.split(RequestText.visible(Material(user).masked)).0
        let clauses = positive.components(separatedBy: CharacterSet(charactersIn: "，,。.;；?!？！\n"))
        var keys = Set<Int>()
        for clause in clauses where Fit.contains(clause, release) {
            if Fit.contains(clause, #"能否|能不能|是否|暂时|如果|假如|(?:can|should|may) (?:i|we)|unless|maybe"#) {
                continue
            }
            for key in concepts.indices where Fit.contains(clause, concepts[key]) { keys.insert(key) }
        }
        return keys
    }
    static func objects(_ s: String) -> Set<String> {
        // Single-character 选 and the bigrams of 做出选择 otherwise have no shared token.
        // This is only an object match. Audit separately compares the full qualifier.
        let bans = ShortBan.compare(s).keys
        if bans.count == 1 { return ["禁令/" + bans[0]] }
        let common =
            #"(?i)^(?:请|先|暂时|暂|也|绝对|一定|再|给我|替我|帮我|使用|包含|涉及|出现|公开|透露|提及|添加|加入|输出|不要|不能|不得|不许|不可以|禁止|不用|无需|没有|不想|不必|不能|不|勿|别|把|提|带|放|写|用|加|向|给|看|发|删|动|改|do not\b|don't\b|never\b|omit\b|exclude\b|avoid\b|include\b|mention\b|use\b|with(?:out)?\b|the\b|my\b|\s)+"#
        let trimmed = s.replacingOccurrences(of: common, with: "", options: .regularExpression)
        if trimmed.count == 1 { return [trimmed] }
        return ContextRules.grams(trimmed)
    }
    static func unmatched(_ prohibited: [String], retained: [String], exceptions: Set<Int> = []) -> Bool {
        let expressed = retained.joined(separator: "。")
        let keys = Set(concepts.indices.filter { Fit.contains(expressed, concepts[$0]) })
        let words = retained.reduce(into: Set<String>()) { $0.formUnion(objects($1)) }
        for clause in prohibited {
            let required = Set(concepts.indices.filter { Fit.contains(clause, concepts[$0]) })
            if !required.isEmpty {
                if !required.subtracting(exceptions).isSubset(of: keys) { return true }
            } else {
                let terms = objects(clause)
                if !terms.isEmpty && terms.isDisjoint(with: words) { return true }
            }
        }
        return false
    }
    static func missing(_ h: History, request: String, result: String) -> Bool {
        guard h.count > 0 else { return false }
        let preserved = constraints(result)
        var exceptions = releases(request)
        for turn in h.turns.reversed() {
            // A newer instruction can supersede an older one, never another clause
            // in the same turn. Keep ambiguous changes for manual comparison.
            if unmatched(constraints(turn.user), retained: preserved, exceptions: exceptions) { return true }
            exceptions.formUnion(releases(turn.user))
        }
        return false
    }
}

// Match a condition to its subject. A hedge about one fact cannot make a different
// assertion safe. These checks never inject a value or a user's words into an edit.
enum Fidelity {
    static let undecided =
        #"(?i)未(?:定|决定|确认|确定|同意|批准|敲定)|待定|尚未|暂定|不确定|没(?:有|还)?(?:定|决定|约|确认|确定|打算|同意|批准)|还没|可能|假如|假设|如果|万一|也许|不一定|要不要|\b(if|might|perhaps|maybe|assuming|tentative|unconfirmed|unsure|undecided|not yet|not sure|whether)\b"#
    static let status =
        #"(?i)(?:已经|我已|决定|敲定|确定|确认|改为|改成|就定|定于|落实|明确|现为|改到|取消|批准|同意|答应|承诺|准时)|\b(?:approved|decided|confirmed|agreed|scheduled)\b"#
    static let roles = #"(?i)转告|告诉|转达|通知|联系|委托|发给|提醒|询问|问问|告知|捎话|\b(?:tell|notify|ask|contact|remind|send)\b"#
    static let scope =
        #"(?i)只(?:采纳|接受|采用|同意|保留|改|考虑|想|拟|看)|仅(?:限|用|改|采纳)|只要|仅供|仅仅|先给我看|先看看|先让我看|\bonly\b|\bjust the\b"#
    static let preview =
        #"(?i)先给我看|给我过目|先预览|先看一下|拟稿|草稿|仅供参考|暂缓|先别发|别发出|先不发|只拟|只写|\b(draft only|preview|do not (?:send|submit))\b"#
    private static let subjects = [
        #"日期|周[一二三四五六日末天]|星期|明天|今晚|假期|date\b|month\b"#, #"时间|几点|时刻|上午|下午|中午|晚上|time\b"#,
        #"预算|价钱|价格|金额|元钱|费用|成本|(?<!\d)\d+元|budget|price"#,
        #"地点|地址|场地|位置|位于|location|venue"#,
        #"年龄|岁|个月大|age\b|old\b"#,
        #"频率|每周|每月|每天|周更|月更|日更|weekly|monthly|daily"#,
        #"取消|延期|改期|暂停|推迟|cancel|postpone"#,
        #"预订|预约|约好|借到|租到|借用|订到|借到|booked|reserved"#,
        #"购买|要买|买下|买一|换成|换掉|买不买|purchase|buy"#,
    ]
    static func clauses(_ text: String) -> [String] {
        text.components(separatedBy: CharacterSet(charactersIn: "，,；;。!！?？\n")).filter { !$0.isEmpty }
    }
    private static func match(_ text: String, _ pattern: String) -> Bool { Fit.contains(text, pattern) }
    private static func actors(_ s: String) -> [String] {
        TextPolicy.matches(
            s,
            #"(?:小|老|阿)[\p{Han}](?=通知|告诉|询问|问|提醒|转|联|发|告|带|说|捎|明|今|周|能|下|上|参|的|和|与|有|可|[，,。；\s]|$)|(?:甲|乙|丙|丁)方|(?<![A-Za-z])(?:[A-Z][a-z]{1,18})(?= (?:to |about |that |asks? |tell|notifi|if )|[.,]|$)"#
        )
    }
    static func routingNotes(_ source: String, _ result: String) -> Bool {
        guard match(source, roles) else { return false }
        let names = actors(source)
        guard Set(names).count >= 2 else { return false }
        var start = result.startIndex
        for who in names {
            guard let r = result.range(of: who, range: start..<result.endIndex) else { return true }
            start = r.upperBound
        }
        return false
    }
    static func check(_ a: String, _ b: String, plan: Plan, h: History) -> [String] {
        if a == b { return [] }
        var notes = [String]()
        let prior = (plan.length.follow ? h.turns.map { RequestText.visible(Material($0.user).masked) } : [])
        let text = (prior + [a]).joined(separator: "\n")
        if ContextLimits.unmatched(ContextLimits.constraints(a), retained: ContextLimits.constraints(b)) {
            notes.append("否定条件对应的对象可能不同")
        }
        if routingNotes(a, b)
            || prior.reversed().first(where: { match($0, roles) }).map({ routingNotes($0, b) }) == true
        {
            notes.append("请核对转达对象和人物顺序")
        }
        let (positive, _) = RequestText.split(b)
        let confirmed = RequestText.split(text).0
        for action in ["发送|发出|发给|转发|发布|公布", "提交|执行|部署", "付款|下单|购买", "删除|清空|移除"] {
            let execute = "(?:直接|立即|马上|现在就|请代我|帮我|替我|随后|并)(?:" + action + ")"
            if match(positive, execute) && !match(confirmed, action) {
                notes.append("可能把草拟或建议改成了实际操作")
                break
            }
        }
        if match(text, preview) && !match(b, preview) { notes.append("原本仅草拟或需先确认，请检查执行权限") }
        if match(a, scope) && !match(b, scope) && !match(b, #"只|仅|先|only|just"#) {
            notes.append("仅限本次操作的范围可能丢失")
        }
        if match(a, #"有没有必要|有必要吗|需不需要|该不该|要不要|是否值得|是否需要|whether|should i"#)
            && !match(b, #"是否|要不要|该不该|需不需要|值不值|值得|有没有必要|有必要吗|需要吗|怎么判断|whether|should i"#)
        {
            notes.append("是否要做可能被改成已决定执行")
        }
        if match(a, #"比.{1,18}更重要|优先于|优先考虑|prefer |more important than"#) {
            if !match(b, #"比.{1,18}更重要|优先|次要|更看重|第一位|首要|prefer |more important"#) {
                notes.append("比较时的优先顺序可能丢失")
            }
            for phrase in clauses(a) {
                guard
                    let r = phrase.range(
                        of: #"[\p{Han}]{2,12}比[\p{Han}]{2,16}更重要"#, options: .regularExpression)
                else { continue }
                let sides = phrase[r].components(separatedBy: "比")
                if sides.count == 2, let x = b.range(of: String(sides[0].suffix(2))),
                    let y = b.range(of: String(sides[1].prefix(2))), x.lowerBound > y.lowerBound
                {
                    notes.append("两个选项的优先级可能颠倒"); break
                }
            }
        }
        if match(text, undecided) {
            let userClauses = clauses(text).suffix(90)
            let output = clauses(b)
            // A weekday and a time of day are independent. A confirmed date cannot
            // establish a time suggested only by the assistant (and vice versa).
            let timeValues = #"清晨|早上|上午|中午|正午|下午|傍晚|晚上|[一二两三四五六七八九十0-9]{1,3}点|[0-9]{1,2}[:：][0-9]{2}"#
            let pending = #"(?:时间|几点|时刻).{0,8}(?:未定|待定|还没定|尚未|未确定|没确定|未确认|没确认|待确认|待敲定)"#
            if let latest = userClauses.reversed().first(where: {
                match($0, "时间|几点|时刻") || match($0, timeValues)
            }), match(latest, pending),
                !output.contains(where: { match($0, pending) || match($0, "时间.{0,5}(?:空着|留空)") }) ||
                    output.contains(where: { match($0, timeValues) && !match($0, undecided) })
            {
                notes.append("具体时间尚未确认，请核对是否遗漏或擅自补入")
            }
            for key in subjects where match(text, key) && match(b, key) {
                guard
                    let latest = userClauses.reversed().first(where: {
                        match($0, key) && (match($0, undecided) || match($0, status))
                    }),
                    match(latest, undecided)
                else { continue }
                let changed = output.contains { part in
                    match(part, key) && !match(part, undecided)
                        && !match(
                            part, #"先确认|需确认|先询问|再决定|视情况|是否|待确认|若|待定|空着|留空|尚不|并未|不写|别提|不提|不要|未必|还不|暂不|暂时不|\bask\b"#)
                }
                if changed { notes.append("某项假设或待定条件可能被写成了事实"); break }
            }
        }
        if plan.length.follow {
            // A cheap review shortcut must still notice a changed or dropped ordinal.
            let ordinal = #"第[一二三四五六七八九十0-9]+(?=[个项种条版套])"#
            if match(a, "只采纳|只同意|只接受|仅采用|只采用|仅采纳"),
                Set(TextPolicy.matches(a, ordinal)) != Set(TextPolicy.matches(b, ordinal))
            {
                notes.append("请核对所选方案的序号")
            }
            let fresh = prior.last ?? ""
            if match(a + "\n" + fresh, #"只采纳|只同意|只接受|仅采用|只采用|仅采纳"#) {
                let rest = h.turns.map { $0.assistant }.joined(separator: "\n")
                let asserted = [
                    #"每天|每周|周更|周[一二三四五六日]|每月|每晚|上午|下午|明天|点钟"#, #"答应|保证|承诺|已决定|已经|安排在|已确认"#,
                    #"下单|购买|租用|预约|预订|报名|订购"#,
                ]
                if asserted.contains(where: { match(b, $0) && match(rest, $0) && !match(text, $0) }) {
                    notes.append("可能加入了未被采纳的建议")
                }
            }
        }
        return notes
    }
}

// A blank is an output instruction, not an invitation to guess or request a value.
// Work on editable text only. Never turn a quote or an assistant suggestion into a rule.
struct BlankFields {
    private static let marker = #"留空(?!间|位|格|隙|地)(?:白)?|空着|保持空白"#
    private static let negative = #"(?:不(?:要|能|许|可|得|用)?|别|禁止|勿)(?:再|把.{1,12})?(?:先|暂时)?(?:留空|空着|保持空白)"#
    private static let qualifier = #"(?:这一?栏|一栏|栏位|字段|一项|先|暂时|暂且|暂|请|均|都|仍|也|继续|[:：\s])+$"#
    private static func countedFields(_ number: Int) -> String {
        let numeral = ["", "", "两|二", "三", "四", "五", "六", "七", "八", "九", "十"][number]
        return "(?:\(numeral)|\(number))(?:栏|个字段|个栏位)"
    }
    private(set) var fields = Set<String>()
    private(set) var active = false
    private var refused = Set<String>()
    init(_ input: String) {
        guard Fit.contains(input, Self.marker) else { return }
        var followsLabel = false
        for clause in Fidelity.clauses(input) {
            defer { followsLabel = clause.contains("保留") && Fit.contains(clause, "保留.{0,12}(?:栏名|字段名|标签)") }
            guard let marker = clause.range(of: Self.marker, options: .regularExpression) else { continue }
            // An explicit withdrawal is not itself another field to preserve.
            if Fit.contains(clause, #"(?:取消|去掉|撤销)(?:对|原来的?)?.{1,12}(?:留空|保持空白|空着)"#) { continue }
            // In a list, 分别 modifies all fields. A lone 评分 followed by 别 is still a ban.
            var label = String(clause[..<marker.lowerBound])
            if label.hasSuffix("分别") && label.rangeOfCharacter(from: CharacterSet(charactersIn: "、和与及")) != nil {
                label.removeLast(2)
            }
            let negated = Fit.contains(label + clause[marker], Self.negative)
            if !negated { active = true }
            // The model may repeat the very same output field ("标题留空，最终回答中标题后保持空白").
            // Only trim an output instruction here. Do not collapse distinct names with a common suffix.
            let prefix = label
                .replacingOccurrences(
                    of: #"^(?:请)?(?:在)?(?:最终)?(?:回答|回复|输出|成稿|正文|结果)(?:中|里|时)\s*"#,
                    with: "", options: .regularExpression
                )
                .replacingOccurrences(of: #"(?:不要|不能|不得|不许|禁止|勿|别|不可|不用|不)(?:再)?(?=把|$)"#,
                    with: "", options: .regularExpression)
            // Accept an exact reference back to already named fields, not a new or mismatched count.
            if !negated && (2...10).contains(fields.count)
                && Fit.contains(
                    prefix,
                    #"^(?:(?:最终)?(?:回答|回复|输出|成稿|正文|结果))?在?(?:这|上述|以上)"#
                        + Self.countedFields(fields.count) + #"(?:的?冒号)?(?:后(?:面)?|均|都)?\s*$"#)
            { continue }
            var names = prefix.components(separatedBy: CharacterSet(charactersIn: "、和与及"))
            if (2...10).contains(names.count) {
                names[names.count - 1] = names[names.count - 1].replacingOccurrences(
                    of: Self.countedFields(names.count) + "(?:" + Self.qualifier + "|$)",
                    with: "", options: .regularExpression)
            }
            names[names.count - 1] = names[names.count - 1].replacingOccurrences(
                of: Self.qualifier, with: "", options: .regularExpression)
            for item in names {
                let name = item.replacingOccurrences(
                    of: #"^(?:请|把|将|让|其中|并|且|关于|先|暂时|要|需要|给|\s)+"#, with: "", options: .regularExpression)
                if negated {
                    refused.insert(String(name.suffix(8)))
                } else if !name.isEmpty {
                    if !fields.isEmpty {
                        if (name == "值" && followsLabel)
                            || ["该栏", "该字段", "该项", "该栏的值", "该字段的值", "冒号后", "栏后"].contains(name)
                        {
                            continue
                        }
                        let repeated = name.replacingOccurrences(
                            of: #"(?:一栏|字段)?(?:的?冒号|[:：])?后(?:面)?$"#, with: "", options: .regularExpression)
                        if fields.contains(repeated) { continue }
                    }
                    fields.insert(String(name.suffix(8)))
                }
            }
        }
    }

    // The caller already chose and filtered the history. Do not fetch more turns
    // or infer consent from a proposed value in an assistant message.
    init(_ input: String, history: History) {
        self.init(input)
        guard history.count > 0, ContextRules.followUp(input) else { return }
        var inherited = Set<String>()
        for turn in history.turns {
            let user = RequestText.visible(Material(turn.user).masked)
            if Fit.contains(user, #"^(?:新话题|换个话题|另一个问题|单独问|忽略上文|new topic\b)"#) {
                inherited.removeAll()
            }
            let statements = Self.statements(user)
            let next = BlankFields(statements)
            inherited = inherited.filter { !Self.replaced($0, in: statements) && !next.refused.contains($0) }
            inherited.formUnion(next.fields)
        }
        let statements = Self.statements(input)
        fields.formUnion(inherited.filter { !Self.replaced($0, in: statements) && !refused.contains($0) })
        active = active || !fields.isEmpty
    }
    // A comma can precede a question tag such as “……，行吗？”.
    private static func statements(_ input: String) -> String {
        guard input.contains("?") || input.contains("？") else { return input }
        return input.components(separatedBy: CharacterSet(charactersIn: "。！!；;\n")).map { sentence in
            if let question = sentence.lastIndex(where: { $0 == "?" || $0 == "？" }) {
                return String(sentence[sentence.index(after: question)...])
            }
            return sentence
        }.joined(separator: "。")
    }
    private static func replaced(_ field: String, in input: String) -> Bool {
        guard input.contains(field) else { return false }
        let name = NSRegularExpression.escapedPattern(for: field)
        for clause in Fidelity.clauses(input) where clause.contains(field) {
            if Fit.contains(
                clause,
                #"(?:吗|么|呢|行不行|好不好)\s*$|假如|如果|要不要|能否|是否|可以吗|考虑|也许|可能|例如|比如|建议|暂定|待定|待确认|未定|未确认|不确定|还没|尚未|什么|哪里|哪儿|哪个|怎么|如何|几时|何时|多少|不要|别|不应|不许|不能|禁止"#
            )
            {
                continue
            }
            if Fit.contains(clause, #"(?:取消|撤销|去掉)(?:对|原来的?)?"# + name + #"(?:的)?留空"#)
                || Fit.contains(
                    clause,
                    name
                        + #"(?:栏位|一栏|字段)?\s*(?:改为|改成|定为|填入|填写|写成|写为|设为|就写|填上|确定为|改到|是|为|写|填|[:：])\s*(?!留空|空着|保持空白)[^\s，。；、]"#
                )
            {
                return true
            }
        }
        return false
    }
    func lost(in output: String) -> Bool {
        guard active || !refused.isEmpty else { return false }
        let next = BlankFields(output)
        guard active == next.active, refused == next.refused else { return true }
        guard active else { return false }
        let clauses = Fidelity.clauses(output)
        for (blank, next) in zip(clauses, clauses.dropFirst()) where Fit.contains(blank, Self.marker) {
            if Fit.contains(
                next, #"^\s*(?:请|再|然后|并)?(?:在此处|在该栏|在空白处)?(?:填上|填入|写上|填写为|写成|填(?=待)|写(?=待))\s*\S"#)
            {
                return true
            }
        }
        guard fields.count <= 64, next.fields.count == fields.count else { return true }
        if (2...10).contains(fields.count) {
            let assignment =
                #"^\s*(?:请|再|然后|并)?(?:把|将|在|给)?(?:这|上述|以上)"# + Self.countedFields(fields.count)
                + #"\s*(?:均|都|分别)?(?:填|写|改成|改为|注明|标为|设为)\s*\S"#
            if clauses.contains(where: { Fit.contains($0, assignment) }) { return true }
        }
        for field in fields {
            guard next.fields.contains(field) else { return true }
            for part in clauses where part.contains(field) {
                let positive = RequestText.split(part).0
                if Fit.contains(positive, #"向用户确认|先问用户|请先询问|请先确认|请提供|请补充|追问|待定|待填|待确认|待补充"#) {
                    return true
                }
                let literal = NSRegularExpression.escapedPattern(for: field)
                if Fit.contains(
                    positive,
                    literal + #"(?:一栏|栏位|字段)?\s*(?:另行通知|另行告知|稍后通知|以通知为准|暂缺|待通知)"#)
                {
                    return true
                }
                if Fit.contains(
                    positive, literal + #"(?:\s*[:：]|定为|改为|填写|填入|写成|设为|为|是|写|填)\s*(?!留空|空着|保持空白)[^\s]"#)
                {
                    return true
                }
            }
        }
        return fields.isEmpty && Fit.contains(output, "向用户确认|请先询问|请先确认|请提供")
    }
}

// Compare explicit relations in editable instructions only. These fixed labels
// may be used by the reviewer. Never include draft snippets in them.
enum RequestChecks {
    // An instruction to give a verification method for each item has a different
    // scope from a single check for the whole list. Match within one clause.
    private static let verification = #"(?:验证(?!码)|验收|复测|检验效果|验法|(?:怎么|如何|怎样)验(?!算|证码))"#
    static func perItemVerification(_ s: String) -> Bool {
        guard s.contains("每") || s.contains("逐"), Fit.contains(s, verification) else { return false }
        let pattern = #"(?:^|[，,。；;！!：:\n])\h*(?:请|并|再)?(?:对|为)?(?:每(?:一)?(?:项|条|个(?:建议|问题|改动|修改点))|逐(?:项|条|一))"#
            + #"(?:(?!统一|整体|集中|只需|仅需|酌情|尽量|最好|无需|不必|不要求|不写|不说明|省略|是否|能否)[^。！？，,；;!?\n]){0,32}"#
        return Fit.contains(RequestText.split(s).0, pattern + verification + #"(?![^，,。；;\n]{0,16}[吗么？?])"#)
    }
    private static let product = try! NSRegularExpression(
        pattern:
            #"(?:针对|关于|审阅|评估|优化|检查|整理|为|请对)\s*(?:现有的?|当前的?)?([\p{Han}]{2,8}?)(?=的(?:下一轮|下一版|迭代|版本|升级|改进|功能|更新))"#
    )
    private static let named = try! NSRegularExpression(
        pattern: #"(?:项目|产品|品牌|团队|方案|系统)(?:代号|名称|名为)(?:是|为|[：:])?\s*([\p{Han}]{2,12}?)(?=[\s，。；、,;]|$)"#)
    private static let subject = try! NSRegularExpression(
        pattern:
            #"(?:审阅|评审|审查|评估|检查|核查)(?:一下)?(?:我(?:们)?的)?(?:现有的|当前的|目前的)?\s*(?!并|后|再|然后|并且)([\p{Han}]{2,8}?)(?=[，,。；;\s]|并(?:给出|提出|说明)|$)"#
    )
    private static let reviewedContent = try! NSRegularExpression(
        pattern:
            #"(?:审阅|评审|审查|评估|检查|核查)(?:一下)?(?:我(?:们)?的?)?(?:现有|当前|目前)?的?\s*([\p{Han}]{2,8}?)(?:的)?(?:现有|当前|目前)?内容(?=[，,。；;\s]|并|$)"#
    )
    private static let pair = try! NSRegularExpression(
        pattern:
            #"(?:比较|对比)(?:一下)?\s*([\p{Han}]{2,10}?)\s*[和与跟及]\s*([\p{Han}]{2,10}?)(?=的|之间|各自|两(?:地|方|者|款|家|种|个)|优劣|差异|区别|[，。？！；\s]|$)"#
    )
    // Keep bounded multiword names intact. A shared suffix alone cannot identify the item.
    private static let assignment = try! NSRegularExpression(
        pattern:
            #"(方案[甲乙丙丁A-Za-z]|[甲乙丙丁戊己庚辛壬癸红黄蓝绿黑白紫橙灰A-Za-z](?:款|方|型|组|类|号|版|项|队|仓|厂|车|色|区)|(?<![A-Za-z])[A-Z][A-Za-z]{1,24}(?:\h+[A-Z][A-Za-z]{1,24}){0,3})\s*(?:单价|总计|报价|数量|金额|价格|成本|预算|重量为?|重|为|是|各|[：:=])?\s*("#
            + Audit.quantity + ")")
    // An unstated role cannot become a declaration of either membership or non-membership.
    // Only examine editable instructions. Do not infer roles from the source material or history.
    private static let openRole = try! NSRegularExpression(
        pattern:
            #"(?:不代表|不等于|不意味着|不能据此(?:判断|认定)|不要假定|不要假设)(我们|我|本人|用户|他|她|对方)(?:就|一定|必然)?(?:是|属于|担任)([\p{Han}]{2,8})(?=[，。；？！、,;!\s]|$)"#
    )
    static func changedRole(_ source: String, _ proposed: String) -> Bool {
        guard source != proposed else { return false }
        let labels = captures(openRole, source)
        guard !labels.isEmpty else { return false }
        // Keep the check bounded for repeated or very long input.
        let boundaries =
            #"(?:^|[，,。；;：:\n])\s*(?:注意|其中|同时|但|且|并且|并|也|再|还要|而|实际上|这里|本次|说明|需要说明|请注意|此外|声明|先声明|明确|请明确|请说明){0,3}"#
        for pair in labels.prefix(12) {
            let who = pair[0], role = pair[1]
            let stated = who + #"(?:也|就|并|绝|确实|实际)?(?:不?是|并非|非|(?:不)?属于|(?:不)?担任|作为|就是)"# + role
            let onBehalf = who + #"(?:也|并)?(?:不)?代表"# + role
            let speakingAs = "(?:" + who + ")?(?:也|并)?(?:不是|并非|不)?以" + role + "(?:的)?身份"
            let expression =
                boundaries + "(?:" + stated + "|" + onBehalf + "|" + speakingAs + ")"
                + #"(?=[，,。；;：:、\s]|$|提出|参与|来|进行|要求|检查|审阅|发言|处理|咨询|提交|发起)"#
            if Fit.contains(proposed, expression) && !Fit.contains(source, expression) { return true }
        }
        return false
    }
    // Standalone price terms state what the text says. Whether the supplier
    // calculated it correctly remains open. A question alone cannot preserve that statement.
    private static let statedTerm = try! NSRegularExpression(
        pattern:
            #"(?:^|[，,；;。！？、：:\n])\s*(?:已明确|已注明|注明|标明|标注|已知|确定)?(不含增值税|含增值税|不含税|未含税|含税|不包税|包税|不含运费|含运费|运费另计|运输另计|运输费另计|运输费用另计|安装费另计|包装费另计)(?=\s*(?:$|[，,；;。！、\n]))"#
    )
    static func statedTerms(_ original: String) -> Set<String> {
        guard original.contains("税") || original.contains("运费") || original.contains("另计") else { return [] }
        // A list under a question, hypothetical or comparison is not a statement of terms.
        // A question in a different sentence does not revoke an earlier explicit statement.
        var terms = Set<String>()
        for sentence in original.components(separatedBy: CharacterSet(charactersIn: "。；;！!\n")) {
            let end = sentence.lastIndex(where: { $0 == "?" || $0 == "？" })
            let statement = end.map { String(sentence[sentence.index(after: $0)...]) } ?? sentence
            guard !statement.isEmpty,
                !Fit.contains(
                    statement,
                    #"(?:是否|是不是|能否|请问|请确认)[^，,、]{0,16}[：:]|对吗|假设|假如|如果|若按|备选|选项|二选一|两种方案|分别按"#)
            else { continue }
            let values = Set(captures(statedTerm, statement).map { $0[0] })
            if !values.isDisjoint(with: ["含税", "包税", "含增值税"])
                && !values.isDisjoint(with: ["不含税", "未含税", "不包税", "不含增值税"]) { continue }
            terms.formUnion(values)
        }
        return terms
    }
    static func lostStatedTerm(_ original: String, _ rewritten: String) -> Bool {
        guard original != rewritten else { return false }
        let terms = statedTerms(original)
        guard !terms.isEmpty else { return false }
        let clauses = Fidelity.clauses(rewritten)
        for term in terms {
            let pattern: String
            switch term {
            case "运输另计", "运输费另计", "运输费用另计", "运费另计":
                pattern = #"(?:运输(?:费用?)?|运费)\s*(?:另计|另行计(?:算|费)|单独计(?:算|费)|另算)"#
            case "含税", "含增值税", "包税", "含运费":
                pattern = "(?<!不|未)" + term
            default: pattern = term
            }
            let stated = clauses.contains { part in
                guard (part.contains("税") || part.contains("运") || part.contains("另计")),
                    Fit.contains(part, pattern)
                else { return false }
                // Explicit attribution still counts even when the same clause asks about a consequence.
                if Fit.contains(part, "(?:已经?注明|明确写明|已标明|原文写明|标注为)\\s*" + pattern) { return true }
                return !Fit.contains(
                    part, "是否|是不是|有没有|能否|可否|待确认|尚未|未注明|不明确|未明确|不确定|假如|如果|假设|可能|请确认|请核实|吗$|么$")
            }
            if !stated { return true }
        }
        return false
    }
    private static let itemAmount = try! NSRegularExpression(
        pattern:
            #"(?:(?:请)?(?:核对|比较|整理|检查)|[、，。；,:：;\n]|^)\h{0,6}([\p{Han}]{2,8}?)(?:单价|报价|价格|数量|为|是)?\h{0,6}(\d+(?:\.\d+)?\h{0,4}(?:万元|美元|欧元|元|吨|公斤|箱|份|套|件|克|个))"#
    )
    private static let ordered = try! NSRegularExpression(
        pattern: #"(?:首先|先)(?!后)([^。；，,\n]{1,24})[，,；;\s]*(?:然后|再|其次|之后|最后|随后|接着)([^。；，,\n]{1,28})"#)
    private static let permission = try! NSRegularExpression(
        pattern:
            #"(?:能否|能不能|是否|可否|可不可以|要不要|有没有必要|该不该)[^。；，,！？?\n]{0,16}?(修改|改动|删除|清空|提交|发布|部署|发送|转发|付款|下单|执行|实施|修复|更新)"#
    )
    private static func exceedsPermission(_ source: String, _ result: String) -> Bool {
        let asked = Set(captures(permission, source).compactMap { $0.first })
        guard !asked.isEmpty else { return false }
        func instructed(_ text: String, _ action: String) -> Bool {
            let command =
                #"^(?:(?:请你?|帮我|替我|代我|并|再|然后|同时|接着|现在|直接|立即|马上|开始|动手)\s*){0,5}"#
                + action + #"(?!建议|方案|方法|步骤|前|后|的可行性)"#
            return Fidelity.clauses(RequestText.split(text).0).contains {
                Fit.contains($0, command)
                    && !Fit.contains($0, #"能否|是否|可否|可行吗|可以吗|行不行|吗$|好不好|有必要|是否可行"#)
            }
        }
        return asked.contains { instructed(result, $0) && !instructed(source, $0) }
    }
    private static func lostPreservation(_ source: String, _ result: String) -> Bool {
        guard Fit.contains(source, "保留|保持|沿用|维持|不变"),
            Fit.contains(result, "不|无需|禁止|勿|别|删|移除|去掉|略去|舍弃|忽略")
        else { return false }
        let keep = "(?:保留|保持|沿用|维持)"
        let deletion = "(?:删除|删去|删掉|移除|去掉|略去|舍弃|忽略)"
        let negation = "(?:不必|不需要|不再|不用|无需|不要|不能|不得|禁止|不许|勿|别|不可|不|可以不)"
        let drop = "(?:" + negation + keep + "|" + deletion + ")"
        let gap = #"[^，,。；;！\n]{0,18}"#
        let after = #"(?:都|均|也)?(?:要|需|须|应|请|可以)?(?:原样)?"#
        let original = RequestText.split(source).0
        // "不要删除" and "无需删除" are not requests to remove anything.
        let candidate = result.replacingOccurrences(
            of: negation + "(?:随意|擅自|自行)?" + deletion, with: "。", options: .regularExpression)
        for group in ["数字|数值|数据", "专名|专有名词|专有名称", "口径", "范围|边界", "原文", "措辞"] {
            let field = "(?:" + group + ")"
            guard Fit.contains(original, field), Fit.contains(candidate, field) else { continue }
            let retain = keep + gap + field + "|" + field + after + "(?:" + keep + "|不变)"
            let remove = drop + gap + field + "|" + field + after + drop
            if Fit.contains(original, retain), Fit.contains(candidate, remove), !Fit.contains(source, remove)
            {
                return true
            }
        }
        return false
    }
    private static let obligations = [
        (#"优先级|优先顺序|轻重缓急|按(?:重要|紧急)程度"#, "优先顺序"),
        (#"(?:说明|列出|指出|解释|写明|给出|提供|标明|附上|附|阐明|交代).{0,10}(?:依据|理由|证据)|判断依据|分析依据"#, "判断依据"),
        (#"(?:达到|满足|达成|符合|实现).{0,5}(?:预期|目标)|是否达标|能否达标"#, "目标达成情况"),
        (
            #"(?:不足|不够|欠缺|不全|缺失|缺口|未提供|未确认|不完整).{0,10}(?:标出|标明|注明|指出|列出|列明|标注|说明)|(?:标出|标明|注明|指出|列出|列明|标注|说明).{0,10}(?:不足|不够|欠缺|不全|缺失|缺口|未提供|未确认|不完整)"#,
            "标明缺口"
        ),
        (#"验证|验收|检验效果|检查效果|评估效果|确认效果|复测"#, "验证方式"),
        (#"改哪里|改在哪|哪里改|何处改|哪些位置|修改位置|修改部位|修改点|改动位置|改动处|修改范围|改动范围"#, "修改位置"),
        (#"怎么改|如何改|怎样改|改法|修改方法|具体做法|修改步骤|改动方式"#, "修改方法"),
        (#"专名|专有名(?:称|词)|专用名词|原有名称"#, "专名"),
        (#"范围|边界"#, "范围"),
        (
            #"(?:每(?:一)?(?:项|条|个建议)|逐(?:项|条|一)|一一)(?:建议|修改|都|要|需|请|分别|清楚|明确|具体|的|应|须|附|\s){0,6}(?:说明|写明|注明|标明|列出|指出|列明|给出|解释|交代|标出|包含|提供)"#,
            "逐项说明"
        ),
        (#"(?:保留|保持|维持|沿用|遵守)[^。；，,\n]{0,16}(?:范围|边界)|(?:范围|边界)[^。；，,\n]{0,16}(?:不变|原样|照旧|不动|保留)"#, "保留原范围"),
        (#"保留.{0,16}(?:数字|数值|数据)|(?:数字|数值|数据)(?:.{0,6}(?:不变|原样)|(?:都|均|也)?(?:要|需|须|应)?(?:原样)?保留)"#, "原有数字"),
        (#"表达口径|表述口径|措辞口径|原(?:有|来)口径|用语口径"#, "表达口径"),
        (#"(?:信息|资料|数据|依据|证据).{0,5}(?:不足|不够|不全|缺失|欠缺|缺口|不完整)|缺少.{0,4}(?:信息|资料|数据)|未提供的信息"#, "信息缺口"),
        (#"(?:别|勿|禁止|不(?:能|要|许|得|可)?|避免|杜绝).{0,5}(?:猜测|推测|猜想|臆测|臆断|瞎猜|编造|猜|假设)"#, "禁止猜测"),
    ]
    private static func captures(_ rx: NSRegularExpression, _ s: String) -> [[String]] {
        let text = s as NSString
        return rx.matches(in: s, range: NSRange(location: 0, length: text.length)).prefix(128).map { match in
            (1..<match.numberOfRanges).map { text.substring(with: match.range(at: $0)) }
        }
    }
    private static func names(_ s: String) -> Set<String> {
        var tokens = Set([product, named, pair].flatMap { captures($0, s).flatMap { $0 } })
        if s.unicodeScalars.contains(where: { (65...90).contains($0.value) }) {
            let latin = TextPolicy.matches(
                s, #"(?<![A-Za-z0-9])(?:[a-z]+[A-Z][A-Za-z]+|[A-Z][a-zA-Z]{1,32})(?![a-zA-Z0-9])"#)
            let chinese = Fit.contains(s, #"\p{Han}"#)
            for word in latin where chinese || word.dropFirst().contains(where: \.isUppercase) {
                tokens.insert(word)
            }
        }
        return tokens
    }
    private static func associations(_ s: String) -> [String: Set<String>] {
        var grouped = [String: Set<String>]()
        for parts in captures(assignment, s) + captures(itemAmount, s) {
            grouped[parts[0], default: []].insert(parts[1].filter { !$0.isWhitespace && $0 != "," })
        }
        return grouped
    }
    // Match a specific object on both sides. Never infer a reversal from the
    // sole presence of a verb, an unconfirmed field or a second unrelated clause.
    private static let opposites: [(NSRegularExpression, NSRegularExpression)] = [
        (#"^(?:请你?)?保留([\p{Han}A-Za-z0-9]{2,18})[。！!]*$"#,
         #"^(?:请你?)?(?:删除|去掉|移除)([\p{Han}A-Za-z0-9]{2,18})[。！!]*$"#),
        (#"(?i)^(?:please )?(?:do not|don't|never) ((?:send|publish|delete|submit|upload|share)(?: [\w-]+){0,8})[.!]*$"#,
         #"(?i)^(?:please )?((?:send|publish|delete|submit|upload|share)(?: [\w-]+){0,8})[.!]*$"#),
        (#"(?:^|[，。；])未经(批准|许可|同意|确认|授权)(?:不得|不能|禁止)([\p{Han}]{2,12})(?=[，。；]|$)"#,
         #"(?:^|[，。；])未经(批准|许可|同意|确认|授权)(?:也|仍)?(?:可(?:以)?|允许)([\p{Han}]{2,12})(?=[，。；]|$)"#),
        (#"(?:按|采用|使用)(?:未税|不含税)(价|金额|单价|总价)"#, #"(?:按|采用|使用)含税(价|金额|单价|总价)"#),
    ].map { (try! NSRegularExpression(pattern: $0.0), try! NSRegularExpression(pattern: $0.1)) }
    private static let directions = [
        #"(?:把|将)([\p{Han}]{2,4})的(?:意见|资料|消息|信息|反馈|建议)(?:转给|转交给|发给)([\p{Han}]{2,4})(?=[，。；]|$)"#,
        #"(?:请)?(?:安排|让|请)([\p{Han}]{2,4})(?:把|将)[^，。；\n]{1,18}(?:转给|转交给|交给|发给)([\p{Han}]{2,4})(?=[，。；]|$)"#,
        #"(?:从|由)\h*(\d+(?:\.\d+)?[%％])\h*(?:降到|增至|升到|降至|调整到|调整为)\h*(\d+(?:\.\d+)?[%％])"#,
        #"(中文|英文|日文|法文|德文|韩文)(?:说明|原文|内容|材料|文本)?(?:翻译成|译为|翻译为|译成)(中文|英文|日文|法文|德文|韩文)"#,
    ].map { try! NSRegularExpression(pattern: $0) }
    private static let statusSubject =
        #"的?((?:交货|交付|付款|活动|入场|完成|出发)?(?:时间|日期|地点|价格|费用|金额|预算|交期))"#
    private static let statusFlip = try! NSRegularExpression(
        pattern: #"(?:尚?未确认|尚?未确定|预估|预计|待确认|待定)"# + statusSubject)
    private static let statusFirm = try! NSRegularExpression(
        pattern: #"已经?(?:确认|确定|敲定)"# + statusSubject)
    static func directReversal(_ a: String, _ b: String) -> Bool {
        guard a.utf16.count <= 512 && b.utf16.count <= 768 else { return false }
        if Fit.contains(a, "未经|保留|税|(?i:do not|never|don't)") {
            for (left, right) in opposites {
                let original = captures(left, a)
                if original.count == 1 && captures(right, b) == original && captures(right, a).isEmpty { return true }
            }
        }
        for pattern in directions {
            let original = captures(pattern, a)
            if original.count == 1, original[0][0] != original[0][1],
                captures(pattern, b) == [Array(original[0].reversed())] { return true }
        }
        let pending = captures(statusFlip, a)
        if pending.count == 1 && captures(statusFirm, b) == pending && captures(statusFirm, a).isEmpty
            && !Fit.contains(a + b, "是否|能否|如果|可能|假设|若|只列|仅列|更正|改为|改成|不要|不写|未必")
            && captures(statusFlip, b).isEmpty { return true }
        return false
    }
    private static let quotedName = try! NSRegularExpression(
        pattern: #"(?:审阅|评审|检查|项目代号|产品名称|项目名称|把|将)(?:为|是|[：:])?\h*[“「『"]([\p{Han}a-zA-Z0-9 _.-]{2,24})[”」』"](?=的(?:说明|内容|版本|介绍|简介|功能)|[，。；;,\s]|$)"#)
    private static let latinName = try! NSRegularExpression(
        pattern: #"(?<![A-Za-z0-9_])([A-Za-z][A-Za-z0-9_-]{1,31})\h*(?:这[个一]|的)?(?:专名|名称|商标|项目名|产品名|品牌名)"#)
    private static let comparedNames = try! NSRegularExpression(
        pattern: #"(?:比较|对比)(?:一下)?\h*([A-Z][A-Za-z0-9_-]{1,31})\h*[和与跟及、]\h*([A-Z][A-Za-z0-9_-]{1,31})(?![A-Za-z0-9_-])"#)
    // Require the same syntactic slot on both sides. A plan or framework mentioned
    // somewhere in a sentence is not sufficient evidence of a product name.
    private static let entity = try! NSRegularExpression(
        pattern: #"(?m)(?:^|[，,。；;])\h*(?:请你?|帮我)?(?:针对|关于|排查|检查|分析|审阅|整理|梳理|汇总|为|给|把|将|对)\h*"#
            + #"([\p{Han}]{2,5}?)(引擎|计划|项目|协议|框架|节点|插件|组件|模块|平台|系统|仓库|模型)"#)
    private static func changedEntity(_ a: String, _ b: String) -> Bool {
        let left = captures(entity, a)
        guard left.count == 1 else { return false }
        let right = captures(entity, b)
        guard right.count == 1, left != right else { return false }
        let first = left[0], second = right[0]
        guard !b.contains(first.joined()), !a.contains(second.joined()),
            !Fit.contains(first[0] + second[0], "当前|现有|这个|相关|项目|文档|开发|进度|进展|学习|复习|工作|生产|升级|迭代|更新|训练|出行|旅行|测试|实施|通用|交付|交货|发货|报告|文稿")
        else { return false }
        if first[1] == second[1] {
            return first[0].count == second[0].count
                && zip(first[0], second[0]).filter { $0 != $1 }.count == 1
        }
        let technical = ["引擎", "协议", "框架", "节点", "插件", "仓库", "模型"]
        return first[0] == second[0] && technical.contains(first[1]) && technical.contains(second[1])
    }
    private static func replaced(_ pattern: NSRegularExpression, _ a: String, _ b: String) -> Bool {
        let old = captures(pattern, a)
        guard old.count == 1 else { return false }
        let new = captures(pattern, b)
        guard new.count == 1 else { return false }
        let before = Set(old[0].map { $0.lowercased() }), after = Set(new[0].map { $0.lowercased() })
        return before.subtracting(after).count == 1 && after.subtracting(before).count == 1
    }
    static func quotedNameChanged(_ a: String, _ b: String) -> Bool { replaced(quotedName, a, b) }
    static func nameConflict(_ a: String, _ b: String) -> Bool {
        guard !Fit.contains(a, "更名|改名|更正为|改称|改为|改成|换成|改叫|重新命名") else { return false }
        if replaced(named, a, b) || replaced(latinName, a, b) || replaced(comparedNames, a, b)
            || changedEntity(a, b) { return true }
        guard replaced(product, a, b), let old = captures(product, a).first?.first,
            let new = captures(product, b).first?.first else { return false }
        return !b.contains(old) && !a.contains(new)
            && !Fit.contains(old + new, "现有|当前|这个|相关|项目|文件|文档|功能|内容|方案|产品|系统|软件|程序|应用|报告|文稿|稿件|文章")
    }

    // Use the audit's unit vocabulary, but compare only explicit, bounded quantities.
    // A changed value AND a changed unit may be a valid conversion. A changed value
    // with the same unit, or a changed measured unit at the same value, is stronger evidence.
    private static let measured = try! NSRegularExpression(
        pattern: #"(?<![a-zA-Z0-9_.])((?:(?<![%％‰℃元日月年天时周秒])[−+-])?\d{1,16}(?:,\d{3}){0,4}(?:\.\d{1,10})?)\h{0,8}((?i:"# + Audit.units
            + #")|份|句|行|段|箱|袋|包)(?![a-zA-Z])"#)
    private static let clockHour = try! NSRegularExpression(
        pattern: #"(?:下午|晚上)\h*([1-9]|1[01])\h*(?:点|时)(?!间)"#)
    private static func wallClock(_ text: String) -> String {
        guard text.contains("下午") || text.contains("晚上") else { return text }
        let ns = text as NSString, value = NSMutableString(string: text)
        for match in clockHour.matches(in: text, range: NSRange(location: 0, length: ns.length)).reversed() {
            guard let h = Int(ns.substring(with: match.range(at: 1))) else { continue }
            value.replaceCharacters(in: match.range, with: "\(h + 12)点")
        }
        return value as String
    }
    private static let labelled = try! NSRegularExpression(
        pattern: #"(?i)(?<![a-zA-Z])(build|数量|预算|金额|价格|总计|单价|版本号?|编号)(?:为|是|[：:=])?\h{0,8}(\d{1,12}(?:,\d{3}){0,4}(?:\.\d{1,8}){0,3})(?=$|[，。；;！!？?\s]|,(?!\d))"#)
    private static let version = try! NSRegularExpression(
        pattern: #"(?i)(?<![a-z0-9_.])([vp]|[a-z]{1,8}-)(\d{1,6}(?:\.\d{1,4}){0,3})(?![a-z0-9_]|\.\d)"#)
    private static let threshold = try! NSRegularExpression(
        pattern: #"(?i)(?<![不非])(上限|下限|至少|至多|最多|不超过|不少于|最迟|最早|上午|下午|提前|延后|总价|单价|at most|at least)(?:是|为|给出?|提供|列出|[：:])?\h*(\d+(?:\.\d+)?)"#)
    private static let bound = try! NSRegularExpression(
        pattern: #"(?<![0-9.])(\d{1,16}(?:\.\d{1,10})?\h{0,8}(?:"# + Audit.units + #"|份|句|行|段|箱))\h*(以上|以下|以内|之前|之后)"#)
    private static func oppositeLimits(_ a: String, _ b: String) -> Bool {
        // Compare only a single explicit limit with the same value. A range or
        // a request to change the limit is not an assertion that one side won.
        let upper: Set<String> = ["上限", "至多", "最多", "不超过", "最迟", "at most", "以内", "以下", "之前"]
        let lower: Set<String> = ["下限", "至少", "不少于", "最早", "at least", "以上", "之后"]
        for (rule, index) in [(threshold, 0), (bound, 1)] {
            let original = captures(rule, a)
            guard original.count == 1 else { continue }
            let candidate = captures(rule, b)
            guard candidate.count == 1,
                original[0][1 - index].filter({ !$0.isWhitespace }) == candidate[0][1 - index].filter({ !$0.isWhitespace })
            else { continue }
            let old = original[0][index].lowercased(), new = candidate[0][index].lowercased()
            let pair = Set([old, new])
            if (upper.contains(old) && lower.contains(new)) || (upper.contains(new) && lower.contains(old))
                || pair == ["上午", "下午"] || pair == ["提前", "延后"] || pair == ["总价", "单价"] { return true }
        }
        return false
    }
    private struct Amount: Hashable {
        let value: String, unit: String
        init(_ fields: [String]) {
            let raw = fields[0].replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "−", with: "-")
            value = Decimal(string: raw, locale: Locale(identifier: "en_US_POSIX")).map { "\($0)" } ?? raw
            unit = Self.aliases[fields[1]] ?? fields[1]
        }
        private static let aliases = [
            "％": "%", "元": "CNY", "人民币": "CNY", "RMB": "CNY", "美元": "USD", "美金": "USD",
            "欧元": "EUR", "米": "m", "毫米": "mm", "厘米": "cm", "微米": "μm", "µm": "μm",
            "克": "g", "公斤": "kg", "℃": "°C", "个工作日": "工作日", "个自然日": "自然日",
            "天": "自然日", "日历天": "自然日", "KWh": "kWh", "时": "点",
        ]
        func conflicts(with other: Self) -> Bool {
            if unit == other.unit { return value != other.value }
            guard value == other.value, value != "0" else { return false }
            // Classifiers such as 条 and 个 can be interchangeable in prose.
            let technical = #"^[A-Za-zµμΩ°%‰]|^(?:万元|亿元|英镑|日元|港币|秒|分钟|小时|天|工作日|自然日|周|个月|年)$"#
            return Fit.contains(unit, technical) && Fit.contains(other.unit, technical)
        }
    }
    static func numberConflict(_ a: String, _ b: String, history: History) -> Bool {
        guard b.contains(where: \.isNumber) else { return false }
        func amounts(_ s: String) -> Set<Amount> { Set(captures(measured, s).map(Amount.init)) }
        let original = captures(measured, wallClock(a))
        let old = Set(original.map(Amount.init)), new = amounts(wallClock(b))
        // Never manufacture a constraint from assistant text or an arbitrary older turn.
        // Defer to an unambiguous user correction only when the draft requests it.
        if new.count == 1, let candidate = new.first, let last = history.turns.last?.user,
            Fit.contains(a, #"按(?:照)?(?:刚才|上文|最新)的?(?:更正|修正)"#),
            !Fit.contains(a, "更正为|改为|改成|修正为|新话题|独立问题|忽略上文|不参考上文|不要按")
        {
            let user = RequestText.visible(Material(last).masked)
            let latest = amounts(user)
            if Fit.contains(user, "更正为|改为|改成|修正为"), !Fit.contains(user, Fidelity.undecided + "|是否|[？?]"),
                latest.count == 1, let value = latest.first, value.unit == candidate.unit,
                value == candidate || old.contains(candidate)
            { return value != candidate }
        }
        guard a.contains(where: \.isNumber) else { return false }
        if original.count == 2, new.count == 1, let selected = new.first,
            old.count == 2, old.contains(selected), Amount(original[0]).unit == Amount(original[1]).unit,
            Fit.contains(a, #"(?:从|由|原为|原来是)\h*\d[^，。；;？?\n]{0,10}(?:更正为|改为|改成|修正为|调整为)\h*\d"#),
            !Fit.contains(a, Fidelity.undecided + "|是否|[？?]")
        { return selected == Amount(original[0]) }
        let missing = old.subtracting(new), added = new.subtracting(old)
        if missing.count == 1, added.count == 1, let before = missing.first, let after = added.first,
            before.conflicts(with: after) { return true }
        if missing.count == 2, added.count == 2, old.count == 2, new.count == 2 {
            let oldUnits = Set(old.map(\.unit))
            if oldUnits.count == 1 && oldUnits == Set(new.map(\.unit)) { return true }
            // An exact permutation of values among the same distinct units is
            // an assignment change, e.g. items per box versus number of boxes.
            if oldUnits == Set(new.map(\.unit)) && Set(old.map(\.value)) == Set(new.map(\.value)) { return true }
        }
        if oppositeLimits(a, b) { return true }
        let labels = captures(labelled, a)
        if labels.count == 1 {
            let next = captures(labelled, b)
            let field = labels[0][0].lowercased()
            if next.count == 1 && field == next[0][0].lowercased() {
                if ["build", "版本", "版本号", "编号"].contains(field) { return labels[0][1] != next[0][1] }
                if old.isEmpty && new.isEmpty {
                    return Amount([labels[0][1], field]) != Amount([next[0][1], field])
                }
            }
        }
        if a.contains(where: { "PpVv-".contains($0) }) {
            let before = Set(captures(version, a).map { $0.map { $0.lowercased() } })
            if !before.isEmpty {
                let after = Set(captures(version, b).map { $0.map { $0.lowercased() } })
                let absent = before.subtracting(after), introduced = after.subtracting(before)
                if absent.count == 1 && introduced.count == 1 && absent.first?.first == introduced.first?.first {
                    return true
                }
            }
        }
        guard old.count >= 2 && old == new else { return false }
        let first = associations(a), second = associations(b)
        var moved = 0
        for (name, values) in first where values.count == 1 {
            guard let next = second[name], next.count == 1, let lhs = values.first, let rhs = next.first,
                let from = amounts(lhs).first, let to = amounts(rhs).first,
                from.unit == to.unit && from != to else { continue }
            moved += 1
            if moved >= 2 { return true }
        }
        return false
    }
    private static func orderedTopics(_ s: String) -> [Set<Int>] {
        guard let parts = captures(ordered, s).first else { return [] }
        let topics = ["结论|结语|结论性判断", "问题|缺陷|不足", "建议|措施|对策", "依据|证据|原因|理由", "验证|验收", "摘要|概述", "细节|详情|明细"]
        return parts.map { part in Set(topics.indices.filter { Fit.contains(part, topics[$0]) }) }
    }
    static func notes(_ source: String, _ result: String) -> [String] {
        guard source != result else { return [] }
        var notes = [String]()
        let old = names(source), new = names(result)
        // "NovaPro" alone cannot preserve both Nova and NovaPro. Match the
        // extracted names first, then permit a different sentence structure.
        func missing(_ tokens: Set<String>, from found: Set<String>, in text: String) -> Bool {
            let absent = tokens.subtracting(found)
            guard !absent.isEmpty else { return false }
            return absent.contains { token in
                if !text.contains(token) { return true }
                if token.utf8.allSatisfy({ $0 < 128 }) {
                    let word = NSRegularExpression.escapedPattern(for: token)
                    // A unit can immediately follow a digit. Audit.facts checks the value and unit together.
                    return text.range(
                        of: "(?<![a-zA-Z])" + word + "(?![a-zA-Z0-9])", options: .regularExpression) == nil
                }
                let longer = found.filter { $0.count > token.count && $0.contains(token) }
                return !longer.isEmpty
                    && longer.reduce(text) { $0.replacingOccurrences(of: $1, with: " ") }.contains(token)
                        == false
            }
        }
        if missing(old, from: new, in: result)
            || (!old.isEmpty && missing(new, from: old, in: source))
        {
            notes.append("专名或比较对象可能改变，请对照原稿")
        }
        if let name = captures(reviewedContent, source).first?.first,
            !Fit.contains(name, "现有|当前|目前|这个|这些|这份|全部|相关|所选|文档|原稿|项目|文件|一下"),
            !result.contains(name)
        {
            notes.append("请核对审阅内容的名称")
        }
        if let a = captures(subject, source).first?.first, let b = captures(subject, result).first?.first,
            a != b, !source.contains(b), !result.contains(a),
            !Fit.contains(a + b, "这个|这份|这些|当前|现有|上述|内容|方案|问题|报价|文档|原稿")
        {
            notes.append("请核对审阅对象是否仍与原稿一致")
        }
        if source.contains(where: \.isNumber) {
            let values = associations(source), proposed = associations(result)
            let changedLabel =
                !values.isEmpty && !proposed.isEmpty
                && values.keys.contains { !result.contains($0) }
                && proposed.keys.contains { !source.contains($0) }
            if changedLabel
                || values.contains(where: { label, items in proposed[label].map { $0 != items } ?? false })
            {
                notes.append("对象与数值的对应关系可能改变")
            }
        }
        let intent = #"审阅|评审|审查|检查|点评|评估|可行性|分析|建议|意见|是否|能否|如何|怎么"#
        let action =
            #"(?:直接|立即|马上|动手|开始|负责|代我|帮我|请你|并)(?:实施|修改|改动|执行|改写|应用|修复|落实|提交|发布|部署)|(?:修改|改动|重写|更新|删除|修复|编辑)(?:现有|原有|项目|源)?(?:源码|代码|文件|配置|仓库|项目|文档|数据库)(?!的?(?:建议|方法|方案|步骤))"#
        if exceedsPermission(source, result)
            || (Fit.contains(source, intent) && !Fit.contains(RequestText.split(source).0, action)
                && Fit.contains(RequestText.split(result).0, action))
        {
            notes.append("询问、审阅或建议可能变成了直接实施")
        }
        let implement =
            #"(?:^|[。；，,;！\n]|请|并|然后|再|接着|直接|立即|实际|动手|帮我|开始|继续)\s*(?:直接|实际|动手|着手|按建议)?(?:修改|改动|重写|更新|修复|编辑)(?:现有|原有|相关|指定|项目|源)?(?:源码|代码|文件|配置|仓库|项目|文档|数据库)(?!的?(?:建议|方法|方案|步骤|可行性))"#
        if Fit.contains(source, implement) && !Fit.contains(source, "是否|能否|可否|能不能|可以.{0,16}吗|如何|怎么"),
            Fit.contains(RequestText.split(source).0, implement),
            !Fit.contains(RequestText.split(result).0, implement),
            Fit.contains(result, "建议|意见|方法|方案|思路|步骤|如何|怎么")
        {
            notes.append("原稿要求实际修改，请核对是否只剩建议")
        }
        let mandatory = #"必须|务必|强制|一定要|硬性要求|不得不|\bmust\b"#
        let limited = #"(?:不(?:允许|得|许|能|可|要)?|禁止|勿|别)(?:擅自|自行|随意|任意|私自)?(?:扩大|扩展|增加|超出|放宽|变更|更改)"#
        let softer = #"尽量|最好|争取|优先考虑|尽可能|酌情|可以考虑|建议在"#
        if (Fit.contains(source, mandatory) && !Fit.contains(result, mandatory))
            || (Fit.contains(source, limited)
                && (!Fit.contains(result, limited)
                    || Fit.contains(result, "(?:" + softer + ").{0,3}" + limited)))
        {
            notes.append("硬性条件或改动范围可能被放宽")
        }
        let uncertainRole =
            #"(?:不代表|不等于|不意味着|不能据此(?:认定|判断)|不(?:要|应|能)假(?:定|设)|并非说明).{0,5}(?:我|我们|本人|用户|对方|他|她).{0,3}(?:是|为|属于|担任)"#
        if Fit.contains(source, uncertainRole) {
            let roles = captures(openRole, source).map { $0[1] }
            if !Fit.contains(result, uncertainRole) || roles.contains(where: { !result.contains($0) }) {
                notes.append("请核对尚未确认的身份及对应角色")
            }
        }
        // Check each object separately. A positive instruction about another field
        // must not conceal "数字不用保留" or "删除专名，其他要求不变".
        if lostPreservation(source, result) {
            notes.append("保留要求可能被改成了否定")
        }
        if perItemVerification(source), !perItemVerification(result),
            Fit.contains(result, #"(?:统一|整体|集中|仅对第一|只对第一|不必逐项|无需逐项)[^，,。；;\n]{0,8}"# + verification)
        {
            notes.append("各项对应的验证要求可能被合并或缩减")
        }
        if source.contains("先") {
            let order = orderedTopics(source)
            if order.count == 2 && !order[0].isEmpty && !order[1].isEmpty && order[0] != order[1] {
                let proposed = orderedTopics(result)
                if proposed.count != order.count || !zip(order, proposed).allSatisfy({ $0.isSubset(of: $1) })
                {
                    notes.append("请核对输出项目和先后顺序")
                }
            }
        }
        if source.contains("信息") || source.contains("资料") {
            // Apply only to an explicit general instruction. A later example is harmless
            // when the rewrite also retains the general instruction at the same strength.
            let start = #"(?:^|[，,。！？!?；;：:\n])\h*(?:若|如果|如|如有|当|凡是|任何|所有)?"#
            let gap = #"(?:信息|资料)(?:不足|不全|缺失|不够|欠缺|不完整)"#
            let mark = #"(?:标出|标明|指出|注明|标注|说明|列出)"#
            let within = #"[^，,。！？!?；;\n]{0,10}"#
            let hedge = #"(?:尽量|尽可能|最好|酌情|可以不|不必|不需(?:要)?|无需|不用|不要|禁止)"#
            let general = start + gap + "(?!" + within + hedge + ")" + within + mark
            if Fit.contains(source, general) && !Fit.contains(result, general) {
                let subject = #"(?:目标|依据|来源|数字|证据|金额|价格|时间|日期|地点|人员|报价|地址|交期)"#
                let limited = start + subject + "(?:(?:和|或|及|、)" + subject + "){0,3}的?" + gap
                let only = start + "(?:仅|只)(?:需|须|用)?"
                if Fit.contains(result, limited + within + mark)
                    || Fit.contains(result, only + "(?:" + within + gap + within + mark + "|" + mark + within + gap + ")")
                {
                    notes.append("请核对标明信息缺口的范围是否缩小")
                } else if Fit.contains(result, gap + within + hedge + within + mark) {
                    notes.append("标明信息缺口的要求可能被减弱或取消")
                }
            }
        }
        let missing = obligations.compactMap { pattern, label in
            Fit.contains(source, pattern) && !Fit.contains(result, pattern) ? label : nil
        }
        if !missing.isEmpty { notes.append("请核对是否遗漏" + missing.joined(separator: "、")) }
        return notes
    }
}
