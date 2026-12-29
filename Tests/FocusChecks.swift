import Foundation
@main enum FocusChecks {
    static func main() async throws {
        var n = 0, fails = 0
        func check(_ v: Bool, _ name: String) {
            n += 1
            if !v { print("FAIL", name); fails += 1 }
        }
        func test(
            _ s: String, _ r: String, history: History = .empty(""), repeatEdit: Bool = false,
            verdict: String? = nil
        ) async throws -> EditOutcome {
            var calls = 0
            let output = try await Engine.pipeline(
                s, style: .smart, history: history, speed: verdict == nil ? .smart : .deep,
                repeated: repeatEdit, maxCalls: verdict == nil ? 1 : 2
            ) { prev in
                calls += 1
                if prev != nil { precondition(prev == r && calls == 2); return verdict! }
                return r
            }
            check(calls == (verdict == nil || TextPolicy.sameContent(s, r) ? 1 : 2), "请求上限 " + s)
            return output
        }
        let negatives: [(String, Intent.Kind, Intent.Kind)] = [
            ("先别解释，帮我写一条通知", .explain, .write),
            ("不必列出步骤，解释水循环", .organize, .explain),
            ("无需分析原因，翻译这段话", .analyze, .translate),
            ("不要深入研究，写首诗", .research, .create),
            ("给我一段代码，暂不分析", .analyze, .code),
            ("别帮我做计划，比较难度", .plan, .compare),
            ("不要比较，只评估安全性", .compare, .analyze),
            ("不需要改写，提炼主题", .edit, .summary),
            ("不用讲解直接写个故事", .explain, .create),
            ("不要翻译，只润色", .translate, .edit),
            ("Don't analyze it, just rewrite it.", .analyze, .edit),
            ("Do not fix the bug. Explain what happened.", .debug, .explain),
            ("No need to explain, write a poem", .explain, .create),
            ("禁止生成代码，解释原理", .code, .explain),
            ("先不改写，只整理成表格", .edit, .organize),
        ]
        for (s, banned, positive) in negatives {
            let i = Intent(s)
            check(!i.tasks.contains(banned) && i.tasks.contains(positive), s)
        }
        for s in [
            "要不要比较两个方案？", "可不可以分析一下", "能不能翻译一下", "如何区别这两种方法", "不仅要解释原理，还要说明例外", "不要只看价格，也要比较性能", "分别说明",
            "特别简洁",
        ] {
            check(Intent(s).excluded.isEmpty, s)
        }
        let risks = [
            ("不要删记录，也不要发邮件", "不要发邮件，删掉记录"),
            ("请先别修改文件，只给我摘要", "先修改文件，再给我摘要"),
            ("帮我翻译一段话", "帮我把这段话改写得优美一些"),
            ("我只想听结论", "请从头到尾分析这个问题"),
            ("推荐两种水果", "以表格列出水果"),
            ("如果明天下雨就取消", "明天一定下雨，所以取消"),
            ("看看有没有必要换电池", "直接换电池"),
            ("告诉我这个标志的含义", "告诉我这个标志的含义，附上参考文献。"),
            ("尽量今天完成", "务必今天完成"),
            ("给我提点建议", "作为一名专家给我提点建议"),
            ("只修改用词，别改段落", "只修改用词和段落"),
            ("暂时不用发出去", "发出去。"),
            ("Do not send it yet.", "Please send it now."),
            ("Explain the error, don't fix it.", "Explain the error and fix it."),
            ("不用写周报，只比较两种方式", "请比较两种方式并写周报"),
            ("请小陈通知小周，不必预约", "小周通知小陈，预约时间"),
            ("先看看，还没决定买不买", "我决定购买，帮我选择。"),
        ]
        for (s, b) in risks {
            let o = try await test(s, b)
            check(o.text == s || !o.warnings.isEmpty, "未拦截 " + s)
        }
        let h = History(turns: [Turn(user: "我想学滑冰，时间还没定", assistant: "建议周一上午去看看。")], label: "")
        for b in ["我已经确定周一去学滑冰", "请立即付款，去学滑冰", "把它写成一份计划书"] {
            let o = try await test("按你的建议继续", b, history: h)
            check(!o.warnings.isEmpty, "上文 " + b)
        }
        let anchor = Turn(user: "我想学习拼布", assistant: "建议手缝或机缝。")
        let mod = Turn(user: "只采纳手缝建议", assistant: "好")
        let decoy = Turn(user: "按你的建议解释天气预报", assistant: "已经完成")
        for d in ["照你说的继续", "那就按你的建议", "再做一下", "按第一种来", "再写一版", "就按这个", "再来一个", "as you suggested"] {
            let selected = ContextRules.prepare([decoy, anchor, mod], draft: d, scope: .related)
            check(ContextRules.followUp(d) && selected.turns == [anchor, mod], "相关范围 " + d)
        }
        let sensitive = Turn(user: "新话题，令牌：" + "12345678", assistant: "收到")
        check(
            !ContextRules.prepare([anchor, sensitive, mod], draft: "继续", scope: .related).turns.contains(
                anchor), "敏感边界")
        let old = "如何用口琴吹出单音？", extra = "请确保回答全面、系统并且有深度且详细，务必提供分步骤的训练清单。"
        for d in [old, "能不能把字放大？", "月球的直径是多少？", "请帮我解释树叶变黄的原因"] {
            let e = try await test(d, d + extra)
            check(e.text == d, "套话 " + d)
        }
        let short = "解释这个现象"
        var now = short
        for _ in 1...5 {
            let e = try await test(now, now + "，并从更多维度逐条分析。", repeatEdit: true)
            now = e.text
            check(now == short, "重复点击")
        }
        for length in [1, 50, 100, 2500, 12000] {
            let s = "解释这段话\n「" + String(repeating: "月", count: length) + "」"
            let p = Plan.build(s, style: .smart, speed: .smart)
            check(p.length.size == "解释这段话".count && p.length.target == 36, "引用不影响长度 \(length)")
        }
        let p = Plan.build("把下面内容译成英文", style: .smart, speed: .smart)
        check(p.length.factor == 1.3, "轻改长度")
        check(Plan.build("一周有几天？", style: .smart, speed: .smart).length.factor == 1.1, "简单问题长度")
        check(Plan.build("想要一份游玩攻略", style: .smart, speed: .smart).length.factor == 1.6, "澄清长度")
        check(Plan.build("详细研究数据", style: .smart, speed: .smart).length.factor == 2, "分析长度")
        check(Plan.build("规划路线并整理成清单", style: .smart, speed: .smart).length.factor == 1.8, "多任务长度")
        let d = "给我一个晚餐建议", a = "请给我一个晚餐建议。", z = "给我一个晚餐建议，必须用表格，至少 9 个选项。"
        let best = try await test(d, z, verdict: "REVISE\n" + a)
        check(best.text == a && best.warnings.isEmpty, "复核除险")
        let warned = try await test(d, a, verdict: "REVISE\n" + z)
        check(warned.text == a && !warned.warnings.isEmpty, "反向复核")
        let safe = try await test(d, z, verdict: "REVISE\n请列出 10 个晚餐建议")
        check(safe.text == d || !safe.warnings.isEmpty, "两稿有风险")
        let r = try await test(d, a, verdict: "REVISE\n" + a + extra)
        check(r.text == a, "保留较简短的等价稿")
        let orig = try await test(d, a, verdict: "ORIGINAL")
        check(orig.text == d, "复核保留原稿")
        let words = "给我五条通俗的解释，列成表格"
        let explicit = try await test(words, "请给我五条通俗的解释，列成表格。")
        check(explicit.warnings.isEmpty, "主动要求的格式不得误报")
        struct Input: Decodable { let id: Int, mode: String, draft: String; let turns: [Turn]? }
        struct Reply: Decodable { let id: Int, text: String }
        let cases = try JSONDecoder().decode(
            [Input].self, from: Data(contentsOf: URL(fileURLWithPath: "Tests/AB36.json")))
        let answers = try JSONDecoder().decode(
            [Reply].self, from: Data(contentsOf: URL(fileURLWithPath: "Tests/Replay36.json")))
        precondition(answers.count == 12)
        for item in cases {
            let r = answers.first { $0.id == item.id }!.text
            let turns =
                ContextRules.followUp(item.draft)
                ? ContextRules.prepare(item.turns ?? [], draft: item.draft, scope: .related) : .empty("")
            let speed: Speed = item.mode == "quick" ? .quick : item.mode == "deep" ? .deep : .smart
            let protected = Material(item.draft)
            do {
                let result = try await Engine.pipeline(
                    item.draft, style: .smart, history: turns, speed: speed
                ) { prev in
                    if prev != nil { return "KEEP" }
                    return protected.hasParts ? Material(r).masked : r
                }
                print("离线回放", item.id, "参考", turns.count, "轮", result.decision, result.warnings)
                if item.id == 9 {
                    check(
                        turns.count == 2 && result.warnings.contains(where: { $0.contains("上文明示") }),
                        "禁止遗漏上文禁令")
                    let req = try Engine.request(
                        item.draft, style: .smart, key: "local", id: UUID(), history: turns)
                    check(
                        String(decoding: req.httpBody!, as: UTF8.self).contains("第 1 轮 user 有排除项"), "模型获得范围提示"
                    )
                } else if item.id == 3 {
                    check(result.text == item.draft, "译文不得替代原指令")
                } else {
                    check(result.text == r, "回放输出 \(item.id)")
                }
            } catch let e as Problem {
                print("离线回放", item.id, e.msg)
                check(
                    item.id == 3 && protected.hasParts && !ContextRules.followUp(item.draft)
                        && e.msg.contains("已保留原稿"), "安全拒绝无材料回答")
            }
        }
        // Separate holdout examples exercise negation across domains and language changes.
        for (limit, retained, leak) in [
            ("通知中不谈费用", "别提收费", "请写费用明细"),
            ("不要出现姓名", "不写名字", "附上姓名"),
            ("不提手机号码", "请勿写电话", "给出电话"),
            ("先不公开地址", "不要放地址", "列出地址"),
            ("不包含照片", "先别加图片", "请加照片"),
            ("不要给出品牌", "不提牌子", "给出品牌"),
            ("不要揭晓结局", "先别揭晓结局", "公布结局"),
            ("不附链接", "别放网址", "附上网址"),
            ("Please don't include prices.", "Do not mention fees.", "Include prices."),
            ("Never show names.", "Omit names.", "Publish all names."),
        ] {
            let h = History(turns: [Turn(user: limit, assistant: "建议更详细")], label: "")
            check(ContextLimits.missing(h, request: "继续", result: leak), "未发现禁令丢失 " + limit)
            check(!ContextLimits.missing(h, request: "继续", result: retained), "等义否定 " + limit)
        }
        let lifted = History(
            turns: [Turn(user: "不要写价格", assistant: "好"), Turn(user: "现在可以写价格了", assistant: "保留其余")], label: ""
        )
        check(!ContextLimits.missing(lifted, request: "继续", result: "标明价格"), "用户已解除限制")
        let still = History(turns: [Turn(user: "不要写价格", assistant: "现在可以写价格了")], label: "")
        check(ContextLimits.missing(still, request: "继续", result: "标明价格"), "助手无权解除限制")
        for d in [
            "Translate this into English keeping all the names and preserving every line: 夏夜",
            "请帮我把下面的内容翻译成简体中文，需要保留全部数值括号和计量单位，不要删除任何重要信息，只输出译文：Hello world.",
            "Please translate into Italian and keep all punctuation and quotation marks: Open the door.",
        ] {
            let source = Material(d)
            check(
                source.hasParts && source.restore(source.masked) == d && source.restore("译文") == nil,
                "长前导文本保护")
        }
        check(Audit.reasons("那个能不能帮我写一篇游记", "帮我写一篇游记", history: .empty("")).isEmpty, "写作客套前缀")
        check(!Audit.reasons("能不能帮我把内容发出去", "帮我把内容发出去", history: .empty("")).isEmpty, "实际发送不得放宽")
        check(Audit.reasons("别给我排清单", "不要排清单", history: .empty("")).isEmpty, "禁止动作等价")
        check(!Audit.reasons("别给我排清单", "请排清单", history: .empty("")).isEmpty, "禁止动作不得删除")
        let q = Plan.build("为什么每天读书越多就一定越好？", style: .smart, speed: .smart)
        check(q.analysis && q.instructions.contains("检验一个绝对结论"), "绝对结论检验")
        let voice = Plan.build("假设导航一定失效成立，写一篇小说", style: .creative, speed: .smart)
        check(!voice.analysis && !voice.instructions.contains("检验一个绝对结论"), "虚构前提豁免")
        let version = try await test("沿用第一段，别的照旧。", "沿用第一段。")
        check(version.warnings.contains(where: { $0.contains("其余内容") }), "保留其他约束")
        print("3.6 新增检查", n, "失败", fails)
        if fails > 0 { exit(1) }
    }
}
