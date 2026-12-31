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
            Text("发送固定虚构草稿。按有效返回、关键限制检查及耗时初筛，不能替代人工评测。").foregroundStyle(.secondary)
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
                    var results = [(String, Int, Double)]()
                    do {
                        for model in models {
                            let start = Date()
                            var passed = 0
                            for i in 0..<count {
                                try Task.checkCancellation()
                                let x = examples[i % 10] + ["", "，尽量简洁", "，用自然的语言"][i / 10]
                                let packet = try Delivery(
                                    x, speed: .smart, style: .smart, service: model, mode: .isolated,
                                    forced: true)
                                let r = try await Engine.edit(
                                    x, style: .smart, speed: .smart, record: true, service: model,
                                    delivery: packet)
                                if r.warnings.isEmpty { passed += 1 }
                            }
                            let elapsed = Date().timeIntervalSince(start) / Double(count)
                            results.append((model.name, passed, elapsed))
                            report +=
                                "\(model.name)　无提示 \(passed)/\(count)　平均 \(String(format:"%.2f",elapsed)) 秒\n"
                        }
                        if let fast = results.min(by: { $0.2 < $1.2 }),
                            let best = results.max(by: { $0.1 < $1.1 })
                        {
                            report += "\n可优先试用　极速 · \(fast.0)　智能 · \(best.0)\n仅作建议，配置未变更。"
                        }
                    } catch { report += "\n已停止　" + error.localizedDescription }
                }
            }
        }.onDisappear { job?.cancel() }
    }
}
struct CheckVersion: View {
    @State var result = ""; @State var busy = false
    @State var link = false
    var body: some View {
        Button("检查更新") {
            guard PrivacyLevel.current != .local else { result = "仅本机模式不联网检查更新"; return }
            busy = true; link = false
            Task {
                defer { busy = false }
                do {
                    let url = URL(string: "https://api.github.com/repos/dapangzhou/QingGai/releases/latest")!
                    let (data, response) = try await V4Transport.boundedResponse(URLRequest(url: url))
                    guard (response as? HTTPURLResponse)?.statusCode == 200,
                        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                        let tag = json["tag_name"] as? String,
                        tag.range(of: #"^v?\d+\.\d+\.\d+$"#, options: .regularExpression) != nil
                    else { throw Problem("未找到稳定版") }
                    let ver = tag.trimmingCharacters(in: CharacterSet(charactersIn: "v"))
                    let current =
                        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
                        ?? "4.0.3"
                    link = ver.compare(current, options: .numeric) == .orderedDescending
                    result =
                        link
                        ? "可用版本 " + tag + "\n" + String((json["body"] as? String ?? "").prefix(600))
                        : "当前公开稳定版 " + tag + "，未发现更高版本。"
                } catch { result = "检查失败，请稍后手动重试" }
            }
        }.disabled(busy)
        if !result.isEmpty { Text(result).font(.callout) }
        if link {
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
    @AppStorage("v4.days") var days = 0
    @AppStorage("v4.write") var write = 0
    @AppStorage("v4.preview") var preview = false
    @AppStorage("v4.learn") var learn = false
    @AppStorage("v4.analyze") var analyze = false
    @AppStorage("v4.mask") var mask = false
    @AppStorage("v4.noClarify") var skip = false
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
            Toggle("跳过日常澄清", isOn: $skip)
        }
        Section("本机资料") {
            Toggle("提示确认重复的表达偏好", isOn: $learn)
            Picker("工作台自动保存（仅标准模式）", selection: $days) {
                Text("关闭").tag(0); ForEach([1, 7, 30], id: \.self) { Text("\($0) 天").tag($0) }
            }
            Button("管理本机资料") { owner.openStudio(2) }
            Button("清除临时版本和缓存") {
                owner.clearEdits(); owner.studio.cache.item = nil; owner.cached.item = nil;
                owner.background = nil; status = "临时版本和缓存已清除"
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
