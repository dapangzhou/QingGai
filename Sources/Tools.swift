import SwiftUI
import AppKit
import UniformTypeIdentifiers
@MainActor struct HealthView: View {
    let owner: QingGai
    @State var updated = Date()
    @State var message = ""
    var body: some View {
        let info = owner.health
        VStack(alignment: .leading, spacing: 14) {
            Text("仅显示连接状态，不读取草稿。聊天连接使用最近一次前台检查的结果。").foregroundStyle(.secondary)
            ForEach(info.indices, id: \.self) { i in
                LabeledContent(info[i].0, value: info[i].1); Divider()
            }
            Text(updated.formatted()).font(.caption)
            HStack {
                Button("重新检查") {
                    owner.tick(); updated = Date()
                }
                if !owner.standalone {
                    Button("重连输入框") {
                        owner.retryConnection(); message = "请返回目标应用，轻改会重新查找输入框。"
                    }
                }
                Button("重置星光位置") {
                    owner.resetPosition(); message = "已重置"
                }
                Button("导出诊断…") {
                    let panel = NSSavePanel(); panel.nameFieldStringValue = "轻改诊断.txt";
                    panel.allowedContentTypes = [.plainText]
                    if panel.runModal() == .OK, let url = panel.url {
                        do {
                            try info.map { $0.0 + "　" + $0.1 }.joined(separator: "\n").write(
                                to: url, atomically: true, encoding: .utf8);
                            message = "已保存"
                        } catch { message = "无法保存" }
                    }
                }
            }
            Text(message).foregroundStyle(.secondary)
        }
    }
}
struct ModelSample {
    let name: String
    private(set) var unchanged = 0, changed = 0, flagged = 0, failed = 0
    private(set) var elapsed: TimeInterval = 0
    var total: Int { unchanged + changed + flagged + failed }
    var average: Double { elapsed / Double(max(1, total)) }

