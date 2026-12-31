import Foundation

enum ModelAPI {
    static func request(
        _ service: ModelService, key: String, id: UUID, system: String, input: String, limit: Int
    ) throws -> URLRequest {
        try service.validate()
        var req = URLRequest(
            url: try service.endpoint(), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 42)
        req.httpMethod = "POST"
        req.setValue("QingGai-Mac/4.0", forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let provider = service.provider
        if provider.format == .messages {
            req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        }
        if !service.local {
            if provider.format == .messages {
                req.setValue(key, forHTTPHeaderField: "x-api-key")
            } else if provider == .azure {
                req.setValue(key, forHTTPHeaderField: "api-key")
            } else {
                req.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
            }
        }
        var body: [String: Any] = ["model": service.model, "stream": false]
        let user = ["role": "user", "content": input]
        let conversation = [["role": "system", "content": system], user]
        switch provider.format {
        case .chat:
            body["messages"] = conversation
            body[provider == .openai || provider == .azure ? "max_completion_tokens" : "max_tokens"] = limit
            if provider == .go {
                req.setValue(id.uuidString.lowercased(), forHTTPHeaderField: "x-opencode-session")
                body["reasoning_effort"] = "low"
            }
        case .messages:
            body["system"] = system
            body["messages"] = [user]
            body["max_tokens"] = limit
            if (provider == .minimax || provider == .minimaxGlobal) && service.model.hasPrefix("MiniMax-M4") {
                body["output_config"] = ["effort": "low"]
            }
        case .converse:
            body = [
                "system": [["text": system]], "messages": [["role": "user", "content": [["text": input]]]],
                "inferenceConfig": ["maxTokens": limit],
            ]
        case .responses:
            body["input"] = conversation
            body["store"] = false
            body["max_output_tokens"] = limit
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return req
    }

    static func firstChoice(_ item: [String: Any]) -> Bool {
        item["index"] == nil || item["index"] as? Int == 0
    }

    static func textOnly(_ message: [String: Any]) -> Bool {
        func absent(_ key: String) -> Bool { message[key] == nil || message[key] is NSNull }
        return absent("refusal") && absent("tool_calls") && absent("function_call")
            && (absent("role") || message["role"] as? String == "assistant")
            && (absent("content") || message["content"] is String)
    }

    static func content(_ data: Data, _ status: Int, service: ModelService) throws -> String {
        let vendor = service.provider.preset.title
        switch status {
        case 200: break
        case 300...399: throw Problem("接口发生重定向，已停止。请检查接口地址")
        case 400, 404, 422: throw Problem("\(vendor) 请求失败（\(status)），请核对接口、模型 ID 与参数")
        case 401: throw Problem("\(vendor) 密钥无效，请在模型服务中更换")
        case 402: throw Problem("\(vendor) 额度不足，请检查账户")
        case 403: throw Problem("\(vendor) 拒绝请求，请检查模型权限和地区设置")
        case 429: throw Problem("\(vendor) 额度或频率受限，请检查用量")
        case 500...599: throw Problem("\(vendor) 暂时不可用，请稍后重试")
        default: throw Problem("\(vendor) 返回 HTTP \(status)，原稿已保留")
        }
        typealias Object = [String: Any]
        let invalid = Problem("返回格式异常，请检查接口协议和模型 ID")
        let partial = Problem("模型输出不完整，已保留原稿")
        guard let json = try? JSONSerialization.jsonObject(with: data) as? Object,
            json["error"] == nil || json["error"] is NSNull
        else { throw invalid }
        switch service.provider.format {
        case .chat:
            guard let choices = json["choices"] as? [Object], choices.count == 1,
                let item = choices.first, firstChoice(item), let msg = item["message"] as? Object,
                let raw = msg["content"] as? String
            else { throw invalid }
            guard item["finish_reason"] as? String == "stop",
                textOnly(msg)
            else { throw partial }
            // Other providers may resolve aliases to snapshots or deployment names.
            if service.provider == .go && (json["model"] as? String)?.hasPrefix(service.model) != true {
                throw Problem("返回模型不匹配，原稿已保留")
            }
            return raw
        case .messages:
            guard json["stop_reason"] as? String == "end_turn" else { throw partial }
            guard let blocks = json["content"] as? [Object] else { throw invalid }
            return try text(blocks, type: "text", ignoring: ["thinking", "redacted_thinking"])
        case .converse:
            guard json["stopReason"] as? String == "end_turn" else { throw partial }
            guard let output = json["output"] as? Object, let message = output["message"] as? Object,
                message["role"] as? String == "assistant", let blocks = message["content"] as? [Object]
            else { throw invalid }
            return try blocks.compactMap { block -> String? in
                if block["reasoningContent"] != nil { return nil }
                guard let value = block["text"] as? String else { throw invalid }
                return value
            }.joined(separator: "\n")
        case .responses:
            guard json["status"] as? String == "completed", let output = json["output"] as? [Object] else {
                throw partial
            }
            let items = output.filter { $0["type"] as? String != "reasoning" }
            guard items.count == 1, let message = items.first, message["type"] as? String == "message",
                message["role"] as? String == "assistant", message["status"] as? String == "completed",
                let blocks = message["content"] as? [Object]
            else { throw invalid }
            return try text(blocks, type: "output_text", ignoring: [])
        }
    }

    private static func text(_ blocks: [[String: Any]], type: String, ignoring: Set<String>) throws -> String
    {
        var result = [String]()
        for block in blocks {
            let kind = block["type"] as? String ?? ""
            if ignoring.contains(kind) { continue }
            guard kind == type, let value = block["text"] as? String else {
                throw Problem("服务未返回纯文本，原稿已保留")
            }
            result.append(value)
        }
        guard !result.isEmpty else { throw Problem("服务未返回正文") }
        return result.joined(separator: "\n")
    }

    // Keep the probe separate from the editor so no local preferences or chat history are included.
    static func probeRequest(_ service: ModelService, key: String) throws -> URLRequest {
        try request(service, key: key, id: UUID(), system: "Reply with OK.", input: "Ping", limit: 512)
    }
    static func probe(_ service: ModelService, key: String) async throws {
        #if QINGGAI_TEST
            throw Problem("离线测试禁止发起模型请求")
        #else
            guard PrivacyLevel.current != .local || service.local else { throw Problem("仅本机模式禁止远程测试") }
            try SerialPermit.shared.take()
            defer { SerialPermit.shared.release() }
            try Ledger.accept()
            let req = try probeRequest(service, key: key)
            do {
                var usage: [String: Any]?
                defer { Ledger.add(service, usage) }
                let (data, response) = try await V4Transport.receive(req, service: service, partial: nil)
                usage =
                    ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["usage"]
                    as? [String: Any]
                let raw = try content(data, (response as? HTTPURLResponse)?.statusCode ?? 0, service: service)
                guard !TextPolicy.plain(raw).isEmpty, !raw.contains("<think>") else {
                    throw Problem("未收到可用正文")
                }
            } catch is URLError { throw Problem("无法连接，请检查接口地址和网络") }
        #endif
    }
}
