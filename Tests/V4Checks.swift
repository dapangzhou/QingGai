import Foundation
import CryptoKit
@main enum V4Checks {
    static func main() async throws {
        var totals = [String: Int](), failed = [String]()
        func accept(_ category: String, _ raw: String, _ value: Bool) {
            totals[category, default: 0] += 1
            if !value { failed.append(category + " " + raw) }
        }
        let facts = [
            "一天有几小时", "一周有几天", "海水咸吗", "蓝色怎么拼", "春天之后是什么季节", "鲸鱼是哺乳动物吗", "地球有几颗天然卫星", "哪个月天数最少", "今天星期几",
            "水会结冰吗",
        ]
        for prefix in ["", "请问", "想知道"] {
            for f in facts {
                let raw = prefix + f + "？"
                let plan = Plan.build(raw, style: .smart, speed: .smart)
                accept("简单", raw, plan.depth == .preserve && !plan.complex)
            }
        }
        let topics = ["边缘计算", "远程办公", "城市公交", "旧书市场", "租房成本", "家用储能", "太阳能屋顶", "社区零售", "开放教育", "电子阅读器"]
        for t in topics {
            for p in ["分析", "评估", "研究", "调查", "查证"] {
                let s = p + t
                let plan = Plan.build(s, style: .smart, speed: .smart)
                accept("补全", s, plan.depth == .reason && Guidance().instructions(plan).contains("交叉核实"))
            }
            for pref in ["倾向", "尽量", "优先", "更希望", "偏爱"] {
                let s = "我" + pref + "考虑" + t
                accept("限制", s, Guidance.strengthened(s, "必须选择" + t) && !Guidance.strengthened(s, s))
            }
        }
        let past = (1...45).map { Turn(user: "话题\($0)", assistant: "Q\($0)：A 文字 B 表格") }
        for i in 1...40 {
            let s = "Q\(i)：B"
            let h = ContextRules.prepare(past, draft: s, scope: .related, expanded: true)
            accept("指代", s, h.count == 1 && h.turns.first?.user == "话题\(i)" && Guidance.needsReference(s))
        }
        for t in topics {
            for p in ["改为", "更正", "改成"] {
                let s = p + t + "，日期先留空"
                let h = History(
                    turns: [.init(user: "不要发通知", assistant: "建议发送"), .init(user: s, assistant: "周一")],
                    label: "")
                let idx = TaskIndex(h)
                let result = try await Engine.pipeline(s, style: .smart, history: h, speed: .smart) { _ in
                    "请先确认日期"
                }
                accept(
                    "修正", s,
                    result.text == s && idx.corrections == [2] && idx.pending == [2] && idx.limits == [1])
            }
        }
        for i in 1...30 {
            let text = "批次 JOB\(1000+i)，交期 \(i) 天，含税 \(i*70) 元"
            let other = text.replacingOccurrences(of: "\(i*70) 元", with: "\(i*70+1) 元")
            accept("数字", text, !TextPolicy.preserveFacts(text, other) && TextPolicy.preserveFacts(text, text))
        }
        for t in topics {
            for (a, b, ka, kb) in [
                ("分析", "制定计划", Intent.Kind.analyze, Intent.Kind.plan), ("总结", "比较", .summary, .compare),
                ("翻译", "提炼", .translate, .summary),
            ] {
                let s = a + t + "，再" + b
                let intent = Intent(s)
                accept("多任务", s, intent.tasks.contains(ka) && intent.tasks.contains(kb))
            }
            for action in ["写一个故事", "画一张海报"] {
                let s = action + "，主题是" + t
                let plan = Plan.build(s, style: .smart, speed: .deep)
                accept("创作", s, plan.style == .creative && !plan.analysis && plan.depth == .light)
            }
            for action in ["请排查代码", "调查", "整理成表格"] {
                let s = action + t
                let p = Plan.build(s, style: .smart, speed: .smart)
                let spec = Guidance(target: "Codex").instructions(p)
                accept("专业", s, spec.contains("明确要求实施") && spec.contains("可行性"))
            }
            for action in ["买一台电脑", "做个 PPT", "计划一次旅行"] {
                let s = action + "，关于" + t
                let qs = Question.ask(s), deep = Question.ask(s, deep: true)
                accept(
                    "访谈", s,
                    !qs.isEmpty && qs.count <= 3 && deep.count > qs.count
                        && Set(deep.map(\.title)).count == deep.count)
            }
        }
        let count = totals.values.reduce(0, +)
        print("V4 分组", totals, "合计", count)
        precondition(count == 340)
        for i in 1...15 {
            let raw = "联系 test\(i)@example.org，手机号 13800000000"
            let e = try Envelope(raw, protect: true)
            let recovered = try e.restore(e.body)
            accept(
                "脱敏", raw,
                !e.body.contains("example.org") && !e.body.contains("1380") && recovered == raw
                    && (try? e.restore(e.body + e.body)) == nil && (try? e.restore("缺失")) == nil)
        }
        var local = ModelService(.custom); local.model = "demo"; local.address = "http://127.0.0.1:11434/v1"
        let plan = try Delivery("请告诉我什么是边缘计算", speed: .quick, style: .smart, service: local, mode: .local)
        let req = try plan.request(UUID(), key: "synthetic")
        accept("本机", "不发送认证头", req.value(forHTTPHeaderField: "Authorization") == nil)
        for endpoint in [
            "http://localhost.other:1234", "http://127.0.0.1.example.org:80", "http://user@127.0.0.1:80",
            "http://127.0.0.1:80?q=1", "http://192.168.1.1:80", "https://example.org",
            "http://[::1]:8000/#key",
        ] {
            local.address = endpoint
            accept(
                "本机", endpoint,
                (try? Delivery("测试", speed: .quick, style: .smart, service: local, mode: .local)) == nil)
        }
        let isolated = try Delivery(
            "请分析优点", history: History(turns: [Turn(user: "秘密历史", assistant: "助手建议")], label: ""),
            speed: .smart, style: .smart, service: .legacy, mode: .isolated, extra: "秘密项目")
        let preview = try isolated.preview()
        accept(
            "隔离", "不携带额外材料",
            !preview.contains("秘密") && !preview.contains("助手建议") && !isolated.guide.preferences)
        accept(
            "隔离", "项目拦截",
            (try? Delivery("有保密料号", speed: .quick, style: .smart, service: .legacy, terms: ["保密料号"])) == nil)
        var calls = 0
        let safety = try await Engine.pipeline("我偏爱红色", style: .smart, history: .empty(""), speed: .smart) {
            p in
            calls += 1; return p == nil ? "必须选择红色" : "KEEP"
        }
        accept("复核", "不将偏好绝对化", calls == 2 && !safety.warnings.isEmpty)
        let missing = ContextRules.prepare(past, draft: "Q1：C，Q200：D", scope: .related, expanded: true)
        accept("指代", "缺少题号不推定", missing.count == 0)
        accept("本机", "快速保留不误判复杂短句", Guidance.local("研究人形机器人") == nil && Guidance.local("谢谢") != nil)
        print("额外检查", totals.values.reduce(0, +) - 340, "失败", failed.count)
        if !failed.isEmpty { for issue in failed.prefix(15) { print("FAIL", issue) }; exit(1) }
    }
}
