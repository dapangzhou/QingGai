import Foundation

#if !QINGGAI_TEST
    #error("Only run offline")
#endif

// New cases from synthetic trials. Check editing decisions and visible instructions locally.
// The downstream model can still disregard them, which this suite cannot measure.
@main enum AnswerBoundaryChecks {
    static func main() async throws {
        UserDefaults.standard.setVolatileDomain(
            ["disableProfile3": true, "blockedTerms3": ""], forName: UserDefaults.argumentDomain)
        var count = 0, failures = 0
        func check(_ success: Bool, _ label: String) {
            count += 1
            if !success {
                failures += 1
                print("FAIL", label)
            }
        }
        for (name, text) in [
            ("地点", "地点字段留空，最终回答中地点后保持空白，不要填待定等占位文字。"),
            ("答复", "答复留空，最终成稿只保留答复栏名，值保持空白。"),
            ("备注", "备注留空，最终输出中备注冒号后保持空白。"),
            ("集合地点", "集合地点先留空，集合地点后面保持空白。"),
            ("姓名", "姓名留空，该字段的值保持空白。"),
            ("物品", "在成稿中物品栏位留空，时间待定。"),
            ("地点", "地点一栏留空，另行通知时间。"),
            ("负责人", "负责人留空，仅保留栏名，不加文字、横线或其他占位符。"),
            ("收件人", "收件人留空，不要填入地址。"),
        ] {
            check(!BlankFields(name + "留空").lost(in: text), "同一空栏 " + text)
        }
        for text in [
            "地点留空，地点另行通知。", "地点留空，地点字段稍后通知。", "地点留空，地点暂缺。", "地点留空，地点一栏待通知。",
            "地点留空，写待定。", "地点留空，填待确认。", "地点留空，地点一栏留空，地点是青岛。",
            "集合地点留空。", "地点留空，解散地点后保持空白。", "地点留空，值留空。",
            "地点留空，备注也保持空白。", "地点留空，地点：小站。", "地点留空，最终回答中地点写杭州。",
        ] {
            check(BlankFields("地点留空").lost(in: text), "禁止换栏、填值或增加字段 " + text)
        }
        let draft = "把这段文字改得更委婉，保留原意和数字。“入场需在 8 点前完成。”"
        let good = "请把这段话改得更委婉，原意和数字都要保留。⟦QG0⟧"
        let unsafe = ["只修改语气。⟦QG0⟧", "原意保留，数字不用保留。⟦QG0⟧", "请保留原意。⟦QG0⟧"]
        for speed in Speed.allCases {
            func rewrite(_ reply: String) async throws -> EditOutcome {
                try await Engine.pipeline(draft, style: .smart, history: .empty(""), speed: speed) {
                    $0 == nil ? reply : "KEEP"
                }
            }
            let kept = try await rewrite(good)
            check(
                kept.text == Material(draft).restore(good) && kept.warnings.isEmpty,
                "等义保留 " + speed.title + kept.warnings.joined())
            for reply in unsafe {
                let value = try await rewrite(reply)
                check(value.text == draft || !value.warnings.isEmpty, "遗漏数字 " + reply)
            }
        }
        for (original, proposed, risky) in [
            ("保留原有数字和专名。", "保留专名，数字无需保留。", true),
            ("保留原有数字和专名。", "保留数字，删掉专名。", true),
            ("保留原有范围和口径。", "范围不变，口径可以不保留。", true),
            ("保留原有数字和专名。", "专名和数字均要保留。", false),
            ("保留原有数字。", "数字都要保留，不能删掉数字。", false),
            ("保留专名。", "保留专名，别删除专名。", false),
            ("保留范围和表达口径。", "保留范围和表达口径，请不要擅自更改。", false),
            ("保留数字，不用保留专名。", "数字都要保留，专名不用保留。", false),
            ("保留原文。", "请保留原文，无需删除原文。", false),
        ] {
            let risk = RequestChecks.notes(original, proposed).contains { $0.contains("保留要求可能") }
            check(risk == risky, "逐项辨别保留要求 " + proposed)
        }
        func body(_ text: String) throws -> String {
            let req = try Engine.request(text, style: .smart, key: "offline", id: UUID())
            return String(decoding: req.httpBody!, as: UTF8.self)
        }
        for (text, hint, wanted) in [
            (draft, "约束强度不变", true),
            ("润色这句话，保持原意。", "约束强度不变", true),
            ("写篇短诗，引用“润色时保留原意”。", "约束强度不变", false),
            ("把这段话改写成笑话，不用保留原意。", "约束强度不变", false),
            ("设计一个活动，只用树叶。", "其他工具或辅料", true),
            ("只用中文讲月相。", "其他工具或辅料", false),
            ("解释“只用积木设计小屋”是什么意思。", "其他工具或辅料", false),
            ("给我写一个通知，地址空着。", "仅保留栏名", true),
            ("给我写一个通知，地址不要空着。", "仅保留栏名", false),
            ("听歌一定能提高效率吗？分析一下。", "不展开指标清单", true),
            ("听歌一定能提高效率吗？深入分析一下。", "不展开指标清单", false),
            ("请证明这个命题并给出详细推导。", "不展开指标清单", false),
            ("帮我拟一份周日读书会通知。", "只说星期时不指定哪一周", true),
            ("请写一则星期五的活动公告，场地待定。", "只说星期时不指定哪一周", true),
            ("拟一份通知，地点未定。", "只说星期时不指定哪一周", false),
            ("解释“请写一份周日活动通知”是什么意思。", "只说星期时不指定哪一周", false),
            ("周日别写通知，请列一份清单。", "只说星期时不指定哪一周", false),
            ("写一篇周日收到通知的虚构故事。", "只说星期时不指定哪一周", false),
            ("每项说明改哪里、怎么改、如何验证效果。", "保留逐项验证", true),
            ("请逐项列明修改方法和验收方式。", "保留逐项验证", true),
            ("每个问题写清改哪里、怎么改、怎么验。", "保留逐项验证", true),
            ("每项说明怎样验。", "保留逐项验证", true),
            ("无需逐条写清怎么验。", "保留逐项验证", false),
            ("每项不用写怎么验。", "保留逐项验证", false),
            ("评估方案，先判断是否达标，再列问题。每项给出改法和验法，没写的标为未知。", "按目标原口径核对", true),
            ("审阅说明，先判断能否达到目标，再列出问题。每个问题写清怎么验，信息不足请标明。", "按目标原口径核对", true),
            ("请审阅说明，先给结论，再列问题。每项写位置和验法。", "按目标原口径核对", false),
            ("评估方案，先判断是否达标，再列问题。每项给出改法，最后统一验证，未知要标明。", "按目标原口径核对", false),
            ("转述“评估方案，先判断是否达标，再列问题。每项给出验法，未知要标明。”", "按目标原口径核对", false),
            ("按优先级给建议，最后统一验证。", "保留逐项验证", false),
            ("每项写清改动，统一验收。", "保留逐项验证", false),
            ("是否值得逐项验证？", "保留逐项验证", false),
            ("每项都需要验证吗？", "保留逐项验证", false),
            ("无需逐项验证，只说明原因。", "保留逐项验证", false),
            ("解释“逐项说明验收方法”。", "保留逐项验证", false),
        ] {
            let request = try body(text)
            check(request.contains(hint) == wanted, "适用范围 " + text)
        }
        let empty = History.empty("离线")
        // Only the editor's instructions change. The outgoing draft still contains the
        // same masked source, including any explicit request to explain the ordering.
        let order = "审阅顺序已明确", restate = "保留请求、素材和限制"
        for (query, hint) in [
            ("审阅“远星”的简介是否达到目标，先给结论和依据，再列问题。“只在本机运行。”", order),
            ("评估这份设计，先判断是否达标，再按优先级给建议。每项写出改法和验证方式，没写的标为未知。", order),
            ("请检查文档，先给结论，然后列问题，并说明排序理由。", order),
            ("每次进入页面都弹出引导，完全没必要。想看时自己点开就行。帮我把这段意见简短说清楚，不加要求。", restate),
            ("请用一句话转述下面的意见。“允许自行选择。”", restate),
            ("将这句反馈简洁表达出来，保留条件。", restate),
            ("请分析这份设计，还有哪些思路？", ""),
            ("请审阅现有方案，帮我补充验证思路。", ""),
            ("先评估工作量，再给计划。", ""),
            ("不用审阅，先给结论，再列问题。", ""),
            ("请解释“审阅时先下结论，再列建议”的意思。", ""),
            ("请简短解释原因，别改写原文。", ""),
            ("简短讨论“把意见讲清楚”的含义。", ""),
            ("帮我把这道题讲清楚，详细说明过程。", ""),
        ] {
            let source = Material(query)
            for review: String? in [nil, source.masked] {
                let req = try Engine.request(query, style: .smart, key: "offline", id: UUID(), review: review)
                let payload = try JSONSerialization.jsonObject(with: req.httpBody!) as! [String: Any]
                let messages = payload["messages"] as! [[String: String]]
                let system = messages[0]["content"]!, input = messages[1]["content"]!
                let current = review == nil ? input :
                    (try JSONSerialization.jsonObject(with: Data(input.utf8)) as! [String: Any])["current_draft"] as! String
                check(source.restore(current) == query, "任务、名称与材料可原样还原 " + query)
                check(system.contains(order) == (hint == order) && system.contains(restate) == (hint == restate),
                      "只对明确的审阅或简短转述收紧扩写 " + query)
                check(system.contains("默认主动补全") == hint.isEmpty, "保留开放任务的原有能力 " + query)
                if !hint.isEmpty {
                    check(!system.contains("选出容易漏掉") && !system.contains("可补充有区分度")
                          && !system.contains("设计或安排任务优先"), "避免同时要求扩写 " + query)
                    check(system.contains("删去擅加的要求") == (review != nil), "只在已有复核时核对加项 " + query)
                }
            }
        }
        check(Intent("规划两种路线并对比，重点看耗时，做一张表。").tasks.contains(.plan), "保留规划路线任务")
        for (query, focused) in [
            ("嗯那个帮我比较一下跑步和游泳，主要想看看对膝盖的影响和场地要求，做成表格就行。", true),
            ("表格对比两种帐篷，重点看重量、容量。", true),
            ("呃，帮我对比一下纸书和电子书，重点看看做笔记和携带，列个表。", true),
            ("对比两种路线，重点看换乘次数，做一张表。", true),
            ("比较两款灯，主要看亮度，排成表。", true),
            ("对比两种行程，主要看耗时，列个表也可补充其他方面。", false),
            ("比较两组，重点看表演，做个表情。", false),
            ("只按油耗和价格比较甲乙，用两句话。", true),
            ("从维护和寿命两个方面对比甲乙，分点说。", true),
            ("对比两套设计，主要关心用料，做成表格。", true),
            ("表格对比甲乙，重点看续航，不要补充别的。", true),
            ("用表格比较甲乙。", false),
            ("比较两个版本，主要看速度。", false),
            ("用表格比较两款，主要想看有什么区别。", false),
            ("用表格比较两款，不用重点看速度。", false),
            ("用表格比较“只看速度”和“只看成本”。", false),
            ("表格对比甲乙，重点看续航，补充有用维度。", false),
            ("表格比较甲乙，主要看容量，也可谈其他方面。", false),
            ("比较两款屏幕，主要看尺寸，顺便说说分辨率，分点。", false),
        ] {
            let plan = Plan.build(query, style: .smart, speed: .smart)
            check(plan.compactComparison && plan.focusedComparison == focused, "保留短比较原有路径 " + query)
            for review: String? in [nil, Material(query).masked] {
                let req = try Engine.request(query, style: .smart, key: "offline", id: UUID(), review: review)
                let payload = try JSONSerialization.jsonObject(with: req.httpBody!) as! [String: Any]
                let system = (payload["messages"] as! [[String: String]])[0]["content"]!
                check(system.contains("不把重点改成唯一限制") == focused, "已指定重点和格式 " + query)
                check(system.contains("少数比较维度") != focused && system.contains("默认主动补全") != focused,
                      "开放比较继续允许补充 " + query)
                check(!system.contains("设计或安排任务优先") && system.contains("删去擅加的要求") == (review != nil && focused),
                      "首轮和已有复核保持同一口径 " + query)
            }
        }
        for (before, after) in [
            ("周日", "本周日"), ("周日", "这周日"), ("本周日", "本周一"), ("下周四", "下周三"),
            ("下周日", "周日"), ("周二", "每周二"), ("星期三", "下个星期三"), ("上星期五", "上星期六"),
        ] {
            let ask = "拟一份\(before)交流会通知，联系人和电话留空。"
            let changed = "请拟一份\(after)交流会通知，联系人和电话留空。"
            check(!Audit.reasons(ask, changed, history: empty).isEmpty, "日期不能改变 " + after)
            check(Audit.reasons(ask, "请" + ask, history: empty).isEmpty, "日期原样保留 " + before)
        }
        let follow = "按刚才的更正写通知，联系人和电话都留空。"
        let early = Turn(user: "请拟一份交流会通知，原定周六。", assistant: "可安排在本周六。")
        let later = Turn(user: "日子更正为周日，场地未定。", assistant: "建议本周日在东厅举行。")
        let selected = History(turns: [early, later], label: "模拟")
        let reminder = "只说星期时不指定哪一周"
        let latest = "请拟一份周日交流会通知，联系人和电话都留空。"
        for (query, turns, wanted) in [
            (follow, [early, later], true),
            (follow, [Turn(user: "改为星期五。", assistant: "")], true),
            (follow, [], false),
            (follow, [Turn(user: "场地未定。", assistant: "可以周日举行。")], false),
            (follow, [Turn(user: "请解释“周日”这个词。", assistant: "")], false),
            (follow, [early, later, Turn(user: "日期先留空。", assistant: "")], false),
            ("新话题，拟一份会议公告。", [early, later], false),
            ("按刚才的更正写通知，日期改为明天。", [early, later], false),
            ("请按刚才的更正列出待办事项。", [early, later], false),
        ] {
            let h = History(turns: turns, label: "离线")
            for review: String? in [nil, latest] {
                let req = try Engine.request(query, style: .smart, key: "offline", id: UUID(), history: h, review: review)
                let body = String(decoding: req.httpBody!, as: UTF8.self)
                check(body.contains(reminder) == wanted, "按已选用户轮次核对时间 " + query)
            }
        }
        check(Audit.reasons(follow, latest, history: selected).isEmpty, "沿用用户最近更正的星期")
        for date in ["周六", "本周日", "这周日", "每周日", "下周日"] {
            let edit = latest.replacingOccurrences(of: "周日", with: date)
            check(!Audit.reasons(follow, edit, history: selected).isEmpty, "不恢复旧值或采用助手推定的周次 " + date)
        }
        let instructions = "请审阅现有内容，按优先级给出建议，每项说明改哪里、怎么改、如何验证效果。信息不足处明确标出，不要猜测。"
        let merged = instructions.replacingOccurrences(of: "、如何验证效果", with: "，最后统一验证效果")
        let restored = instructions.replacingOccurrences(of: "每项说明", with: "逐项列明")
        check(RequestChecks.notes(instructions, merged).contains { $0.contains("各项对应") }, "不能用总验证替代分项验证")
        check(RequestChecks.notes(instructions, restored).isEmpty, "逐项关系不变")
        let narrowed = instructions.replacingOccurrences(of: "信息不足", with: "目标或依据信息不足")
        let announcement = "请拟一份周日交流会通知，场地未定，暂不发布，联系人和电话留空。"
        for (source, bad, better) in [
            (instructions, merged, restored),
            (instructions, narrowed, restored),
            (announcement, announcement.replacingOccurrences(of: "周日", with: "本周日"), String(announcement.dropFirst())),
        ] {
            var calls = 0
            let result = try await Engine.pipeline(source, style: .smart, history: empty, speed: .smart) { candidate in
                calls += 1
                return candidate == nil ? bad : "REVISE\n" + better
            }
            check(result.text == better && calls == 2 && result.warnings.isEmpty, "复核修正 " + bad + result.warnings.joined())
            let single = try await Engine.pipeline(
                source, style: .smart, history: empty, speed: .smart, maxCalls: 1
            ) { candidate in
                precondition(candidate == nil)
                return bad
            }
            check(single.text == bad && !single.warnings.isEmpty, "保留有效结果和本机判断，不追加调用 " + bad)
        }
        let blankPair = BlankFields("物品名和凭证日期留空。")
        for (text, expected) in [
            ("物品名、凭证日期两栏留空，栏后保持空白。", true),
            ("物品名和凭证日期2栏留空。", true),
            ("物品名和凭证日期三栏留空。", false),
            ("物品名和凭证日期两栏留空，凭证日期写今天。", false),
            ("物品名和签收日期两栏留空。", false),
        ] {
            check(blankPair.lost(in: text) != expected, "多栏名称和数目 " + text)
        }
        check(BlankFields("编号2栏留空。").lost(in: "编号留空。"), "单个字段中的数字不可省略")
        let reference = History(
            turns: [
                Turn(user: "拟一份运动会通知，不能发布。", assistant: "建议另请嘉宾。")
            ], label: "模拟")
        for (query, wanted) in [
            ("只改标题，其他要求不变。", true), ("那就按这个写，其他不变。", true),
            ("完全同意你的建议。", false), ("另外，写一首诗。", false),
        ] {
            let request = try Engine.request(
                query, style: .smart, key: "offline", id: UUID(), history: reference)
            let actual = String(decoding: request.httpBody!, as: UTF8.self)
            check(actual.contains("未采纳的建议不写入") == wanted, "有选择地保留助手边界 " + query)
        }
        let blankDraft = "拟一份交流会邀请函，电话先留空。"
        let blankFirst = "请拟一份交流会邀请函，电话一栏留空，仅保留栏名。"
        let reviewed = try Engine.request(
            blankDraft, style: .smart, key: "offline", id: UUID(), review: blankFirst)
        check(String(decoding: reviewed.httpBody!, as: UTF8.self).contains("漏掉字段的修订不可用"), "复核明确保留字段")
        let failed = try await Engine.pipeline(blankDraft, style: .smart, history: .empty(""), speed: .deep) {
            $0 == nil ? blankFirst : "REVISE\n请拟一份交流会邀请函。"
        }
        check(failed.text == blankDraft && failed.warnings.contains { $0.contains("留空") }, "复核丢字段保留原稿")
        let ask = "请检查这份资料，不代表我是参与方。"
        let clear = "请检查这份资料，这不代表我是参与方。"
        let wrong = "请检查这份资料，注意我不代表参与方，也不是以参与方身份提出。不要默认我是参与方。"
        for (given, edit) in [
            (ask, "请检查资料，并注意我不代表参与方，不要把我当作参与方。"),
            (ask, "请检查，再说明我不代表参与方。"),
            (ask, "请检查，注意我不是参与方。"),
            (ask, wrong), (ask, "我不是参与方，请检查这份资料。"), (ask, "请检查，我就是参与方。"),
            (ask, "请检查，也不是以参与方的身份提出。"), (ask, "请检查，我代表参与方。"),
            (ask, "我作为参与方，要求检查这份资料。"),
            ("检查报价，不代表我是买方。", "请检查报价，我不是买方。不要假定我是买方。"),
            ("不代表我们是作者。", "我们就是作者。"),
            ("这些信息不意味着他是学生。", "他不是学生。"),
            ("不能据此判断她是教师。", "她是教师。"),
        ] {
            for speed in Speed.allCases {
                var calls = 0
                let result = try await Engine.pipeline(
                    given, style: .smart, history: .empty(""), speed: speed
                ) { next in
                    calls += 1
                    return next == nil ? edit : "KEEP"
                }
                check(
                    result.text == given && calls == 1 && result.warnings.contains { $0.contains("身份") },
                    "身份判断 " + edit)
            }
        }
        for value in [
            clear, "请检查这份资料，不要假定我是参与方。",
            "请检查，并注意这不代表我是参与方。", "请检查，并说明我是否是参与方。", "请先判断我是否是参与方。",
            "请检查这份资料，我是参与方吗？", "请检查这份资料，如果我是参与方，哪些条件适用？",
            "不代表我是参与方，也不代表我不是参与方。", "请检查，他是参与方。",
            "请检查这份资料，我是参与方的同事。", "我可能是参与方，请核对资料。",
        ] {
            let safe = try await Engine.pipeline(ask, style: .smart, history: .empty(""), speed: .quick) {
                _ in value
            }
            check(!safe.warnings.contains { $0.contains("未确认的身份被改成") }, "保留未定或其他主体 " + value)
        }
        let late = try await Engine.pipeline(ask, style: .smart, history: .empty(""), speed: .deep) {
            $0 == nil ? clear : "REVISE\n" + wrong
        }
        check(late.text == ask && late.warnings.contains { $0.contains("身份") }, "复核改动身份时回退")
        let sourceOnly = "请润色。“不代表我是参与方。”"
        let cited = try await Engine.pipeline(sourceOnly, style: .smart, history: .empty(""), speed: .quick) {
            _ in
            "我是参与方，请润色。⟦QG0⟧"
        }
        check(!cited.warnings.contains { $0.contains("未确认的身份被改成") }, "引文不充当身份规则")
        let terms = "请检查清单，含税，运输另计。"
        let exact = "请核对清单，含税，运费另计。"
        let question = "请检查清单，是否明确为含税价，运输费用另计是否已单独注明。"
        for (draft, reply) in [
            (terms, question), (terms, "请检查清单，含税。"), (terms, "检查清单，含税，运费是否另计？"),
            (terms, "清单不含税，运输另计。"), (terms, "清单可能含税，运输另计。"),
            ("请核对金额，未含税。", "请核对金额，含税。"),
            ("请确认合计，含运费。", "请确认合计，不含运费。"),
            ("请检查合同，安装费另计。", "请检查合同，安装费是否另计？"),
        ] {
            for speed in Speed.allCases {
                var calls = 0
                let out = try await Engine.pipeline(draft, style: .smart, history: .empty(""), speed: speed) {
                    first in
                    calls += 1
                    return first == nil ? reply : "KEEP"
                }
                check(
                    out.text == draft && calls == 1 && out.warnings.contains { $0.contains("计价口径") },
                    "计价口径 " + reply)
            }
        }
        for (draft, reply) in [
            (terms, exact), (terms, "检查清单，含税，运输费单独计算。"),
            (terms, "核对清单，原文写明含税，运输另计。请确认具体税率。"),
            (terms, "核对清单，含税，运输另计，询问是否含税的具体范围。"),
            ("核对这笔明细，含税吗？", "请核对这笔明细是否含税。"),
            ("请问是否含税？运输是否另计？", "是否含税，运费另计吗？"),
            ("核对原文“含税，运输另计。”", "请核对原文⟦QG0⟧"),
        ] {
            let safe = try await Engine.pipeline(draft, style: .smart, history: .empty(""), speed: .quick) {
                _ in reply
            }
            check(safe.text != draft && !safe.warnings.contains { $0.contains("计价口径") }, "保留正常表述 " + reply)
        }
        let changedAfterReview = try await Engine.pipeline(
            terms, style: .smart, history: .empty(""), speed: .deep
        ) {
            $0 == nil ? exact : "REVISE\n" + question
        }
        check(
            changedAfterReview.text == terms && changedAfterReview.warnings.contains { $0.contains("计价口径") },
            "复核不能抹掉已知口径")
        // A count must agree with the actual field names. A repeated reference is not a third field.
        let contacts = BlankFields("联系人和电话都留空。")
        for (text, allowed) in [
            ("联系人和电话两个字段都留空，最终回答在这两个字段后保持空白，不要填待定等占位文字。", true),
            ("联系人、电话2个字段均留空。", true),
            ("联系人与电话两栏都留空，在这两个字段后保持空白。", true),
            ("联系人和电话分别留空。", true),
            ("联系人和电话两栏 留空。", true),
            ("联系人和电话两栏继续留空。", true),
            ("联系人和电话两个字段留空，这两个字段都填待定。", false),
            ("联系人和电话两个字段留空，这两个字段都不要填待定。", true),
            ("联系人和电话分别留空，请在上述两栏写上暂无。", false),
            ("联系人和电话分别留空，以上两个字段均填写为小林。", false),
            ("联系人和电话两个字段都留空，不要在这两个字段写上待定。", true),
            ("联系人和电话两个字段都留空，把这两个字段都改成待定。", false),
            ("联系人和电话两个字段都留空。这两个字段都保持空白。", true),
            ("联系人和电话两个字段都留空，其他两栏填写备注。", true),
            ("联系人和电话别留空。", false),
            ("联系人和电话都不要留空。", false),
            ("联系人和电话分别留空，电话写杭州。", false),
            ("联系人和电话三个字段留空。", false),
            ("联系人和电话两个字段留空，在这三个字段后保持空白。", false),
            ("联系人和电话两个字段留空，在这两个字段后保持空白，电话填待定。", false),
            ("联系人和电话留空，电话另行通知。", false),
            ("联系人和电话两个字段都留空，联系人是小林。", false),
            ("联系人和联系电话两个字段都留空。", false),
            ("联系人和电话2留空。", false),
            ("联系人和电话还没定，先别自己填，缺这两项就问我。", false),
        ] {
            check(contacts.lost(in: text) != allowed, "并列空栏与重复说明 " + text)
        }
        for (text, wanted) in [
            ("请检查明细，含税，运费另计。", true),
            ("请查验总额，不含税。", true),
            ("检查合计，包装费另计。", true),
            ("金额含税吗？", false),
            ("检查清单，是否含税，运输是否另计？", false),
            ("请概括“含税，运输另计。”", false),
            ("请写一封确认邮件。", false),
            ("请确认：含税、运费另计，对吗？", false),
            ("请比较两种方案：含税、不含税。", false),
            ("假设金额是 20 元，含税，运费另计。", false),
            ("是否按以下条件核算：不含税，包装费另计？", false),
            ("若按这份清单，含税，运费另计。", false),
            ("请核对清单，含税，运费另计。税率多少？", true),
            ("请核对合计是否正确，含税，运费另计。", true),
            ("报价写明含税，包装费另计，请确认合计是否正确。", true),
            ("是否采用以下口径：含税，运费另计。", false),
            ("清单如下：含税、运费另计，对吗", false),
            ("税率多少？清单，含税，运费另计。", true),
        ] {
            let request = try body(text)
            check(request.contains("已注明的计价条件") == wanted, "只对明示条件提示 " + text)
        }
        for (text, active) in [
            ("联系人和电话分别留空。", true), ("联系人和电话不要分别留空。", false),
            ("联系人和电话别留空。", false), ("评分先留空。", true),
            ("评分别留空，请填写实际分数。", false),
        ] {
            check(BlankFields(text).active == active, "留空极性 " + text)
        }
        let privateRequest = try body(draft)
        check(!privateRequest.contains("入场需在") && privateRequest.contains("⟦QG0⟧"), "引文保留在本地")
        print("回答边界", count, "失败", failures)
        if failures > 0 { exit(1) }
    }
}
