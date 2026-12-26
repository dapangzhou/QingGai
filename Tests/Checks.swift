import Foundation
@main enum Test {
    static func main() throws {
        var checks = 0
        func check(_ yes: Bool, _ title: String) {
            if !yes { fatalError(title) }
            print("PASS", title)
            checks += 1
        }
        check(TextPolicy.plain("  \n\u{200b}") == "", "空白及零宽占位")
        check(TextPolicy.sameContent("甲\n\n乙\r\n丙", "甲\n乙\n丙"), "多段比对")
        check(!TextPolicy.sameContent("尺寸1.2", "尺寸1.3"), "变化检测")
        check(TextPolicy.sameContent("展品301 🐳", "展品301 🐳\n"), "中文和表情")
        check((try? TextPolicy.validate(" ")) == nil, "拒绝空原稿")
        check((try? TextPolicy.validate(String(repeating: "甲", count: 16001))) == nil, "过长不提交")
        check(
            (try? TextPolicy.validate("key=" + "oc_sk_" + String(repeating: "x", count: 30))) == nil, "密钥拦截")
        check((try? TextPolicy.validate("abc\u{fffc}")) == nil, "对象拦截")
        check(!TextPolicy.preserveFacts("DEMO42，直径 2.25mm", "直径 2.25mm"), "料号检查")
        check(!TextPolicy.preserveFacts("DEMO42，直径 2.25mm", "DEMO42，直径 2.5mm"), "尺寸检查")
        check(TextPolicy.preserveFacts("DEMO42，直径 2.25mm", "请核对 DEMO42，直径 2.25mm。"), "完整尺寸与料号")
        for s in Style.allCases {
            let sid = UUID()
            let r = try Engine.request("写个测试", style: s, key: "dummy", id: sid)
            let object = try JSONSerialization.jsonObject(with: r.httpBody!) as! [String: Any]
            let messages = object["messages"] as! [[String: String]]
            check(
                r.url?.absoluteString == "https://opencode.ai/inference/go/openai/v1/chat/completions"
                    && (object["model"] as? String) == "deepseek-v4.1-flash" && messages.count == 2
                    && messages[1]["content"] == "写个测试" && messages[0]["content"]!.contains(s.instruction)
                    && r.value(forHTTPHeaderField: "x-opencode-session") == sid.uuidString.lowercased()
                    && !String(decoding: r.httpBody!, as: UTF8.self).contains("dummy"), s.name + " 路由、隔离与请求头")
        }
        let example =
            #"{"model":"deepseek-v4.1-flash","choices":[{"message":{"content":"改写样本","reasoning_content":"should not appear"},"finish_reason":"stop"}]}"#
        check(try Engine.decode(Data(example.utf8), 200) == "改写样本", "只提取正文")
        let trunc = example.replacingOccurrences(of: "stop", with: "length")
        check((try? Engine.decode(Data(trunc.utf8), 200)) == nil, "拒绝截断结果")
        for code in [301, 400, 401, 402, 403, 429, 500, 503] {
            check((try? Engine.decode(Data(example.utf8), code)) == nil, "无备用调用 HTTP \(code)")
        }
        check((try? Engine.decode(Data(), 200)) == nil, "拦截异常返回")
        print("PASS \(checks) checks")
    }
}
