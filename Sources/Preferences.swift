import AppKit
import SwiftUI
import ServiceManagement

private struct LocalEditor: View {
    let key: String
    let preset: String
    let terms: Bool
    @State private var text: String
    @State private var result = ""
    init(_ key: String, _ preset: String = "", terms: Bool = false) {
        self.key = key; self.preset = preset; self.terms = terms
        _text = State(initialValue: UserDefaults.standard.string(forKey: key) ?? preset)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextEditor(text: $text).font(.body).lineSpacing(4).padding(8)
                .scrollContentBackground(.hidden).background(
                    .background, in: RoundedRectangle(cornerRadius: 7)
                )
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(.quaternary))
                .frame(height: terms ? 135 : 110).onChange(of: text) { _, _ in result = "" }
            HStack {
                if !terms { Button("清空输入") { text = preset } }
                Text(result).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("保存") {
                    guard text.count <= (terms ? 4000 : 500) else { result = "内容过长，请精简"; return }
                    guard !Privacy.secret(text) else { result = "疑似包含密钥，未保存"; return }
                    UserDefaults.standard.set(text, forKey: key); result = "已在本机保存"
                }.buttonStyle(.borderedProminent)
            }
        }
    }
}
@MainActor struct Preferences: View {
    let owner: QingGai
    @ObservedObject var services: ServiceStore
    init(owner: QingGai, tab: Int = 0) {
        self.owner = owner
        services = owner.services
        _tab = State(initialValue: tab)
    }
    static let tabs = [
        "常规设置", "模型服务", "上下文", "表达偏好", "隐私安全", "快捷键", "外观与动画", "使用统计", "关于轻改", "优化与隐私", "调度与费用",
    ]
    static let symbols = [
        "gearshape", "cpu", "bubble.left.and.bubble.right", "person.crop.circle", "lock.shield", "keyboard",
        "circle.dotted", "chart.bar", "info.circle", "slider.horizontal.3", "arrow.triangle.branch",
    ]
    @State var tab = 0
    @State var search = ""
    @State var part = Profile.general
    @State var login = SMAppService.mainApp.status == .enabled
    @State var tally = Metrics.current
    @State var confirm = false
    @AppStorage("speed3") var speed = 0
    @AppStorage("approach3") var style = 0
    @AppStorage("hideBall") var hidden = false
    @AppStorage("review") var review = false
    @AppStorage("noHistory") var off = false
    @AppStorage("draftDefault34") var onlyDraft = false
    @AppStorage("alwaysHistory") var always = false
    @AppStorage("historyScope") var scope = Scope.related.rawValue
    @AppStorage("disableProfile3") var disabled = false
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 9) {
                    Image(systemName: "sparkles").font(.title2.bold()).foregroundStyle(.white).frame(
                        width: 36, height: 36
                    )
                    .background(
                        LinearGradient(
                            colors: [.purple, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 11))
                    VStack(alignment: .leading) {
                        Text("轻改").font(.title3.bold())
                        Text(QingGai.version + (QingGai.candidate ? " 候选" : "")).foregroundStyle(.secondary)
                            .font(
                            .caption)
                    }
                }.padding(10).padding(.bottom, 12)
                TextField("搜索设置页", text: $search).textFieldStyle(.roundedBorder)
                ForEach(
                    Self.tabs.indices.filter {
                        search.isEmpty || Self.tabs[$0].localizedCaseInsensitiveContains(search)
                    }, id: \.self
                ) { i in
                    Button {
                        tab = i; tally = .current; login = SMAppService.mainApp.status == .enabled
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: Self.symbols[i]).frame(width: 19).foregroundStyle(
                                tab == i ? Color.white : Color.indigo)
                            Text(Self.tabs[i]).fontWeight(tab == i ? .semibold : .regular)
                            Spacer()
                        }.padding(.horizontal, 11).frame(height: 30)
                            .foregroundStyle(tab == i ? Color.white : Color.primary)
                            .background(
                                tab == i ? Color.indigo : Color.clear, in: RoundedRectangle(cornerRadius: 8)
                            )
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                Spacer()
                Label(services.list.current?.name ?? "未启用服务", systemImage: "bolt.circle").lineLimit(1).font(
                    .caption
                ).foregroundStyle(.secondary)
                    .padding(10)
            }.padding(12).frame(width: 177).background(.thinMaterial)
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                Text(Self.tabs[tab]).font(.title2.bold()).padding(.leading, 24).padding(.top, 25)
                Form { page }.formStyle(.grouped).scrollContentBackground(.hidden).id(tab)
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }.background(Color(nsColor: .windowBackgroundColor)).tint(.indigo).frame(
            minWidth: 734, minHeight: 532
        )
        .onChange(of: services.openSettings, initial: true) { _, open in
            if open { tab = 1; services.openSettings = false }
        }
    }
    func hint(_ s: String) -> some View {
        Text(s).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            .lineSpacing(3)
    }
    @ViewBuilder var page: some View {
        switch tab {
        case 0:
            Section("一键优化") {
                Picker("默认速度", selection: $speed) {
                    ForEach(Speed.allCases, id: \.rawValue) { s in Text(s.title).tag(s.rawValue) }
                }.pickerStyle(.segmented)
                hint(
                    ["按需调整改写程度，有风险时可能再调用一次复核。", "只做必要的润色，使用更少上文。", "先改写，再核对原意和条件。可单独选择复核模型。"][
                        Speed(rawValue: speed)?.rawValue ?? 0])
                Picker("默认优化方式", selection: $style) {
                    ForEach(Style.allCases, id: \.rawValue) { s in Text(s.name).tag(s.rawValue) }
                }
                Toggle("总是先对比，确认后再回填", isOn: $review)
                hint("默认直接替换草稿或选中文字，可撤销。开启后每次先查看改动，再决定是否回填。选择「仅预览」时不会回填。")
            }
            if owner.standalone {
                Section("独立试用") {
                    hint("独立工作台不监听输入框，也不启用全局快捷键。")
                }
            } else {
                Section("启动与显示") {
                    Toggle("在 ChatGPT 和 Codex 窗口内显示星光", isOn: inverted($hidden))
                    Toggle(
                        "登录 Mac 时打开轻改",
                        isOn: Binding(
                            get: { login },
                            set: { v in
                                if v != (SMAppService.mainApp.status == .enabled) { owner.toggleLogin() }
                                login = SMAppService.mainApp.status == .enabled
                            }))
                }
            }
            Section("聊天联动") {
                let service = QingGai.candidate ? "轻改 4 · 打开选区" : "轻改 · 打开选区"
                hint("在聊天输入框选中文字，通过「服务 → \(service)」导入。此操作无需控制权限。")
                hint(QingGai.candidate
                    ? "授权后，在工作台点击「启用聊天星光」即可试用。"
                    : "允许轻改访问聊天应用后，点聊天输入框旁的星光即可优化。回填可能临时使用剪贴板。")
                ForEach(ChatAccess.installed, id: \.self) { host in
                    LabeledContent(ChatAccess.name(host) + " 控制权限") {
                        if ChatAccess.allowed(host: host) {
                            Label("已允许", systemImage: "checkmark.circle").foregroundStyle(.green)
                        } else {
                            Button("请求权限") { _ = ChatAccess.allowed(prompt: true, host: host) }
                        }
                    }
                }
            }
        case 1:
            ServiceSettings(store: services)
        case 2:
            Section("当前聊天") {
                Toggle("允许参考当前聊天上文", isOn: inverted($off))
                Toggle("一键优化默认仅使用草稿", isOn: $onlyDraft).disabled(off)
                Toggle("仅在判断为追问时引用", isOn: inverted($always)).disabled(off)
                Picker("引用范围", selection: $scope) {
                    ForEach([Scope.related, .one, .three, .five, .ten], id: \.rawValue) { s in
                        Text(s.label).tag(s.rawValue)
                    }
                }.disabled(off)
            }
            Section("选择依据") {
                hint("智能引用先筛最近 20 轮。部分指代追问可在本机读取已加载的最多 60 轮，近 20 轮没有匹配才扩大筛选。实际最多引用 5 轮。")
                hint("极速最多 1,900 字，普通问题最多 5,000 字，复杂问题和深度模式最多 12,000 字。看不到可靠上文时仅改草稿。")
                hint("Option 点星光仅在本机预览。面板「仅草稿」跳过上文，仍可能附带偏好和项目说明。Shift 点星光排除这三项。")
            }
        case 3:
            Section {
                Toggle("使用自己填写的表达偏好", isOn: inverted($disabled))
                hint("默认全部留空。语言与语气对所有请求生效，其余项目按本次任务选择。每项最多 500 字，留空并保存即可停用。请勿填写机密和密码。")
            }
            Section("本机偏好") {
                Picker("类别", selection: $part) {
                    ForEach(Profile.allCases, id: \.self) { p in Text(p.name).tag(p) }
                }
                LocalEditor(part.key, part.preset).id(part)
            }
        case 4:
            Section("本机敏感词") {
                hint("每行一个词，例如不希望传出的名字。命中时会阻止整份草稿发出，或跳过命中的整轮上文、偏好段落。词表仅保存在本机设置中。")
                LocalEditor("blockedTerms3", terms: true)
            }
            Section("数据保护") {
                hint("自动拦截常见凭据并遮盖上文中能识别的手机、邮箱等。当前草稿可在优化与隐私里开启脱敏。请先去除机密，识别可能遗漏。")
                hint("聊天仅保留最近一次回填供撤销，最长 10 分钟。更换输入框或退出时清空。可直接写入时优先直接写入。剪贴板兼容模式会临时使用系统剪贴板。")
                Button("清空聊天回填记录") {
                    owner.clearEdits(); owner.info("已清空聊天回填记录。工作台版本和缓存可在「优化与隐私」中清除。")
                }
            }
        case 5:
            ShortcutSettings(owner: owner)
            Section("在目标应用中") {
                LabeledContent("预览可用上文，不联网", value: "⌥ 点击")
                LabeledContent("这次仅改草稿", value: "⇧ 点击")
                LabeledContent("展开快捷工具栏", value: "悬停 0.4 秒")
                LabeledContent("收起快捷工具栏", value: "Esc")
                LabeledContent("本次设置、上文筛选与版本", value: "右键星光或点 •••")
            }
            Section("按钮颜色") {
                Label("紫色星光可优化，点运行中的方块可取消", systemImage: "sparkles").foregroundStyle(.indigo)
                Label("回填后 8 秒内点绿色箭头撤销", systemImage: "arrow.uturn.backward").foregroundStyle(.teal)
                Label("选择先对比或仅预览时，点橙色按钮查看", systemImage: "doc.on.doc").foregroundStyle(.orange)
            }
        case 6: MotionSettings(owner: owner)
        case 7:
            Section("本机累计") {
                LabeledContent("优化次数", value: "\(tally.attempts)")
                LabeledContent(
                    "模型成功率",
                    value: tally.attempts == 0
                        ? "—"
                        : String(format: "%.1f%%", Double(tally.successful) * 100 / Double(tally.attempts)))
                LabeledContent(
                    "平均请求用时",
                    value: tally.attempts == 0
                        ? "—" : String(format: "%.1f 秒", tally.elapsed / Double(tally.attempts)))
                LabeledContent("发起模型请求", value: "\(tally.calls) 次")
                LabeledContent("已报告的 Token", value: tally.reported == 0 ? "暂无数据" : tally.tokens.formatted())
            }
            Section {
                hint(
                    "仅保存累计数字。3.5 起按发出请求计数，旧记录按已收到的响应计数。成功率统计模型返回有效结果的比例，不含取消和本机预览。用量来自 \(tally.reported) 次带有用量信息的响应，实际收费以服务商为准。"
                )
                HStack {
                    Button("刷新") { tally = .current }
                    Button("清零…") { confirm = true }.confirmationDialog("清空本机使用统计？", isPresented: $confirm) {
                        Button("清零", role: .destructive) {
                            UserDefaults.standard.removeObject(forKey: Ledger.storage);
                            Metrics.update { $0 = Metrics() }; tally = .current
                        }
                    }
                }
            }
        case 9: V4Controls(owner: owner)
        case 10: RouteSettings(store: services)
        default:
            Section { CheckVersion() }
            Section {
                Label("轻改 \(QingGai.version)", systemImage: "sparkles").font(.title2.bold()).foregroundStyle(
                    .indigo)
                Text("在当前聊天里写清楚你真正想问的问题。")
                hint("轻改只更新草稿，发送由你决定。它是独立的 Mac 菜单栏工具。")
            }
            Section("第一次使用") {
                hint("按住星光拖动，单击优化。右键打开本次设置，组合优化模式、方式和上文。点「设为默认」并保存后才会影响以后的一键优化。")
                hint("如需授权，请在「常规设置 → 聊天联动」点「请求权限」，按 macOS 提示允许轻改访问聊天应用。")
            }
        }
    }
    func inverted(_ b: Binding<Bool>) -> Binding<Bool> {
        Binding(get: { !b.wrappedValue }, set: { b.wrappedValue = !$0 })
    }
}
