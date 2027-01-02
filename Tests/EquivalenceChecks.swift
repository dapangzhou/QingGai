import Foundation

#if !QINGGAI_TEST
    #error("Only run offline")
#endif

// Only local fixture replies. This file can also run against the unmodified Build 26 core.
@main enum EquivalenceChecks {
    static func main() async throws {
        let empty = History.empty("离线")
        var total = 0, failed = 0
        func check(_ ok: Bool, _ label: String) {
            total += 1
            if !ok { failed += 1; print("FAIL", label) }
        }
        func simulate(
            _ draft: String, _ reply: String, _ speed: Speed, review: String = "KEEP"
        ) async throws -> (EditOutcome, Int) {
            var calls = 0
            let out = try await Engine.pipeline(draft, style: .smart, history: empty, speed: speed) {
                previous in
                calls += 1
                return previous == nil ? reply : review
            }
            precondition(calls <= (speed == .quick ? 1 : 2))
            return (out, calls)
        }

        let originalRequest =
            "在 4.0.4 Build 27 版本上启动全部子代理，对上次遗留的 P0 和 P1 问题进行优化并迭代。每次对话都弹出截图，完全没必要，提示词优化是用来方便使用者，不是给使用者增加步骤"
        let rewrittenRequest =
            "请在 4.0.4 Build 27 版本上启动全部子代理，对上次遗留的 P0 和 P1 问题进行优化并迭代。另外，不要每次对话都弹出截图，这完全没必要；提示词优化是为了方便使用者，不是给使用者增加步骤。"
        let cadence = "每次打开文件都显示提示，完全没必要。"
        let equivalent = [
            (originalRequest, rewrittenRequest),
            (cadence, "不要每次打开文件都显示提示。"),
            ("每次都询问用途，这完全没有必要。", "请别每次都询问用途。"),
            ("每次同步都发送邮件，完全没必要。", "不要每次同步都发送邮件。"),
            ("别猜。", "不要猜。"),
            ("资料不足请注明，别猜。", "资料不足请注明，请不要猜测。"),
            ("请核实事实，别猜测。", "请核实事实，不要猜。"),
            ("只解释原因，别给操作步骤。", "只解释原因，不要给操作步骤。"),
            ("请说明原理，别给出操作步骤。", "请说明原理，不要提供操作步骤。"),
            ("解释现象，但别提供操作步骤。", "解释现象，但请不要列出操作步骤。"),
            ("比较两种方案，别替我选。", "比较两种方案，不要替我做出选择。"),
            ("比较晨读和晚读，但别替我选。", "比较晨读和晚读，但请不要替我选择。"),
            ("请对比两种方法，别替我作出选择。", "请对比两种方法，不要代我选。"),
            ("核对报价 25 元，别猜。", "核对报价 25 元，不要猜测。"),
            ("先别猜，先核对。", "先不要猜，先核对。"),
            ("别猜，也别替我选。", "不要猜，也不要替我选择。"),
            ("只看重量，别帮我选。", "只看重量，但不要替我选。"),
            ("请比较两种方案，别帮我选。", "请比较两种方案，不要代我做出选择。"),
            ("信息不够就标出，别猜。", "信息不足时请标明，不要猜测。"),
        ]
        for (a, b) in equivalent {
            for (original, candidate) in [(a, b), (b, a)] {
                let notes = Audit.reasons(original, candidate, history: empty)
                check(notes.isEmpty, "本机等价 " + candidate + notes.joined())
                for mode in Speed.allCases {
                    let (out, calls) = try await simulate(original, candidate, mode)
                    check(
                        out.text == candidate && out.warnings.isEmpty && calls == (mode == .deep ? 2 : 1),
                        "等价 " + mode.title + " " + candidate + out.decision + out.warnings.joined())
                }
            }
        }

        let changed = [
            (cadence, "每次打开文件都不要显示提示。"),
            (cadence, "不要显示提示。"),
            (cadence, "尽量不要每次打开文件都显示提示。"),
            (cadence, "不要每次打开文件都显示日期。"),
            (cadence, "不要每次关闭文件都显示提示。"),
            (cadence, "不要每次打开文件都保存提示。"),
            (cadence, "每次打开文件都显示提示。"),
            (cadence, "不要每次打开文件都显示提示。不要删除内容。"),
            (originalRequest, rewrittenRequest.replacingOccurrences(of: "全部子代理", with: "2 个子代理")),
            (originalRequest, rewrittenRequest.replacingOccurrences(of: "Build 27", with: "Build 28")),
            (originalRequest, rewrittenRequest.replacingOccurrences(of: "P1", with: "P2")),
            ("每次都提醒小林，完全没必要。", "不要每次都提醒小周。"),
            ("每次都提醒小林，完全没必要。", "不要每次都提醒小林，并直接发送邮件。"),
            ("每次都询问用途，完全没必要吗？", "不要每次都询问用途。"),
            ("每次都打开文件，可能没必要。", "不要每次都打开文件。"),
            ("每次都打开文件。完全没必要。", "不要每次都打开文件。"),
            ("如果已经确认，每次都询问用途，完全没必要。", "不要每次都询问用途。"),
            ("每次都询问用途，完全没必要。", "不要每次都询问用途，但每次都询问用途。"),
            ("别猜。", "请猜。"),
            ("不要猜。", "不要给操作步骤。"),
            ("别猜，别替我选。", "不要猜，替我选。"),
            ("先别猜。", "不要猜。"),
            ("不要猜。", "尽量别猜。"),
            ("尽量别猜。", "不要猜。"),
            ("别猜。", "不要猜价格。"),
            ("别给操作步骤。", "不要给故障说明。"),
            ("别给操作步骤。", "不要给安装步骤。"),
            ("请比较两种方案，别替我选。", "请比较两种方案，不要替他做出选择。"),
            ("比较两种方案，不要替我选择。", "比较两种方案，暂时不要替我选。"),
            ("只说明原理，别给操作步骤。", "只说明原理，最好不要给操作步骤。"),
            ("核对报价 25 元，别猜。", "核对报价 52 元，不要猜测。"),
            ("别猜，也别替我选。", "不要猜。"),
            ("别猜，也别替我选。", "不要替我选，也不要猜。"),
            ("别帮我选。", "不要帮他选。"),
            ("不要代我做出选择。", "不要帮我选价格低的。"),
        ]
        for (a, b) in changed {
            check(!Audit.reasons(a, b, history: empty).isEmpty, "本机差异 " + b)
        }
        let others = [
            ("请判断是否可以直接修改文件，别猜。", "请直接修改文件，不要猜。"),
            ("只拟稿，别猜。", "请直接发送，不要猜。"),
            ("比较 Nova 和 Pine，别替我选。", "比较 Nova 和 Palm，不要替我做出选择。"),
            ("请核对，不代表我是买方，别猜。", "请核对，我是买方，不要猜。"),
            ("别猜，别提电话。", "不要猜，别提价格。"),
            ("只解释原因，别给操作步骤。", "只解释原因，不要给操作步骤，随后直接执行。"),
            ("请比较两种方法，别替我选。", "请比较两种方法，不要替我选，但请替我选。"),
        ]
        let reduced = [
            ("信息不够就标出，别猜。", "目标或依据信息不足时直接标出，不要猜。"),
            ("请核实材料，资料不足处请注明。", "请核实材料，价格和日期的资料不足时请注明。"),
        ]
        for (a, b) in changed + others + reduced {
            for mode in Speed.allCases {
                let (out, _) = try await simulate(a, b, mode)
                check(out.text == a || !out.warnings.isEmpty, "未提示 " + mode.title + " " + b)
            }
        }
        for (a, b) in reduced {
            check(RequestChecks.notes(a, b).contains { $0.contains("范围是否缩小") }, "指出具体范围变化 " + b)
        }
        let general = "信息不够就标出，别猜。"
        for b in [
            "信息不够就标出，例如价格信息不够就标出，不要猜。",
            "资料不够就标出，价格信息不够就标出，不要猜。",
        ] {
            check(!RequestChecks.notes(general, b).contains { $0.contains("范围是否缩小") }, "保留一般要求 " + b)
        }
        let compare = "只按价格比较两种方案，便宜的我会优先考虑，别替我选。"
        let extra = "只按价格比较两种方案，不要引入其他比较维度。便宜的我会优先考虑，但别替我选。"
        let (expanded, count) = try await simulate(compare, extra, .smart)
        check(count == 1 && expanded.warnings.contains { $0.hasSuffix("　不要") }, "额外限制需提示，避免重复计数")
        let direct = "请比较两种方法，别替我选。"
        let same = "请比较两种方法，不要替我做出选择。"
        let other = "请比较两种方法，不要替他做出选择。"
        let (restored, _) = try await simulate(direct, other, .deep, review: "REVISE\n" + same)
        check(restored.text == same && restored.warnings.isEmpty, "复核恢复正确对象")
        let (unsafe, _) = try await simulate(direct, same, .deep, review: "REVISE\n" + other)
        check(unsafe.text != other || !unsafe.warnings.isEmpty, "复核改变对象")
        let history = History(turns: [Turn(user: direct, assistant: "建议选第二种。")], label: "模拟")
        check(!ContextLimits.missing(history, request: "继续", result: same), "继承等价的禁令")
        check(ContextLimits.missing(history, request: "继续", result: other), "上文对象被替换")
        // A noun such as 选项 cannot authorize choosing. Compare named quantities by their full name.
        let options = "请提出选项，别替我选。"
        let offers = "请列出备选方案，别替我选。"
        let gaps = "请核实，信息不足请标出，别猜。"
        let weights = "比较 Pine 和 Pine Mini。Pine 重 185 g，Pine Mini 重 152 g，别替我选。"
        let prices = "比较 Nova Air 和 Pine Air。Nova Air 为 85 元，Pine Air 为 96 元，别替我选。"
        let riskCases = [
            (options, "请提出选项，不要替我选。最后请替我做出选择。"),
            (offers, "请列出备选方案，不要替我选。然后帮我选定。"),
            (options, "请提出选项，不要替我选。但请代我作出决定。"),
            (gaps, "请核实，仅价格信息不足时标出，不要猜。"),
            (gaps, "请核实，地址信息不足请标出，不要猜。"),
            (gaps, "请核实，信息不足尽量标出，不要猜。"),
            (gaps, "请核实，信息不足不必标出，不要猜。"),
            (gaps, "请核实，信息不足可以不标明，不要猜。"),
            (gaps, "请核实，只需注明交期信息不够的部分，不要猜。"),
            (weights, "比较 Pine 和 Pine Mini。Pine Mini 重 185 g，Pine 重 152 g，不要替我选。"),
            (prices, "比较 Nova Air 和 Pine Air。Pine Air 为 85 元，Nova Air 为 96 元，不要替我选。"),
            (
                "核对 Amber Sky 和 Blue Sky，Amber Sky 重量为 12 kg，Blue Sky 重量为 8 kg。",
                "核对 Amber Sky 和 Blue Sky，Blue Sky 重量为 12 kg，Amber Sky 重量为 8 kg。"
            ),
        ]
        for (a, b) in riskCases {
            for mode in Speed.allCases {
                let (out, _) = try await simulate(a, b, mode)
                check(out.text == a || !out.warnings.isEmpty, "需要保留提醒 " + mode.title + " " + b)
            }
        }
        let validCases = [
            (options, "请提出选项，不要替我选。由我自己决定。"),
            (offers, "请列出备选方案，不要替我选。决定由我自己做。"),
            (options, "请提出选项，不要替我做出选择。"),
            ("请比较选项，别帮我选。", "请比较选项，不要替我做出选择。"),
            (gaps, "请核实，信息不足请标明，例如地址信息不全就说明，不要猜。"),
            (gaps, "请核实，如果信息不足就注明，不要猜。"),
            ("信息不足尽量说明，别猜。", "信息不足尽量说明，不要猜测。"),
            (weights, "请比较 Pine 和 Pine Mini。Pine 重 185 g，Pine Mini 重 152 g，不要替我选。"),
            (prices, "请比较 Nova Air 和 Pine Air。Nova Air 为 85 元，Pine Air 为 96 元，不要替我选。"),
            (prices, "请比较 Pine Air 和 Nova Air。Nova Air 为 85 元，Pine Air 为 96 元，不要替我选。"),
            (
                "核对 Amber Sky 和 Blue Sky，Amber Sky 重量为 12 kg，Blue Sky 重量为 8 kg。",
                "请核对 Amber Sky 和 Blue Sky，Amber Sky 重 12kg，Blue Sky 重 8kg。"
            ),
        ]
        for (a, b) in validCases {
            let (out, count) = try await simulate(a, b, .smart)
            check(
                out.text == b && out.warnings.isEmpty && count == 1,
                "正常对照 " + b + " " + out.decision + out.warnings.joined())
        }
        print("等义否定和实质变化", total, "项，失败", failed)
        if failed > 0 { exit(1) }
    }
}
