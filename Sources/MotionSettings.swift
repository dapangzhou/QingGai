import AppKit
import SwiftUI

struct MotionSettings: View {
    let owner: QingGai
    @AppStorage(PinStore.lockKey) var locked = false
    @AppStorage(PinStore.snapKey) var snapping = false
    @AppStorage(PinStore.savedKey) var position: Data?

    @AppStorage("mist.effects") var effects = 0
    @AppStorage("mist.tempo") var tempo = 1
    @AppStorage("mist.theme") var theme = 0
    @AppStorage("mist.density") var density = 1
    @AppStorage("mist.scale") var scale = 1
    @AppStorage("mist.noShine") var noShine = false
    @AppStorage("mist.noGlass") var noGlass = false
    @AppStorage("mist.noSeconds") var noSeconds = false
    @AppStorage("mist.noSuccess") var noSuccess = false
    @Environment(\.accessibilityReduceMotion) var reduced
    @Environment(\.accessibilityReduceTransparency) var opaque
    @AppStorage("mist.noSmart") var noSmart = false
    @AppStorage("mist.noTools") var noTools = false
    @AppStorage("mist.noFeedback") var noFeedback = false
    @State private var index = 0
    @State private var token = 0
    var settings: MistOptions {
        MistOptions(
            effects: effects, tempo: tempo, theme: theme, density: density, scale: scale, shine: !noShine,
            glass: !noGlass, seconds: !noSeconds, celebrate: !noSuccess, reduced: reduced, opaque: opaque,
            smart: !noSmart, tools: !noTools, feedback: !noFeedback)
    }
    func inverse(_ v: Binding<Bool>) -> Binding<Bool> {
        Binding(get: { !v.wrappedValue }, set: { v.wrappedValue = !$0 })
    }
    func picker(_ title: String, _ bind: Binding<Int>, _ names: [String]) -> some View {
        Picker(title, selection: bind) {
            ForEach(names.indices, id: \.self) { i in Text(names[i]).tag(i) }
        }.pickerStyle(.segmented)
    }
    var body: some View {
        Section {
            HStack {
                Label("液态玻璃星光", systemImage: "sparkles").font(.headline).foregroundStyle(.indigo)
                Spacer()
                Text("本机模拟 · 不读取聊天，不调用模型").font(.caption).foregroundStyle(.secondary)
            }
            MistDemo(index: index, token: token, settings: settings, snap: snapping)
                .frame(maxWidth: .infinity, minHeight: 152, maxHeight: 152)
            HStack(spacing: 5) {
                ForEach(0..<6, id: \.self) { i in
                    Button(["待机", "运行", "成功", "核对", "失败", "空稿"][i]) {
                        index = i; token += 1
                    }
                    .controlSize(.regular).buttonStyle(.bordered)
                    .tint(index == i ? Color.indigo : Color.secondary)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        Section("按钮与交互") {
            picker("星光大小", $scale, ["小巧", "标准", "大号"])
            HStack {
                Toggle("悬停工具栏", isOn: inverse($noTools))
                Spacer()
                Toggle("智能透明度", isOn: inverse($noSmart))
                Spacer()
                Toggle("拖动反馈", isOn: inverse($noFeedback))
            }
            Text("悬停 0.6 秒展开，按 Esc 收起。回填后 8 秒恢复星光，之后仍可按 ⌃⌥Z 还原。").font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        Section("悬浮位置") {
            HStack {
                Label(
                    position == nil ? "跟随输入框" : "已记住窗口内的位置",
                    systemImage: "arrow.up.and.down.and.arrow.left.and.right")
                Spacer()
                Button("重置悬浮位置") { owner.resetPosition() }
            }
            HStack {
                Toggle(
                    "锁定当前位置",
                    isOn: Binding(
                        get: { locked },
                        set: { value in
                            owner.ui.lock(value); locked = value
                        }))
                Spacer(minLength: 32)
                Toggle("边缘吸附", isOn: $snapping)
            }
            Text("左键按住星光或胶囊拖动，松开即保存。切换聊天和重启后仍会保留。重置会解除锁定。").font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        Section {
            picker("动画效果", $effects, ["完整", "简约", "关闭"])
            picker("动画速度", $tempo, ["舒缓", "标准", "快捷"])
            picker("气泡外观", $theme, ["跟随系统", "浅色", "深色"])
            picker("运行信息", $density, ["极简", "标准", "详细"])
        }
        Section {
            HStack {
                Toggle("单层流光", isOn: inverse($noShine))
                Spacer()
                Toggle("玻璃材质", isOn: inverse($noGlass))
            }
            HStack {
                Toggle("显示运行耗时", isOn: inverse($noSeconds))
                Spacer()
                Toggle("成功动画", isOn: inverse($noSuccess))
            }
            Button("恢复外观与交互默认设置") {
                effects = 0; tempo = 1; theme = 0; density = 1; scale = 1
                noGlass = false; noShine = false; noSeconds = false; noSuccess = false
                noSmart = false; noTools = false; noFeedback = false
            }
            Text("系统的减少动态效果与降低透明度设置优先。动画速度只影响显示，不改变模型的响应时间。").font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }.controlSize(.small)
    }
}
