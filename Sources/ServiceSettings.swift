import SwiftUI

@MainActor final class ServiceStore: ObservableObject {
    @Published private(set) var list = ServiceList.load()
    @Published var openSettings = false

    func select(_ id: UUID) throws {
        var next = list
        guard next.profiles.contains(where: { $0.id == id }) else { throw Problem("服务已移除") }
        next.selected = id
        try next.save(); list = next
    }

    func update(_ item: ModelService, replacement: String, activate: Bool) throws {
        var next = list
        try next.put(item, activate: activate)
        if item.local {
            guard replacement.isEmpty else { throw Problem("本机接口请留空密钥") }
        } else if replacement.isEmpty {
            guard list.profiles.contains(where: { $0.id == item.id }) else { throw Problem("请填写 API Key") }
            _ = try Vault.read(item)
        } else {
            try Vault.save(replacement, for: item)
        }
        try next.save(); list = next
    }

    func remove(_ item: ModelService) throws {
        var next = list
        next.remove(item.id)
        if !item.local { try Vault.remove(item) }
        try next.save(); list = next
    }
}

@MainActor struct ServiceSettings: View {
    @ObservedObject var store: ServiceStore
    @State private var editing: ModelService?
    @State private var removing: ModelService?
    @State private var errorMessage = ""
    var body: some View {
        Section {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text("服务与密钥").font(.headline)
                    Text("支持国内外平台和自定义接口，可添加多把 Key。")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    editing = ModelService(.deepseek)
                } label: {
                    Label("添加服务", systemImage: "plus")
                }.buttonStyle(.borderedProminent)
            }
            if store.list.current == nil { Text("请添加或启用服务后再优化。").foregroundStyle(.secondary) }
            ForEach(store.list.profiles) { item in
                let active = store.list.selected == item.id
                HStack(spacing: 10) {
                    Image(systemName: active ? "checkmark.circle.fill" : "circle")
                        .font(.title3).foregroundStyle(active ? Color.indigo : Color.secondary)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.name).foregroundStyle(.primary).fontWeight(.medium).lineLimit(1)
                        Text(item.model).font(.callout).lineLimit(1).truncationMode(.middle)
                        Text((try? item.endpoint().host) ?? "地址无效").font(.caption).lineLimit(1)
                    }.foregroundStyle(.secondary).help(item.name + " · " + item.model)
                    Spacer()
                    if active {
                        Text("使用中").font(.callout).foregroundStyle(.indigo)
                    } else {
                        Button("启用") {
                            do { try store.select(item.id); errorMessage = "" } catch {
                                errorMessage = error.localizedDescription
                            }
                        }
                    }
                    Button("编辑…") { editing = item }
                    Button {
                        removing = item
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless).help("移除服务与本机密钥")
                }.padding(.vertical, 4)
            }
            if !errorMessage.isEmpty { Text(errorMessage).foregroundStyle(.red) }
        }
        .sheet(item: $editing) { item in
            ServiceEditor(store: store, item: item)
        }
        .alert(
            "移除「\(removing?.name ?? "")」？",
            isPresented: Binding(
                get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing
        ) { item in
            Button("移除", role: .destructive) {
                do { try store.remove(item); errorMessage = "" } catch {
                    errorMessage = error.localizedDescription
                }
            }
            Button("取消", role: .cancel) {}
        } message: { _ in
            Text("将删除此配置和钥匙串中的对应副本。服务商处的 Key 仍有效。移除当前服务后需手动启用另一项。")
        }
        Section("请求与隐私") {
            Label("密钥只保存在这台 Mac 的钥匙串中", systemImage: "lock.shield")
            Text("优化会向当前服务发送草稿、选中的上文和匹配的偏好。深度复核还会发送第一版改写。轻改不会自动换服务或使用 ChatGPT 订阅。聚合平台可能自行分配下游提供方。")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).lineSpacing(3)
            Text("点击「编辑」可测试连接。切换服务从下一次优化生效。")
                .foregroundStyle(.secondary)
        }
    }
}