    mutating func add(_ edit: EditOutcome?, original: String, seconds: TimeInterval) {
        elapsed += max(0, seconds)
        guard let edit else { failed += 1; return }
        if !edit.warnings.isEmpty {
            flagged += 1
        } else if TextPolicy.sameContent(original, edit.text) {
            unchanged += 1
        } else {
            changed += 1
        }
    }
    var line: String {
        "\(name)　共 \(total) 条，原稿保留 \(unchanged)，无警告改写 \(changed)，提示核对 \(flagged)，失败 \(failed)，平均 \(String(format: "%.2f", average)) 秒"
    }
    static func summary(_ samples: [Self]) -> String {
        guard let first = samples.first, first.total > 0, samples.count > 1,
            samples.allSatisfy({ $0.failed == 0 && $0.total == first.total })
        else { return "" }
        let sorted = samples.sorted { $0.average < $1.average }
        guard (sorted[0].average * 100).rounded() < (sorted[1].average * 100).rounded() else { return "" }
        return "\n本组平均响应较快　" + sorted[0].name + "。速度和警告数不能代表改写质量。"
    }
}
@MainActor struct LabView: View {
    @ObservedObject var store: ServiceStore
    @State var count = 3; @State var selection = Set<UUID>(); @State var report = "";
    @State var confirm = false
    @State var job: Task<Void, Never>?
    let examples = [
        "用一句话解释光的反射", "写一条感谢短信，不用感叹号", "比较散步和骑车，别替我选", "分析短视频学习的利弊", "检查排期，5天完成，不得加班", "请解释水循环",
        "拟一份周三的通知，不要发送", "核对单价 8 元、数量 6、总计 58 元", "画一只小鸟的草图，保留蓝色", "给出一个三天读书计划",
    ]
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("虚构草稿，每条最多请求一次。含警告的结果计入「提示核对」。需人工核对原意和实际回答。").foregroundStyle(.secondary)
            ForEach(store.list.profiles) { p in
                Toggle(
                    p.name + " / " + p.receiver,
                    isOn: Binding(
                        get: { selection.contains(p.id) },
                        set: { if $0 { selection.insert(p.id) } else { selection.remove(p.id) } }))
            }.disabled(job != nil)
            Picker("每个模型的样例数", selection: $count) {
                ForEach([3, 10, 30], id: \.self) { Text("\($0)").tag($0) }
            }.pickerStyle(.segmented).disabled(job != nil)
            if job != nil {
                Button("停止评测") { job?.cancel() }
            } else {
                Button("开始测试…") { confirm = true }.disabled(selection.isEmpty)
            }
            Text(report).textSelection(.enabled)
        }.confirmationDialog("将发送最多 \(count*selection.count) 次请求，可能计费。确认使用勾选的服务？", isPresented: $confirm) {
            Button("确认测试") {
                let models = store.list.profiles.filter { selection.contains($0.id) }
                report = ""
                job = Task {
                    defer { job = nil }
                    var results = [ModelSample]()
                    for model in models {
                        var sample = ModelSample(name: model.name)
                        for i in 0..<count {
                            if Task.isCancelled { report += "\n已停止"; return }
                            let x = examples[i % 10] + ["", "，尽量简洁", "，用自然的语言"][i / 10]
                            let start = Timing.now
                            do {
                                let packet = try Delivery(
                                    x, speed: .smart, style: .smart, service: model, mode: .isolated,
                                    forced: true)
                                let r = try await Engine.edit(
                                    x, style: .smart, speed: .smart, record: true, service: model,
                                    delivery: packet)
                                sample.add(r, original: x, seconds: Timing.now - start)
                            } catch {
                                if !Task.isCancelled && !(error is CancellationError) {
                                    sample.add(nil, original: x, seconds: Timing.now - start)
                                }
                                report += sample.line + "\n已停止　" + error.localizedDescription
                                return
                            }
                        }
                        results.append(sample)
                        report += sample.line + "\n"
                    }
                    report += ModelSample.summary(results)
                }
            }
        }.onDisappear { job?.cancel() }
    }
}
struct StableRelease: Decodable {
    let tag: String
    let body: String?
    private let draft: Bool?
    private let prerelease: Bool?
    private enum CodingKeys: String, CodingKey {
        case tag = "tag_name"
        case body, draft, prerelease
    }
    static func parse(_ data: Data, status: Int) throws -> Self {
        guard status == 200, let item = try? JSONDecoder().decode(Self.self, from: data),
            item.draft != true, item.prerelease != true,
            item.tag.range(of: #"\Av?[0-9]+\.[0-9]+\.[0-9]+\z"#, options: .regularExpression) != nil
        else { throw Problem("未找到稳定版") }
        return item
    }
    func newer(than version: String) -> Bool {
        let plain = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        return plain.compare(version, options: .numeric) == .orderedDescending
    }
    static func latest() async throws -> Self {
        try Task.checkCancellation()
        guard PrivacyLevel.current != .local else { throw Problem("仅本机模式不联网检查更新") }
        let url = URL(string: "https://api.github.com/repos/dapangzhou/QingGai/releases/latest")!
        let (data, response) = try await V4Transport.boundedResponse(URLRequest(url: url))
        try Task.checkCancellation()
        return try parse(data, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}
struct CheckVersion: View {
    @AppStorage("v4.privacy") private var privacy = 0
    @State private var result = ""
    @State private var job: Task<Void, Never>?
    @State private var link = false
    private func stop() {
        job?.cancel()
        job = nil
        link = false
        result = ""
    }
    var body: some View {
        Button("检查更新") {
            stop()
            guard PrivacyLevel.current != .local else { result = "仅本机模式不联网检查更新"; return }
            job = Task { @MainActor in
                defer { if !Task.isCancelled { job = nil } }
                do {
                    let release = try await StableRelease.latest()
                    guard !Task.isCancelled, PrivacyLevel.current != .local else { return }
                    link = release.newer(than: QingGai.version)
                    result = link
                        ? "可用版本 " + release.tag + "\n" + String((release.body ?? "").prefix(600))
                        : "当前公开稳定版 " + release.tag + "，未发现更高版本。"
                } catch {
                    if !Task.isCancelled && PrivacyLevel.current != .local { result = "检查失败，请稍后手动重试" }
                }
            }
        }.disabled(job != nil)
            .onChange(of: privacy) { _, mode in
                if mode == PrivacyLevel.local.rawValue { stop() }
            }
            .onDisappear { stop() }
        if !result.isEmpty { Text(result).font(.callout) }
        if link && privacy != PrivacyLevel.local.rawValue {
            Link(
                "前往 GitHub 自行下载",
                destination: URL(string: "https://github.com/dapangzhou/QingGai/releases/latest")!)
        }
    }
}
struct RouteSettings: View {
    @ObservedObject var store: ServiceStore
    @AppStorage("v4.routing") var routing = 0
    @AppStorage("v4.single") var single = false
    @AppStorage("v4.timeout") var timeout = 42
    @AppStorage("v4.target") var target = "自动"
    @AppStorage("v4.budget") var budget = 0.0
    @AppStorage("v4.stream") var stream = false
    @State var generation = 0
    @State var refreshed = Date()
    var body: some View {
        Section("请求与目标") {
            Picker("目标 AI", selection: $target) {
                ForEach(["自动", "通用", "ChatGPT", "Codex"], id: \.self) { Text($0) }
            }
            Picker("调度", selection: $routing) {
                Text("固定").tag(0); Text("按模式").tag(1); Text("智能判断").tag(2)
            }.pickerStyle(.segmented)
            if routing != 0 { route("quick", "快速"); route("smart", "标准"); route("deep", "深入") }
            route("review", "风险复核"); route("backup", "手动备用")
            Toggle("每次最多一个请求", isOn: $single)
            Toggle("工作台流式预览（Chat Completions）", isOn: $stream)
            Stepper("等待数据超时　\(timeout) 秒", value: $timeout, in: 5...50)
            Text("备用模型仅在工作台主动选择时使用。流式不可用时可以关闭后重试。").font(.caption)
        }
        if let model = store.list.current { PricePanel(model: model).id(model.id) }
        Section("本机用量") {
            let records = Ledger.records
            TextField("月预算（元，0 不限）", value: $budget, format: .number)
            Text("本月已有估算 ¥\(Ledger.monthlyTotal(records), specifier:"%.4f")。达到预算后停止下一次改写。未知费用不计入，无法作为账单硬上限。").font(.callout)
            Button("刷新") { refreshed = Date() }
            ForEach(Array(records.reversed().prefix(60).enumerated()), id: \.offset) { _, item in
                VStack(alignment: .leading) {
                    Text(item.day + "　" + item.model)
                    Text(
                        "\(item.calls) 请求 · 输入 \(item.input) / 输出 \(item.output) Token · \(item.reported) 次提供明细"
                    ).font(.caption)
                    Text(
                        item.priced == 0 ? "费用未知" : String(format: "已估算 %d 次 ¥%.4f", item.priced, item.amount)
                    ).font(.caption)
                }
            }.id(refreshed)
        }
    }
    func route(_ key: String, _ label: String) -> some View {
        let name = "v4.route." + key
        return Picker(
            label,
            selection: Binding(
                get: { UserDefaults.standard.string(forKey: name) ?? "" },
                set: {
                    UserDefaults.standard.set($0, forKey: name); generation += 1
                })
        ) {
            Text(key == "backup" ? "不使用" : key == "review" ? "跟随主模型" : "当前配置").tag("")
            ForEach(store.list.profiles) { s in Text(s.name).tag(s.id.uuidString) }
        }.id(name + String(generation))
    }
}
struct PricePanel: View {
    let model: ModelService
    @State var input = 0.0; @State var output = 0.0
    var body: some View {
        Section("每百万 Token 的参考价格 · " + model.name) {
            TextField("输入（元）", value: $input, format: .number)
            TextField("输出（元）", value: $output, format: .number)
            Button("保存价格") {
                UserDefaults.standard.set(input, forKey: "v4.in." + model.id.uuidString);
                UserDefaults.standard.set(output, forKey: "v4.out." + model.id.uuidString)
            }
            Text("任一价格为零表示未知。实际费用以服务商账单为准。").font(.caption)
        }.onAppear {
            input = UserDefaults.standard.double(forKey: "v4.in." + model.id.uuidString);
            output = UserDefaults.standard.double(forKey: "v4.out." + model.id.uuidString)
        }
    }
}
struct V4Controls: View {
    let owner: QingGai
    @AppStorage("v4.privacy") var privacy = 0
    @State private var confirmClear = false
    @AppStorage("v4.days") var days = 0
    @AppStorage("v4.write") var write = 0
    @AppStorage("v4.preview") var preview = false
    @AppStorage("v4.learn") var learn = false
    @AppStorage("v4.analyze") var analyze = false
    @AppStorage("v4.mask") var mask = false
    @AppStorage("v4.placement") var mode = 0
    @AppStorage("v4.starColor") var custom = 0x7756eb
    @AppStorage("v4.accent") var accent = 0
    @AppStorage("v4.tools") var buttons = "优化,访谈,上文"
    @State var status = ""
    var body: some View {
        Section("星光") {
            Picker("显示形式", selection: $mode) {
                Text("动态胶囊").tag(0); Text("单星").tag(1); Text("常驻工具栏").tag(2); Text("隐藏").tag(3)
            }
            Picker("主题色", selection: $accent) {
                Text("紫蓝青").tag(0); Text("冰蓝").tag(1); Text("银白").tag(2); Text("系统强调色").tag(3);
                Text("自定").tag(4)
            }
            if accent == 4 {
                ColorPicker(
                    "星光主色",
                    selection: Binding(
                        get: { Color(nsColor: tone(custom)) },
                        set: { color in
                            guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
                            let red = Int((rgb.redComponent * 255).rounded()),
                                green = Int((rgb.greenComponent * 255).rounded()),
                                blue = Int((rgb.blueComponent * 255).rounded())
                            custom = (red << 16) | (green << 8) | blue
                        }), supportsOpacity: false)
            }
            TextField("工具栏顺序", text: $buttons)
            Text("可填优化、访谈、上文、仅草稿、工作台、隔离，用逗号分开，最多四项。").font(.caption)
            Button("恢复工具栏默认值") {
                buttons = "优化,访谈,上文"; accent = 0; mode = 0; custom = 0x7756eb
            }
        }
        Section("发送与回填") {
            Picker("隐私", selection: $privacy) {
                ForEach(PrivacyLevel.allCases, id: \.rawValue) { p in Text(p.name).tag(p.rawValue) }
            }
            Text("隔离只发送草稿，仍可使用云端。仅本机限制轻改的优化服务地址，不能约束第三方本机服务的行为。").font(.caption)
            Toggle("停顿时在本机预判意图", isOn: $analyze)
            Toggle("发送前预览", isOn: $preview)
            Toggle("本机替换可识别的个人信息", isOn: $mask)
            Picker("回填策略", selection: $write) {
                Text("智能判断").tag(0); Text("剪贴板兼容").tag(1); Text("隐私优先").tag(2); Text("仅预览").tag(3)
            }
            Text("优化会直接填回草稿。需要补充条件时，可主动打开「深度访谈」。").font(.caption)
        }
        Section("本机资料") {
            Toggle("提示确认重复的表达偏好", isOn: $learn)
            Picker("工作台自动保存（仅标准模式）", selection: $days) {
                Text("关闭").tag(0); ForEach([1, 7, 30], id: \.self) { Text("\($0) 天").tag($0) }
            }
            Button("管理本机资料") { owner.openStudio(2) }
            Button("清除临时版本和缓存") { confirmClear = true }
                .confirmationDialog("清除后无法撤销回填或找回先前版本。", isPresented: $confirmClear) {
                    Button("清除临时记录", role: .destructive) {
                        status =
                            owner.clearTemporaryRecords()
                            ? "已清除临时版本、撤销记录、暂存结果和缓存" : "请等当前任务完成后再清除"
                    }
                    Button("取消", role: .cancel) {}
                } message: {
                    Text("保留工作台的当前草稿、当前结果和已保存的项目及历史记录。")
                }
            Text(status).font(.caption)
        }
    }
}
struct ShortcutSettings: View {
    let owner: QingGai
    @State var keys = Hotkey.codes
    @State var status = ""
    var body: some View {
        Section("Control + Option · 选择按键") {
            ForEach(Hotkey.labels.indices, id: \.self) { i in
                Picker(Hotkey.labels[i], selection: $keys[i]) {
                    Text("关闭").tag(-1)
                    ForEach(Hotkey.alphabet.sorted(by: { $0.key < $1.key }), id: \.key) { pair in
                        Text(pair.key).tag(pair.value)
                    }
                }
            }
            HStack {
                Button("恢复默认") { keys = Hotkey.factory }
                Button("应用") {
                    let live = keys.filter { $0 >= 0 }
                    guard Set(live).count == live.count else { status = "有重复按键，请更换"; return }
                    if owner.standalone {
                        UserDefaults.standard.set(keys, forKey: "v4.keys")
                        status = "已保存。独立工作台不注册全局快捷键，未测试系统冲突。"
                        return
                    }
                    let old = Hotkey.codes
                    owner.hot.set(false); UserDefaults.standard.set(keys, forKey: "v4.keys");
                    owner.hot.set(true)
                    let accepted = owner.hot.registered == live.count
                    owner.hot.set(false)
                    if !accepted { UserDefaults.standard.set(old, forKey: "v4.keys"); keys = old }
                    status = accepted ? "已保存，切回目标应用后生效" : "系统快捷键冲突，已保留原设置"
                }; Text(status).font(.caption)
            }
        }
    }
}
