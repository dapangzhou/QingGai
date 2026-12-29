import Foundation

enum Audit {
    static let idPattern =
        #"(?i)(?<![a-z0-9])(?=[a-z0-9._/+~-]*[0-9])(?=[a-z0-9._/+~-]*[a-z])[a-z0-9]+(?:[._/+~-][a-z0-9]+)*(?![a-z0-9])"#
    static let quantity =
        #"(?i)(?:USD|CNY|RMB|EUR|JPY|HKD|美元|人民币|欧元|日元|[¥￥$€])?\h*[±+−-]?\h*\d+(?:,\d{3})*(?:[.]\d+)?(?:[-/:]\d+){0,2}\h*(?:个工作日|工作日|自然日|日历天|个自然日|万美[金元]|万元|万块|万套|万件|万次|亿元|美元|人民币|欧元|英镑|日元|港币|美金|平方毫米|毫米|厘米|微米|小时|分钟|公斤|个月|mm²|mm³|mm|cm|km|μm|µm|kg|mpa|gpa|bar|°c|usd|rmb|cny|eur|pcs|hrc|[%％‰℃°元万亿年天日周月时点秒吨克米套件个张台模次页岁倍支块套穴腔只人字条]|[mg])?"#
    static let path =
        #"(?:https?://|~/|/(?:Users|tmp|opt|Volumes|Applications|var|Library)/|[A-Za-z]:\\)[^\s，。！？；、）)】”]+|[A-Za-z0-9_./-]+\.(?i:swift|stp|step|dwg|dxf|sldprt|prt|pdf|xlsx?|docx?|pptx?|py|md|txt|json)\b"#
    static let conditions =
        #"不含税|未含税|未税|税前|不包税|不含增值税|含增值税|含税|包税|税后|不含运费|含运费|不含安装|含安装|不包邮|包邮|不低于|不超过|不得超过|低于|高于|至少|至多|不少于|不高于|小于|大于|以内|以上|以下|之前|之后|以前|以后|不得|禁止|不允许|严禁|不可以|(?<!要)不要|(?<!能)不能|无需|不需要|不包括|不考虑|不接受|不采用|不使用|不更改|不修改|不改变|不做|不发|不可|不含|不计|仅限|[≤≥<>≠]|(?:周|星期|礼拜)[一二三四五六日天]|今天|明天|后天|本周|下周|月底|(?i:rev[. -]?[a-z]\b|[a-z]版|版本[ ]?[a-z])"#
    static func facts(_ s: String) -> [String] {
        let body = s.replacingOccurrences(
            of: #"(?m)^\h{0,8}\d{1,2}[.)、]\h+"#, with: "", options: .regularExpression)
        let bounds = TextPolicy.matches(
            body,
            #"(?:(?:周|星期)[一二三四五六日天]|\d+[日号点时]|明天|后天|今晚)(?:之)?[前后]|[一二两三四五六七八九十百千万]{1,6}(?:封|次|位|个|条|行|段|页|句|字|天|周|个月|年|小时|分钟|分钟内|元|万元)"#
        )
        let data =
            bounds + TextPolicy.matches(body, quantity) + TextPolicy.matches(body, idPattern)
            + TextPolicy.matches(body, path) + TextPolicy.matches(body, conditions)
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
        let old = facts(normalizedBan(input)), new = facts(normalizedBan(result))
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
        notes += Meaning.notes(input, result, history: history)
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
    mutating func trim(_ now: Date = Date()) { items.removeAll { now.timeIntervalSince($0.at) >= 600 } }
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
            #"先别|暂不|不许|别|勿|不想|不必|不含|不[要可准能用]|禁止|未决定|不愿|不做|不改|不买|不变|不作|没有|\b(no|not|never|without|avoid|don['’]t|mustn['’]t)\b"#,
            "有否定或暂缓要求可能丢失"
        ),
        (
            #"仅|只[能要需限给改看用保写列说输谈做读翻对]|其[他余]不变|原样|逐字|严格|除.+以外|\b(only|exactly|unchanged|verbatim|except)\b"#,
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
        for (pattern, reason) in checks where has(a, pattern) && !has(b, pattern) { n.append(reason) }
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
        if has(a, #"尽量|可以考虑|最好能|可能|暂定|\b(maybe|might|preferably)\b"#) && has(b, #"必须|务必|强制|\bmust\b"#) {
            n.append("倾向可能被改为强制要求")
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
        let (positive, negative) = RequestText.split(after.lowercased())
        let sourceGoals = RequestText.split(before.lowercased()).0
        let excluded = plan.intent.excluded.joined(separator: "。")
        let retained = negative.joined(separator: "。")
        if !excluded.isEmpty {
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
            #"只[想需限要给列输出改讲写说]|仅[限需回答给列改]|just\b|only\b"#,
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
        #"预算|价钱|价格|金额|元钱|费用|成本|\d+元|budget|price"#,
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
    private(set) var fields = Set<String>()
    private(set) var active = false
    private var refused = Set<String>()
    init(_ input: String) {
        guard Fit.contains(input, Self.marker) else { return }
        for clause in Fidelity.clauses(input) {
            guard let marker = clause.range(of: Self.marker, options: .regularExpression) else { continue }
            let negated = Fit.contains(clause, Self.negative)
            if !negated { active = true }
            let prefix = String(clause[..<marker.lowerBound])
                .replacingOccurrences(of: #"(?:不要|不能|不得|不许|禁止|勿|别|不可|不用|不)(?:再)?(?=把|$)"#,
                    with: "", options: .regularExpression)
                .replacingOccurrences(of: Self.qualifier, with: "", options: .regularExpression)
            for item in prefix.components(separatedBy: CharacterSet(charactersIn: "、和与及")) {
                let name = item.replacingOccurrences(
                    of: #"^(?:请|把|将|让|其中|并|且|关于|先|暂时|要|需要|给|\s)+"#, with: "", options: .regularExpression)
                if negated {
                    refused.insert(String(name.suffix(8)))
                } else if !name.isEmpty {
                    fields.insert(String(name.suffix(8)))
                }
            }
        }
    }

    func lost(in output: String) -> Bool {
        guard active || !refused.isEmpty else { return false }
        let next = BlankFields(output)
        guard active == next.active, refused == next.refused else { return true }
        guard active else { return false }
        let clauses = Fidelity.clauses(output)
        guard fields.count <= 64, next.fields.count == fields.count else { return true }
        for field in fields {
            guard next.fields.contains(where: { $0.hasSuffix(field) }) else { return true }
            for part in clauses where part.contains(field) {
                let positive = RequestText.split(part).0
                if Fit.contains(positive, #"向用户确认|请先询问|请先确认|请提供|请补充|追问|待定|待填|待确认|待补充"#) {
                    return true
                }
                let literal = NSRegularExpression.escapedPattern(for: field)
                if Fit.contains(positive, literal + #"(?:\s*[:：]|定为|改为|填写|填入|写成|设为|为)\s*(?!留空|空着|保持空白)\S+"#) {
                    return true
                }
            }
        }
        return fields.isEmpty && Fit.contains(output, "向用户确认|请先询问|请先确认|请提供")
    }
}