@MainActor struct ServiceEditor: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: ServiceStore
    @State private var item: ModelService
    @State private var key = ""
    @State private var message = ""
    @State private var success = false
    @State private var test: Task<Void, Never>?
    private let existing: Bool

    init(store: ServiceStore, item: ModelService) {
        self.store = store
        existing = store.list.profiles.contains { $0.id == item.id }
        _item = State(initialValue: item)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(existing ? "编辑模型服务" : "添加模型服务").font(.title2.bold())
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 12) {
                GridRow {
                    Text("服务商")
                    Picker(
                        "",
                        selection: Binding(
                            get: { item.provider },
                            set: { p in
                                guard p != item.provider else { return }
                                key = ""; item = ModelService(p, id: item.id)
                            })
                    ) {
                        ForEach(Provider.allCases, id: \.self) { p in
                            Text(p.preset.title).tag(p)
                        }
                    }.labelsHidden().frame(maxWidth: .infinity, alignment: .leading).disabled(existing)
                }
                GridRow {
                    Text("名称")
                    TextField("例如 个人账号", text: $item.name)
                }
                if let field = item.provider.extraField {
                    GridRow {
                        Text(field.label)
                        TextField(field.prompt, text: $item.address).disabled(existing)
                    }
                }
                GridRow {
                    Text(item.provider == .azure ? "部署名" : "模型 ID")
                    TextField("按服务商控制台填写", text: $item.model)
                }
                GridRow {
                    Text("API Key")
                    SecureField(existing ? "留空沿用已存密钥，粘贴可替换" : "粘贴该平台的 API Key", text: $key)
                }
                if item.provider == .go {
                    GridRow {
                        Color.clear.frame(width: 1, height: 1)
                        Button("从本机 OpenCode 导入") {
                            do { key = try Vault.localGoKey() } catch { fail(error) }
                        }
                    }
                }
            }.textFieldStyle(.roundedBorder).disabled(test != nil)
            VStack(alignment: .leading, spacing: 6) {
                Text((try? item.endpoint().absoluteString) ?? "请输入有效地址，接口路径以 \(item.provider.suffix) 结尾")
                    .font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    .lineLimit(3).truncationMode(.middle)
                if item.provider.customURL {
                    Text("请核对可信域名。可填 Base URL 或完整地址。更换地址请另加服务。")
                }
                if item.provider.customURL { Text("本机兼容服务可填 http://127.0.0.1:端口/v1，密钥留空。") }
                if item.provider == .bedrock { Text("请使用 Bedrock API Key，区域需与模型匹配。") }
                if item.provider == .perplexity { Text("此服务可能将输入用于联网搜索。").foregroundStyle(.orange) }
                Text("测试仅发送固定短句 Ping，可能计费。模型权限以服务商账号为准。")
            }.font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if !message.isEmpty {
                Label(message, systemImage: success ? "checkmark.circle" : "exclamationmark.circle")
                    .foregroundStyle(success ? Color.green : Color.red).fixedSize(
                        horizontal: false, vertical: true)
            }
            Divider()
            HStack {
                if test == nil {
                    Button("测试连接", action: probe)
                } else {
                    ProgressView().controlSize(.small); Text("连接中…")
                }
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                if store.list.selected != item.id {
                    Button("仅保存") { save(false) }.disabled(test != nil)
                }
                Button(store.list.selected == item.id ? "保存" : "保存并启用") { save(true) }
                    .keyboardShortcut(.defaultAction).disabled(test != nil)
            }
        }.padding(23).frame(width: 510).background(Color(nsColor: .windowBackgroundColor))
            .onChange(of: item) { _, _ in message = "" }
            .onChange(of: key) { _, _ in message = "" }
            .onDisappear {
                test?.cancel(); key = ""
            }
    }

    private func prepared() throws -> ModelService {
        var value = item
        value.name = TextPolicy.plain(item.name)
        value.model = TextPolicy.plain(item.model)
        value.address = TextPolicy.plain(item.address)
        try value.validate()
        let token = TextPolicy.plain(key)
        if !token.isEmpty && [value.name, value.model, value.address].contains(where: { $0.contains(token) })
        {
            throw Problem("密钥只能填写在 API Key 栏")
        }
        return value
    }
    private func fail(_ error: Error) {
        message = error.localizedDescription; success = false
    }
    private func save(_ activate: Bool) {
        do {
            try store.update(prepared(), replacement: key, activate: activate)
            dismiss()
        } catch { fail(error) }
    }
    private func probe() {
        message = ""
        test = Task {
            defer { test = nil }
            do {
                let service = try prepared()
                let token =
                    try service.local
                    ? ""
                    : key.isEmpty && existing
                        ? Vault.read(service) : Vault.validated(key, for: service.provider)
                try Task.checkCancellation()
                try await ModelAPI.probe(service, key: token)
                try Task.checkCancellation()
                message = "连接成功，模型已返回正文"; success = true
            } catch { if !Task.isCancelled { fail(error) } }
        }
    }
}
