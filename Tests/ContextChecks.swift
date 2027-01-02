import Foundation
struct F {
    let role: String, css: [String], value: String, child: [F]
    init(_ classes: String, _ children: [F] = [], role: String = "AXGroup", value: String = "") {
        self.role = role; css = classes.split(separator: " ").map(String.init); self.value = value;
        self.child = children
    }
    static func txt(_ s: String) -> Self { F("", role: "AXStaticText", value: s) }
    static func user(_ s: String) -> Self {
        F(
            "group/user-message flex items-end",
            [F("bubble-vBnidZ", [.txt(s)]), F("", [.txt("复制消息")], role: "AXButton")])
    }
    static func answer(_ s: String) -> Self {
        F("MarkdownRoot-rZKhxa", [F("", [.txt(s)]), F("", [.txt("点赞")], role: "AXButton")])
    }
}
@main struct Tests {
    static func main() throws {
        var n = 0
        func check(_ pass: Bool, _ title: String) {
            if !pass { print("FAIL", title); exit(1) }
            n += 1; print("PASS", title)
        }
        let d = "再深入分析一下上面那套设备的降价空间"
        let follow = [
            "继续", "为什么？", "翻译成英文", "按照刚才的方案继续优化", "这个地方再详细一点", "换个角度分析", "再帮我做一个版本", "把上面的内容整理成 PPT",
            "你觉得哪个方案更好", "Make it shorter", d, "再帮我深入分析一下，看看还有多少降价空间。",
        ]
        for s in follow { check(ContextRules.followUp(s), "追问 " + s) }
        for s in ["新话题，继续讨论运输", "不要结合上面的内容，分析原材料", "解释一下三角函数的基本概念", "帮我写一封春节放假通知"] {
            check(!ContextRules.followUp(s), "独立问题 " + s)
        }
        let options = HistoryOptions(enabled: true, automatic: true, scope: .five)
        check(options.reason(draft: d, skip: true) != nil, "Shift 仅当前草稿")
        check(
            HistoryOptions(enabled: false, automatic: false, scope: .one).reason(draft: d, skip: false)
                != nil, "关闭上下文优先")
        check(
            HistoryOptions(enabled: true, automatic: false, scope: .three).reason(draft: "你好", skip: false)
                == nil, "手动固定引用")
        let roots: [F] = [
            .user("选项 A"), .answer("前文"), .user("选项 B"), F("toolCall-small", [.answer("工具输出")]),
            .answer("答一"), .answer("答二"), F("footer-AX", [.user("未发草稿")]),
            F("sidebar-navigation", [.user("隔壁对话")]), F("", [.user("另一界面")], role: "AXWebArea"),
        ]
        func run(_ limit: Int, _ nodes: [F], _ cancel: Bool = false) -> [Turn] {
            var reader = TranscriptReader<F>(
                limit: limit, describe: { ElementInfo(role: $0.role, classes: $0.css, children: $0.child) },
                text: { $0.value }, mayContinue: { !cancel })
            return reader.read(nodes)
        }
        check(run(1, roots) == [Turn(user: "选项 B", assistant: "答一\n\n答二")], "角色、倒序、工具侧边栏隔离、按轮合并")
        check(run(2, roots).first == Turn(user: "选项 A", assistant: "前文"), "按时序返回")
        check(run(5, [.answer("孤立答复"), .txt("忽略")]).isEmpty, "不确定角色不提交")
        check(run(5, roots, true).isEmpty, "取消终止")
        let smart = HistoryOptions(enabled: true, automatic: true, scope: .related)
        func selected(_ count: Int, recent: Bool = false, boundary: Bool = false) -> [Turn] {
            var nodes = [F]()
            for i in 1...count {
                nodes.append(.user(boundary && i == 25 ? "新话题，看看绘画" : "话题\(i)"))
                nodes.append(.answer("Q\(recent && i == count ? 1 : i)：A 文字 B 表格"))
            }
            let draft = "Q1：B"
            let turns = run(Transcript.readLimit(draft, smart), nodes)
            precondition(turns.count == min(60, count))
            return Transcript.select(turns, draft: draft, options: smart).turns
        }
        for count in [20, 21, 45, 60, 61] {
            let rows = selected(count)
            check(count > 60 ? rows.isEmpty : rows.count == 1 && rows.first?.user == "话题1", "指代窗口 \(count)")
        }
        check(selected(45, recent: true).map(\.user) == ["话题45"], "近 20 轮有匹配不扩大")
        check(selected(45, boundary: true).isEmpty, "跨话题不回溯")
        check(
            Transcript.readLimit("请解释月相。", smart) == 20 && Transcript.readLimit("Q1：B", options) == 5,
            "智能与固定窗口")
        let library = (1...12).map { Turn(user: "设备\($0)", assistant: "答\($0)") }
        for s in [Scope.one, .three, .five, .ten] {
            let r = ContextRules.prepare(library, draft: d, scope: s)
            check(
                r.count == s.limit && r.turns.last?.user == "设备12"
                    && r.turns.first?.user == "设备\(13-s.limit)", "轮次 " + s.label)
        }
        let old = Turn(user: "DEMO42 型号设备", assistant: "报价 18 万元")
        let relevant = ContextRules.prepare(
            [old] + Array(library.suffix(9)), draft: "再解释 DEMO42 的报价", scope: .related)
        check(
            relevant.turns.contains(old) && relevant.count <= 5 && !relevant.turns.contains(library.last!),
            "本地选择相关轮次")
        let secret = "oc_" + "sk_" + String(repeating: "D", count: 42)
        let masked = ContextRules.prepare(
            [
                Turn(user: "不要发送 " + secret, assistant: "一并跳过"),
                Turn(user: "联系 test@example.com 和 13800" + "000000", assistant: "收到"),
                Turn(user: "其他内容", assistant: "密码：" + String(repeating: "x", count: 10) + ""),
            ], draft: d, scope: .five)
        check(
            masked.count == 1 && !masked.preview.contains("test@") && !masked.preview.contains("13800")
                && !masked.preview.contains(secret), "跳过含凭据的整轮，打码邮箱手机")
        check(Privacy.secret(String(secret.prefix(7)) + "\n" + String(secret.dropFirst(7))), "分行令牌")
        let long = ContextRules.prepare(
            Array(
                repeating: Turn(
                    user: String(repeating: "用户", count: 1800),
                    assistant: String(repeating: "例子🌍", count: 2400)), count: 10), draft: d, scope: .ten)
        check(
            long.chars <= 5000 && long.count == 10
                && long.turns.allSatisfy { !$0.user.isEmpty && !$0.assistant.isEmpty }, "长内容预算")
        let r = try Engine.request(d, style: .smart, key: "local-test-only", id: UUID(), history: masked)
        let o = try JSONSerialization.jsonObject(with: r.httpBody!) as! [String: Any]
        let m = o["messages"] as! [[String: String]]
        let raw = m[1]["content"]!
        let data = try JSONSerialization.jsonObject(with: Data(raw.utf8)) as! [String: Any]
        check(
            data["current_draft"] as? String == d && (data["earlier_turns"] as? [Any])?.count == 1
                && !raw.contains("一并跳过") && !raw.contains("example.com"), "仅发送净化的两类输入")
        let req = try Engine.request(d, style: .smart, key: "local-test-only", id: UUID())
        check(!String(decoding: req.httpBody!, as: UTF8.self).contains("earlier_turns"), "单稿模式无历史字段")
        check(
            (try? Engine.request(
                d, style: .smart, key: "none", id: UUID(),
                history: History(turns: [Turn(user: secret, assistant: "")], label: ""))) == nil, "发送前二次校验")
        print("PASS", n, "context checks")
    }
}
