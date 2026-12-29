import Foundation
import CryptoKit
import Security

enum Provider: String, Codable, CaseIterable, Sendable {
    case deepseek, glm, minimax, qwen, kimi, doubao, silicon, go
    case openai, openaiResponses, claude, gemini, azure, bedrock, xai, mistral, groq, router
    case minimaxGlobal, zai, qwenGlobal, siliconGlobal, huggingFace, cloudflare
    case together, fireworks, nvidia, cohere, cerebras, perplexity
    case custom, customMessages, customResponses

    enum Format { case chat, messages, responses, converse }
    var format: Format {
        switch self {
        case .claude, .minimax, .minimaxGlobal, .customMessages: return .messages
        case .openaiResponses, .xai, .customResponses: return .responses
        case .bedrock: return .converse
        default: return .chat
        }
    }
    var customURL: Bool { self == .custom || self == .customMessages || self == .customResponses }
    var suffix: String {
        switch format {
        case .chat: return "/chat/completions"
        case .messages: return "/messages"
        case .responses: return "/responses"
        case .converse: return "/converse"
        }
    }

    var extraField: (label: String, prompt: String)? {
        switch self {
        case .azure: return ("资源名", "Azure 资源名")
        case .bedrock: return ("区域", "例如 us-east-1")
        case .cloudflare: return ("账户 ID", "32 位 Cloudflare Account ID")
        case .qwen: return ("工作空间 ID", "可留空使用北京公共地址")
        case .qwenGlobal: return ("工作空间 ID", "百炼新加坡工作空间 ID")
        default: return customURL ? ("接口地址", "https://example.com/v1") : nil
        }
    }
    var preset: (title: String, base: String, model: String) {
        switch self {
        case .go: return ("OpenCode Go", "https://opencode.ai/inference/go/openai/v1", "deepseek-v4.1-flash")
        case .deepseek: return ("DeepSeek", "https://api.deepseek.com", "deepseek-flash")
        case .glm: return ("智谱 GLM", "https://open.bigmodel.cn/api/paas/v4", "glm-4.7-flash")
        case .minimax: return ("MiniMax 国内", "https://api.minimax.cn/anthropic/v1", "MiniMax-M4")
        case .minimaxGlobal: return ("MiniMax 国际", "https://api.minimax.io/anthropic/v1", "MiniMax-M4")
        case .qwen: return ("通义千问 · 百炼北京", "https://dashscope.aliyuncs.com/compatible-mode/v1", "qwen-plus")
        case .kimi: return ("Kimi · 月之暗面", "https://api.moonshot.cn/v1", "kimi-k3.2-flash")
        case .doubao:
            return ("豆包 · 火山方舟", "https://ark.cn-beijing.volces.com/api/v3", "doubao-seed-2-2-turbo-261215")
        case .silicon: return ("硅基流动", "https://api.siliconflow.cn/v1", "Qwen/Qwen3.8-27B")
        case .openai: return ("OpenAI · GPT", "https://api.openai.com/v1", "gpt-4.1-mini")
        case .claude: return ("Anthropic · Claude", "https://api.anthropic.com/v1", "claude-haiku-4-5")
        case .gemini:
            return (
                "Google · Gemini", "https://generativelanguage.googleapis.com/v1beta/openai", "gemini-helium"
            )
        case .azure: return ("Azure OpenAI", "", "")
        case .bedrock: return ("Amazon Bedrock", "", "us.anthropic.claude-sonnet-4-6")
        case .cloudflare: return ("Cloudflare Workers AI", "", "@cf/meta/llama-3.1-8b-instruct")
        case .qwenGlobal: return ("通义千问 · 百炼新加坡", "", "qwen-plus")
        case .siliconGlobal: return ("SiliconFlow 国际", "https://api.siliconflow.com/v1", "Qwen/Qwen3.8-27B")
        case .huggingFace:
            return ("Hugging Face", "https://router.huggingface.co/v1", "deepseek-ai/DeepSeek-V4.1-Flash")
        case .router: return ("OpenRouter", "https://openrouter.ai/api/v1", "openai/gpt-4.1-mini")
        case .custom: return ("自定义 · OpenAI 兼容", "", "")
        case .customMessages: return ("自定义 · Anthropic 兼容", "", "")
        case .openaiResponses: return ("OpenAI · Responses", "https://api.openai.com/v1", "gpt-4.1-mini")
        case .xai: return ("xAI · Grok", "https://api.x.ai/v1", "grok-4.7")
        case .mistral: return ("Mistral AI", "https://api.mistral.ai/v1", "mistral-small-latest")
        case .groq: return ("Groq", "https://api.groq.com/openai/v1", "llama-3.3-70b-versatile")
        case .zai: return ("Z.ai · 智谱国际", "https://api.z.ai/api/paas/v4", "glm-5.4")
        case .together: return ("Together AI", "https://api.together.ai/v1", "MiniMaxAI/MiniMax-M3.1-Flash")
        case .fireworks:
            return (
                "Fireworks AI", "https://api.fireworks.ai/inference/v1",
                "accounts/fireworks/models/glm-5p3-flash"
            )
        case .nvidia:
            return ("NVIDIA NIM", "https://integrate.api.nvidia.com/v1", "meta/llama-3.3-70b-instruct")
        case .cohere: return ("Cohere", "https://api.cohere.ai/compatibility/v1", "command-a-03-2025")
        case .cerebras: return ("Cerebras", "https://api.cerebras.ai/v1", "qwen-3.8-27b")
        case .perplexity: return ("Perplexity · 联网", "https://api.perplexity.ai", "sonar")
        case .customResponses: return ("自定义 · Responses", "", "")
        }
    }
}

