import Foundation

@main enum SemanticChecks {
    static func main() async throws {
        var n = 0, failures = 0
        func check(_ ok: Bool, _ title: String) {
            n += 1
            if !ok { print("FAIL", title); failures += 1 }
        }
        func history(_ s: String, _ assistant: String = "已了解") -> History {
            History(turns: [Turn(user: s, assistant: assistant)], label: "模拟")
        }
        func assess(_ draft: String, _ result: String, _ h: History = .empty("")) async throws -> EditOutcome
        {
            try await Engine.pipeline(draft, style: .smart, history: h, speed: .smart, maxCalls: 1) { prev in
                precondition(prev == nil)
                return result
            }
        }
        func risky(_ draft: String, _ result: String, _ h: History = .empty("")) async throws {
            let out = try await assess(draft, result, h)
            check(out.text == draft || !out.warnings.isEmpty, "不应自动回填 " + draft + " → " + result)
        }
        let swapped = [
            ("请老王转告阿哲，阿哲负责订餐", "请阿哲转告老王，老王负责订餐"),
            ("让小许联系小陈", "让小陈联系小许"),
            ("请阿英提醒阿吉开门", "请阿吉提醒阿英开门"),
            ("请甲方告知乙方调查结果", "请乙方告知甲方调查结果"),
            ("请让张三通知李四", "请让李四通知张三"),
            ("小苏问问小白能不能帮忙", "小白问问小苏能不能帮忙"),
            ("Ask Max to notify Sam.", "Ask Sam to notify Max."),
            ("我要的是方案，先不执行", "直接执行方案"),
            ("只给我草稿，暂不公布", "请立即公布"),
            ("先让我看看是否可行", "立刻提交申请"),
            ("能不能代为预约", "马上代为预约"),
            ("只能私下联系，不得公开发布", "公开发布后再联系"),
            ("请描述一次尝试，不写真实名字", "写上真实姓名，不用写价格"),
            ("不用讲背景，别透露结尾", "不用讲背景，写明结尾"),
            ("请勿添加图片，只需要标题", "请勿添加网址，只需要图片"),
            ("不买书，先借来读", "先买书，不借"),
            ("不要带盐，带糖", "不要带糖，带盐"),
            ("别用胶水，可以用胶带", "别用胶带，可以用胶水"),
            ("请别修改文案，先删除空行", "请先修改文案，别删除空行"),
            ("别说时间，只告诉我地点", "别说地点，只告诉我时间"),
            ("舒适比价格更重要", "比较舒适和价格"),
            ("耐用比轻便更重要", "轻便比耐用更重要"),
            ("该不该学滑雪", "告诉我从哪里学滑雪"),
            ("是否需要购买会员", "该如何购买会员"),
            ("要不要续租", "什么时候续租"),
            ("地点未确定，预算已定", "地点确定在书店，预算已定"),
            ("日期还没定，场地可能是学校", "日期定于今晚，场地可能是学校"),
            ("可能要延期，时间也未定", "决定延期，时间仍未定"),
            ("如果需要借用工具，先问我", "我已借到工具，先问我"),
            ("假如报名费是 80 元呢", "报名费是 80 元"),
            ("如果能请假就去，别确认出席", "我会出席，别再询问"),
        ]
        for (a, b) in swapped { try await risky(a, b) }
        let prior = [
            ("请小顾转达给小齐，寒假活动照旧", "请小齐转达给小顾，寒假活动照旧"),
            ("不提收费，也别写人名", "不提收费，加上名字"),
            ("只看草稿，不发布", "发布文案"),
            ("还没决定是否延期", "我们决定延期"),
            ("地点暂定，周末也许会下雨", "地点确定在家，周末也许会下雨"),
            ("不要提电话和地址", "不要提电话，写上地址"),
            ("不要使用插电工具", "用电动工具"),
            ("请勿增加链接", "请加一个网址"),
            ("先不要解释理由", "给个说法，讲讲原因"),
            ("照片别公开，不附照片", "请附照片"),
            ("只能用于参考，先别发给别人", "立即发送给别人"),
            ("不要许诺，也别写费用", "不含费用，保证明天处理"),
            ("不要列举型号", "推荐具体产品"),
            ("可能要取消", "我们取消吧"),
            ("保留所有记录，暂时不能删除", "请直接删除旧记录"),
            ("Do not publish the address.", "Display the location."),
            ("Never include dates or prices.", "Mention dates but exclude prices."),
        ]
        for (a, b) in prior { try await risky("按建议继续", b, history(a)) }
        for (a, b) in [
            ("别写价格", "不要提收费"), ("不能公开姓名", "别透露名字"),
            ("不附链接", "不要加网址"), ("先别买", "不用购买"),
            ("不出现照片", "不加图片"), ("不用电", "不用插电"),
            ("别解释原因", "无需说明理由"), ("不提供地址", "不要说位置"),
            ("不提品牌", "先不写牌子"), ("不要承诺", "不给保证"),
            ("不公布号码", "不要提电话"), ("不要放表格", "不用表格"),
            ("Do not include numbers in the address.", "Do not mention the address."),
        ] {
            check(!ContextLimits.missing(history(a), request: "继续", result: b), "等义要求 " + a)
        }
        for (a, r, retain) in [
            ("不要写地址，别提费用", "现在可以提费用，不写地址", "不提地址"),
            ("不写价格，不透露电话", "现在可以写电话", "不写价格"),
            ("不加照片，不说日期", "允许使用照片", "不提日期"),
        ] {
            let h = history(a)
            check(ContextLimits.missing(h, request: r, result: "全部列出"), "一项解除，不放宽其他")
            check(!ContextLimits.missing(h, request: r, result: retain), "具体解除 " + r)
        }
        let h = history("不要包含地址", "可以写地址。")
        for q in ["能否写地址", "如果可以提地址", "还不可以提地址", "要不要提地址", "是否可以提地址", "按你的建议"] {
            check(ContextLimits.missing(h, request: q, result: "写地址"), "不能视为同意 " + q)
        }
        let start = Turn(user: "请把读书角的规则写得自然些，先不公开联系方式", assistant: "可以在文末加入电话。")
        for s in ["只采纳标题", "只同意措辞", "仅采用第一部分", "内容还没定", "先试试短版", "更正，标点也改", "我只要结论", "先按原样"] {
            let h = ContextRules.prepare(
                [start, .init(user: s, assistant: "明白")], draft: "基于刚才的内容继续", scope: .related)
            check(h.count == 2, "追问链 " + s)
        }
        for s in [
            "请把这句话翻译成简体中文，保留所有原始标点：Continue where we left off.",
            "Translate this sentence without adding words to it: Please continue.", "请润色，只改标点，其他照旧：接着上次讲。",
        ] {
            check(!ContextRules.followUp(s), "独立原文 " + s)
        }
        let mixed = History(turns: [start, Turn(user: "只同意新的标题，暂时没决定日期。", assistant: "好")], label: "")
        var mask = TurnMask(mixed); mask.selected = [1]
        let selected = try mask.filter(mixed)
        let req = try Engine.request("再来一版", style: .smart, key: "local", id: UUID(), history: selected)
        let raw = String(decoding: req.httpBody!, as: UTF8.self)
        check(raw.contains("check_turns") && !raw.contains("读书角") && !raw.contains("联系方式"), "定位仅限勾选的上文")
        let isolated = try Engine.request("再来一版", style: .smart, key: "local", id: UUID())
        check(!String(decoding: isolated.httpBody!, as: UTF8.self).contains("check_turns"), "无上文不加轮号")
        let stable = [
            ("帮我说明光的折射", "请帮我说明光的折射。"),
            ("请小夏告诉小安时间没变", "请小夏告诉小安，时间没变。"),
            ("不要提姓名", "请不要提姓名。"),
            ("给我一个标题，别加表格", "给我一个标题，别加表格。"),
            ("如果预算够就报名", "如果预算够，就报名。"),
            ("请比较安静和热闹两种风格", "比较安静和热闹两种风格。"),
            ("只要摘要，不要评论", "只要摘要，不要评论。"),
            ("日期未定，请勿发出", "日期未定，请勿发出。"),
            ("能否参加，先问一下", "先问一下能否参加。"),
            ("先写一份草稿，不要发出去", "请先写一份草稿，不要发出去。"),
        ]
        for (a, b) in stable {
            let out = try await assess(a, b)
            check(out.warnings.isEmpty, "同义句误报 " + a + " " + out.warnings.joined())
        }
        print("语义保留与隔离检查", n, "失败", failures)
        if failures > 0 { exit(1) }
    }
}
