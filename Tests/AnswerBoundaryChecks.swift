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
        ] {
            let request = try body(text)
            check(request.contains(hint) == wanted, "适用范围 " + text)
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
