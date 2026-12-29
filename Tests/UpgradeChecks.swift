import Foundation

@main enum UpgradeTests {
    static func main() throws {
        var n = 0
        func test(_ value: Bool, _ label: String) {
            if !value { print("FAIL", label); exit(1) }
            n += 1; print("PASS", label)
        }
        for (a, b) in [
            ("价格18", "价格180"), ("报价18万", "报价180万"), ("不含税", "含税"), ("价格含税", "价格不含税"), ("45天", "45个工作日"),
            ("±0.02mm", "±0.2mm"), ("PA66+GF30", "PA6+GF30"), ("税率13%", "税率13‰"), ("人民币18万元", "18万美元"),
            ("周三前", "周四前"), ("2027-03-15", "2027-05-15"), ("10套", "10件"), ("Rev.B", "Rev.C"), ("C版", "D版"),
            ("DEMO42", "DEMO42A"), ("不允许分包", "允许分包"), ("图纸 /tmp/a.stp", "图纸 /tmp/b.stp"),
            ("报价18万", "报价18万，交期40天"), ("设备18万，配件5万", "设备5万，配件18万"),
        ] {
            test(!TextPolicy.preserveFacts(a, b), "拦截 " + a + " → " + b)
        }
        test(TextPolicy.preserveFacts("DEMO42，18 万元，不含税，45 天", "请核对 DEMO42，18万元，不含税，45天。"), "允许等值空格")
        for d in ["含税吗？", "成本还能降多少？", "把价格降到15万"] { test(ContextRules.followUp(d), "追问 " + d) }
        for d in [
            "做一份春节放假通知", "翻译成英文：明天上午九点开会", "帮我润色：继续做吧", "对比跑步和游泳", "详细解释日全食的原理", "如何让孩子学会自己整理书包？",
            "讲一个有趣的睡前故事", "请帮我规划一次周末旅行",
        ] { test(!ContextRules.followUp(d), "独立 " + d) }
        for d in ["把它改成诗", "继续讲刚才的故事", "你更推荐哪一个？", "比较上面两个方案", "翻译成英文"] {
            test(ContextRules.followUp(d), "通用追问 " + d)
        }
        let neutral = Plan.build("怎么让阳台上的薄荷长得更好", style: .smart, speed: .smart)
        test(
            neutral.profile.isEmpty && !neutral.instructions.contains("工程")
                && !neutral.instructions.contains("办公"), "默认无职业资料或场景预设")
        test(Profile.allCases.allSatisfy { $0.preset.isEmpty }, "所有表达偏好初始留空")
        let old = Turn(user: "DEMO42 设备报价18万", assistant: "假设交期30天")
        test(
            ContextRules.prepare([old, Turn(user: "", assistant: "")], draft: "继续", scope: .related).count
                == 0, "最近一轮被过滤时不引用更早的无关内容")
        let fix = Turn(user: "更正，报价改为15万", assistant: "收到")
        let other = Turn(user: "DEMO51 交期35天", assistant: "好")
        let h = ContextRules.prepare([old, fix, other], draft: "DEMO42 还有降价空间吗？", scope: .related)
        test(h.turns == [old, fix], "纠正绑定原始项目，拒绝其他编号")
        test(Audit.reasons("还有降价空间吗", "请核对 DEMO42 设备15万的降价空间", history: h).isEmpty, "允许用户明确确认价格")
        test(!Audit.reasons("还有降价空间吗", "报价18万", history: h).isEmpty, "过期价格不能自动回填")
        test(!Audit.reasons("还有降价空间吗", "交期30天", history: h).isEmpty, "助手假设不是事实")
        test(ContextRules.prepare([old, other], draft: "DEMO77 怎么办", scope: .related).count == 0, "陌生编号不带上文")
        let middle = String(repeating: "背景", count: 2500) + "更正，改为15万" + String(repeating: "说明", count: 2500)
        let snippet = ContextRules.clip(middle, 500)
        test(snippet.contains("改为15万") && snippet.count <= 500, "保留长文中部的更正")
        let many = Array(repeating: Turn(user: "DEMO42 " + middle, assistant: middle), count: 23)
        let large = ContextRules.prepare(many, draft: "再分析 DEMO42", scope: .related, budget: 12000)
        test(large.chars <= 12000 && large.count == 5 && large.chars > 5000, "复杂问题上限")
        test(
            ContextRules.prepare(
                [old] + Array(repeating: other, count: 20), draft: "再分析 DEMO42", scope: .related
            ).count == 0, "最多检索 20 轮")
        test(Privacy.restricted("必须保密项a", terms: ["保密项A"]), "敏感词不分大小写")
        let d = "为什么这种方法肯定更快30%？"
        let plan = Plan.build(d, style: .smart, speed: .smart)
        test(
            plan.complex && plan.analysis && plan.style == .explain && plan.instructions.contains("待验证"),
            "分析不预设结论")
        test(!Plan.build("以失败为前提，创作小说", style: .smart, speed: .deep).analysis, "保留创作立场")
        test(Profile.selected(.creative, analysis: false) == [.general, .creative], "按表达意图选择偏好")
        for (s, k) in [
            ("帮我写一首诗", Style.creative), ("比较两种方法", .compare), ("整理成清单", .organize), ("解释月食", .explain),
            ("翻译这句话", .concise),
        ] {
            test(Style.detect(s) == k, "识别 " + k.name)
        }
        let r = try Engine.request(
            d, style: .smart, key: "test", id: UUID(), history: h, speed: .deep, review: "示例候选")
        test(String(decoding: r.httpBody!, as: UTF8.self).contains("candidate"), "深度复核传递候选")
        test(
            (try? Engine.request(d, style: .smart, key: "test", id: UUID(), review: "示例候选")) != nil,
            "智能模式允许按风险复核")
        test(
            (try? Engine.request(d, style: .smart, key: "test", id: UUID(), speed: .quick, review: "示例候选"))
                == nil, "极速禁止复核")
        var v = Versions(); let now = Date()
        for i in 0..<8 { v.add(Revision(before: "\(i)", after: "a", at: now, style: .smart, speed: .quick)) }
        test(v.items.count == 5 && v.items.first?.before == "7", "保存五个版本")
        v.trim(now.addingTimeInterval(600)); test(v.items.isEmpty, "十分钟后清空")
        print("PASS", n, "upgrade checks")
    }
}
