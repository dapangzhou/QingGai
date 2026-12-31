import Foundation

@main enum ServiceChecks {
    static func main() throws {
        var checks = 0
        func check(_ pass: Bool, _ name: String) {
            guard pass else { fatalError(name) }
            checks += 1
        }
        let domain = "local.qinggai.services.\(UUID())"
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        var list = ServiceList.load(defaults)
        check(list.current == .legacy, "旧版配置")
        check(try ModelService.legacy.account() == "opencode-go", "保留旧钥匙串账户")
        let token = "synthetic.key_123+456/789="
        check(try Vault.validated(" \(token) ", for: .glm) == token, "不同格式 Key")
        check((try? Vault.validated("abc\r\nheader", for: .gemini)) == nil, "拒绝多行")
        check((try? Vault.validated(token, for: .go)) == nil, "仅 Go 限制前缀")
        let chat =
            #"{"model":"deepseek-v4.1-flash","choices":[{"message":{"content":"正文","reasoning_content":"隐藏"},"finish_reason":"stop"}]}"#
        let messages =
            #"{"stop_reason":"end_turn","content":[{"type":"thinking","thinking":"隐藏"},{"type":"text","text":"正文"}]}"#
        let responses =
            #"{"status":"completed","error":null,"output":[{"type":"reasoning"},{"type":"message","role":"assistant","status":"completed","content":[{"type":"output_text","text":"正文"}]}]}"#
        let converse =
            #"{"stopReason":"end_turn","output":{"message":{"role":"assistant","content":[{"reasoningContent":{}},{"text":"正文"}]}}}"#
        let standard = #"{"message":{"content":"正文"},"finish_reason":"stop"}"#
        let invalid = [
            standard + "," + standard,
            standard.replacingOccurrences(of: #""正文""#, with: #""正文","tool_calls":[{}]"#),
            standard.replacingOccurrences(of: #""正文""#, with: #""正文","function_call":{}"#),
            standard.replacingOccurrences(of: #""正文""#, with: #""正文","role":"user""#),
            standard.replacingOccurrences(of: #""message""#, with: #""index":1,"message""#),
        ]
        for item in invalid {
            let data = Data("{\"choices\":[\(item)]}".utf8)
            check((try? Engine.decode(data, 200, service: .init(.custom))) == nil, "拒收歧义或工具响应")
        }
        let nullable = #"{"choices":[{"index":0,"message":{"role":"assistant","content":"正文","function_call":null,"tool_calls":null},"finish_reason":"stop"}]}"#
        check(try Engine.decode(Data(nullable.utf8), 200, service: .init(.custom)) == "正文", "兼容空工具字段")
        var accounts = Set<String>()
        for p in Provider.allCases {
            var item = ModelService(p)
            if p.customURL { item.address = "https://example.org/v1/"; item.model = "test-model" }
            if p == .azure { item.address = "demo"; item.model = "deployment" }
            if p == .qwenGlobal { item.address = "llm-demo" }
            if p == .cloudflare { item.address = String(repeating: "a", count: 32) }
            try item.validate()
            check(try accounts.insert(item.account()).inserted, "账户隔离")
            let req = try Engine.request("改写样本", style: .smart, key: token, id: UUID(), service: item)
            let url = req.url!.absoluteString
            check(url.hasPrefix("https://") && url.hasSuffix(p.suffix), "请求地址")
            let data = req.httpBody!
            let raw = String(decoding: data, as: UTF8.self)
            let json = try JSONSerialization.jsonObject(with: data) as! [String: Any]
            check(raw.contains("改写样本") && !raw.contains(token) && !url.contains(token), "密钥隔离")
            check((req.value(forHTTPHeaderField: "x-opencode-session") != nil) == (p == .go), "Go 专属头")
            check((json["reasoning_effort"] != nil) == (p == .go), "Go 专属字段")
            let bearer = req.value(forHTTPHeaderField: "Authorization")
            if p.format == .messages {
                check(req.value(forHTTPHeaderField: "x-api-key") == token && bearer == nil, "Messages 密钥")
                check(req.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01", "协议版本")
            } else if p == .azure {
                check(req.value(forHTTPHeaderField: "api-key") == token && bearer == nil, "Azure 密钥")
            } else {
                check(bearer == "Bearer " + token, "Bearer")
            }
            if p != .bedrock { check(json["model"] as? String == item.model, "请求模型") }
            let example: String
            switch p.format {
            case .chat:
                check((json["messages"] as? [[String: String]])?.count == 2, "聊天协议")
                check((json["max_completion_tokens"] != nil) == (p == .openai || p == .azure), "长度字段")
                example = chat
            case .messages:
                check(
                    json["system"] != nil && (json["messages"] as? [[String: String]])?.count == 1,
                    "Messages 协议")
                example = messages
            case .responses:
                check(
                    json["store"] as? Bool == false && json["input"] != nil && json["messages"] == nil,
                    "Responses 协议")
                example = responses
            case .converse:
                check(
                    url.contains(item.model) && json["inferenceConfig"] != nil && json["model"] == nil,
                    "Converse 协议")
                example = converse
            }
            let payload = Data(example.utf8)
            check(try Engine.decode(payload, 200, service: item) == "正文", "丢弃推理内容")
            let incomplete = example.replacingOccurrences(of: "end_turn", with: "max_tokens")
                .replacingOccurrences(of: "completed", with: "incomplete")
                .replacingOccurrences(of: #""stop""#, with: #""length""#)
            check((try? Engine.decode(Data(incomplete.utf8), 200, service: item)) == nil, "拒绝截断")
            check((try? Engine.decode(payload, 401, service: item)) == nil, "密钥无效")
            let probe = try ModelAPI.probeRequest(item, key: token)
            let probeBody = String(decoding: probe.httpBody!, as: UTF8.self)
            check(
                probeBody.contains("Ping") && !probeBody.contains("改写样本") && !probeBody.contains("编辑材料"),
                "独立连接测试")
            if p.customURL {
                let original = try item.account()
                item.address = url
                check(try item.endpoint().absoluteString == url, "不重复拼接路径")
                item.address = "https://another.example.org/v1"
                check(try item.account() != original, "禁止复用原站 Key")
            }
            print("PASS", p.preset.title)
        }
        var custom = ModelService(.custom)
        custom.model = "test-model"
        for bad in [
            "http://example.org", "https://user:pw@example.org", "https://example.org?key=x",
            "https://example.org/#key", "https://example.org/../path", "https://example.org:90000/v1", "",
        ] {
            custom.address = bad
            check((try? custom.validate()) == nil, "拒绝危险地址")
        }
        let first = ModelService(.deepseek)
        var second = ModelService(.deepseek)
        second.name += " 2"
        check(try first.account() != second.account(), "同平台不同密钥")
        try list.put(first, activate: true)
        try list.put(second, activate: false)
        try list.save(defaults)
        list = ServiceList.load(defaults)
        check(list.current == first && list.profiles.count == 3, "保存与重启")
        try list.put(second, activate: true)
        check(list.current == second && list.profiles.count == 3, "切换")
        list.remove(second.id)
        try list.save(defaults)
        check(ServiceList.load(defaults).current == nil, "删除不自动转发")
        defaults.set(Data(), forKey: ServiceList.key)
        check(ServiceList.load(defaults).current == nil, "损坏时不自动转发")
        print("PASS \(checks) service checks, \(Provider.allCases.count) routes")
    }
}