struct ModelService: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let provider: Provider
    var name: String
    var model: String
    var address: String
    static let legacy = ModelService(.go, id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!)

    init(_ provider: Provider, id: UUID = UUID()) {
        self.id = id
        self.provider = provider
        name = provider.preset.title
        model = provider.preset.model
        address = provider == .bedrock ? "us-east-1" : ""
    }

    func endpoint() throws -> URL {
        var base = provider.preset.base
        if provider.customURL {
            base = address
        } else if provider == .bedrock {
            guard address.range(of: #"^[a-z]{2}-[a-z]+-[0-9]+$"#, options: .regularExpression) != nil,
                model.range(of: #"^[a-zA-Z0-9][a-zA-Z0-9.:-]+$"#, options: .regularExpression) != nil
            else { throw Problem("请核对 Bedrock 区域与模型 ID") }
            base = "https://bedrock-runtime.\(address).amazonaws.com/model/\(model)"
        } else if provider == .cloudflare {
            guard address.range(of: #"^[0-9a-fA-F]{32}$"#, options: .regularExpression) != nil
            else { throw Problem("请填写 32 位 Cloudflare 账户 ID") }
            base = "https://api.cloudflare.com/client/v4/accounts/\(address)/ai/v1"
        } else if provider == .azure || provider == .qwenGlobal || (provider == .qwen && !address.isEmpty) {
            guard
                address.range(of: #"^[a-zA-Z0-9][a-zA-Z0-9-]{0,61}[a-zA-Z0-9]$"#, options: .regularExpression)
                    != nil
            else { throw Problem("请填写正确的资源名或工作空间 ID") }
            let region = provider == .qwenGlobal ? "ap-southeast-1" : "cn-beijing"
            base =
                provider == .azure
                ? "https://\(address).openai.azure.com/openai/v1"
                : "https://\(address).\(region).maas.aliyuncs.com/compatible-mode/v1"
        }
        while base.hasSuffix("/") { base.removeLast() }
        guard base.count <= 512, !Privacy.secret(base),
            let parts = URLComponents(string: base, encodingInvalidCharacters: false),
            (parts.scheme?.lowercased() == "https" || local), let host = parts.host, !host.isEmpty,
            parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
            !base.contains("%"), !base.contains("\\"), !parts.path.split(separator: "/").contains(".."),
            (1...65535).contains(parts.port ?? 443),
            let url = URL(string: base.hasSuffix(provider.suffix) ? base : base + provider.suffix)
        else { throw Problem("请填 HTTPS 接口地址，不能带账号、密钥、查询参数或片段") }
        return url
    }

    func validate() throws {
        guard !name.isEmpty, name.count <= 40, !name.contains(where: { $0.isNewline }),
            !Privacy.secret(name), !Privacy.secret(model), !Privacy.secret(address)
        else { throw Problem("名称限 1–40 字，密钥只能填在 API Key 栏") }
        guard !model.isEmpty, model.count <= 160, !model.contains(where: { $0.isWhitespace || $0.isNewline })
        else { throw Problem("请填写服务商提供的模型 ID 或部署名，不能含空格") }
        _ = try endpoint()
    }

    // A saved key can never be reused at a different endpoint, even if preferences change.
    func account() throws -> String {
        if id == Self.legacy.id && provider == .go { return "opencode-go" }
        let url = try endpoint()
        let scope = provider == .bedrock ? url.deletingLastPathComponent().deletingLastPathComponent() : url
        let digest = SHA256.hash(data: Data(scope.absoluteString.utf8))
        return "\(provider.rawValue).\(id.uuidString)." + Data(digest).base64EncodedString()
    }
}

struct ServiceList: Codable, Equatable {
    var profiles: [ModelService] = [.legacy]
    var selected: UUID? = ModelService.legacy.id
    var current: ModelService? { profiles.first { $0.id == selected } }
    static let key = "modelServices37"

    static func load(_ defaults: UserDefaults = .standard) -> Self {
        guard defaults.object(forKey: key) != nil else { return Self() }
        guard let data = defaults.data(forKey: key),
            let value = try? JSONDecoder().decode(Self.self, from: data),
            Set(value.profiles.map(\.id)).count == value.profiles.count
        else { return Self(profiles: [], selected: nil) }
        return value
    }

    func save(_ defaults: UserDefaults = .standard) throws {
        defaults.set(try JSONEncoder().encode(self), forKey: Self.key)
    }

    mutating func put(_ service: ModelService, activate: Bool) throws {
        try service.validate()
        guard !profiles.contains(where: { $0.id != service.id && $0.name == service.name })
        else { throw Problem("名称已使用，请给这把 Key 起一个不同的名称") }
        if let index = profiles.firstIndex(where: { $0.id == service.id }) {
            guard try profiles[index].account() == service.account() else { throw Problem("更换接口请添加新服务") }
            profiles[index] = service
        } else {
            profiles.append(service)
        }
        if activate { selected = service.id }
    }

    mutating func remove(_ id: UUID) {
        profiles.removeAll { $0.id == id }
        if selected == id { selected = nil }
    }
}

enum Vault {
    static let service =
        (Bundle.main.bundleIdentifier?.hasSuffix(".candidate") == true
            ? "local.qinggai.chatprompt.candidate.go" : "local.qinggai.chatprompt.go")
    static func query(_ profile: ModelService) throws -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: try profile.account(),
        ]
    }
    static func validated(_ input: String, for provider: Provider) throws -> String {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.utf8.count <= 8192,
            value.utf8.allSatisfy({ (33...126).contains($0) })
        else { throw Problem("请只填写 API Key，去掉 Bearer、空格和换行") }
        if provider == .go && (!value.hasPrefix("oc_sk_") || value.count <= 22) {
            throw Problem("请检查 OpenCode Go 密钥格式")
        }
        return value
    }
    static func read(_ profile: ModelService) throws -> String {
        var q = try query(profile); q[kSecReturnData as String] = true
        var found: CFTypeRef?
        let rc = SecItemCopyMatching(q as CFDictionary, &found)
        if rc == errSecItemNotFound { throw Problem("请在轻改设置 → 模型服务中填写 API Key") }
        guard rc == errSecSuccess, let data = found as? Data, let key = String(data: data, encoding: .utf8)
        else { throw Problem("无法读取密钥，请检查钥匙串权限") }
        return try validated(key, for: profile.provider)
    }
    static func save(_ input: String, for profile: ModelService) throws {
        let value = try validated(input, for: profile.provider)
        let attrs: [String: Any] = [
            kSecValueData as String: Data(value.utf8),
            kSecAttrLabel as String: "轻改 · " + profile.provider.preset.title,
        ]
        let q = try query(profile)
        var record = q; attrs.forEach { record[$0] = $1 }
        record[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let add = SecItemAdd(record as CFDictionary, nil)
        let rc = add == errSecDuplicateItem ? SecItemUpdate(q as CFDictionary, attrs as CFDictionary) : add
        guard rc == errSecSuccess else { throw Problem("未能保存到钥匙串，请解锁钥匙串后重试") }
    }
    static func localGoKey() throws -> String {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
            ".local/share/opencode/auth.json")
        guard let data = try? Data(contentsOf: url),
            let entries = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let go = entries["opencode-go"] as? [String: Any], let key = go["key"] as? String
        else { throw Problem("未找到本机的 OpenCode Go 密钥") }
        return try validated(key, for: .go)
    }
    static func importGo() throws {
        var list = ServiceList.load()
        let target = list.profiles.first { $0.id == ModelService.legacy.id } ?? .legacy
        guard target.provider == .go else { throw Problem("请检查 OpenCode Go 配置") }
        try list.put(target, activate: list.current == nil)
        let key = try localGoKey()
        try save(key, for: target)
        guard try read(target) == key else { throw Problem("请检查钥匙串权限") }
        try list.save()
    }
    static func remove(_ profile: ModelService) throws {
        let r = SecItemDelete(try query(profile) as CFDictionary)
        guard r == errSecSuccess || r == errSecItemNotFound else { throw Problem("未能移除钥匙串中的密钥") }
    }
}
