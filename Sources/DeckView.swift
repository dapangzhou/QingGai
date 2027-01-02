import SwiftUI
import AppKit

private struct Frost: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView(); v.blendingMode = .behindWindow; v.state = .active; v.material = .popover
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
private struct DeckButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(Rectangle()).opacity(configuration.isPressed ? 0.62 : 1)
    }
}
@MainActor struct DeckView: View {
    @ObservedObject var model: ControlDeck
    @Environment(\.colorScheme) var scheme
    @Environment(\.accessibilityReduceTransparency) var solid
    @Environment(\.accessibilityReduceMotion) var noMotion
    @State private var hover: String?
    private var dark: Bool { scheme == .dark }
    private var accent: Color {
        dark ? Color(red: 0.72, green: 0.66, blue: 1) : Color(red: 0.33, green: 0.23, blue: 0.82)
    }
    private var wash: Color { dark ? Color.white.opacity(0.08) : Color.indigo.opacity(0.065) }
    private var plan: RunOptions { model.plan }
    private var state: DeckStatus { model.status }
    private var compareEnabled: Bool { model.alwaysCompare || plan.review }
    private var brand: LinearGradient {
        LinearGradient(
            colors: [Color(red: 0.48, green: 0.32, blue: 0.96), Color(red: 0.26, green: 0.33, blue: 0.89)],
            startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    private var motion: Animation? { noMotion ? nil : .easeOut(duration: 0.16) }
    private func icon(_ system: String, _ label: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: system).font(.system(size: 13, weight: .semibold)).frame(width: 26, height: 26)
                .background(hover == label ? wash : Color.clear, in: Circle()).foregroundStyle(.secondary)
        }.help(label).accessibilityLabel(label).onHover { hover = $0 ? label : nil }
    }
    private func title(_ s: String) -> some View {
        Text(s).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
    }
    private func small(_ s: String, _ symbol: String = "", action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if !symbol.isEmpty { Image(systemName: symbol).font(.system(size: 11, weight: .medium)) }
                Text(s).font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
            }.padding(.horizontal, 3).frame(minHeight: 24).foregroundStyle(
                hover == s ? accent : Color.primary.opacity(0.75))
        }.onHover { hover = $0 ? s : nil }
    }
    private var header: some View {
        HStack(spacing: 7) {
            if model.page == .main {
                Image(systemName: "sparkles").font(.system(size: 13, weight: .semibold)).foregroundStyle(
                    .white
                )
                .frame(width: 25, height: 25).background(brand, in: Circle())
                Text("轻改").font(.system(size: 15, weight: .semibold))
                Text("本次设置").font(.system(size: 10.5, weight: .medium)).foregroundStyle(accent)
                    .padding(.horizontal, 7).padding(.vertical, 3).background(
                        accent.opacity(0.09), in: Capsule())
                Spacer()
                icon("macwindow", "带入工作台", model.studio)
                icon("gearshape", "轻改设置", model.settings)
            } else {
                icon("chevron.left", "返回", model.escape)
                Text(model.page == .preview ? "本次上文" : "设为默认").font(.system(size: 15, weight: .semibold))
                Spacer()
            }
            icon("xmark", "关闭") { model.close() }
        }.frame(height: 43)
    }
    private func segments(
        _ values: [String], symbols: [String] = [], selected: Int, action: @escaping (Int) -> Void
    ) -> some View {
        HStack(spacing: 2) {
            ForEach(values.indices, id: \.self) { i in
                let active = i == selected
                Button(action: { withAnimation(motion) { action(i) } }) {
                    HStack(spacing: 4) {
                        if symbols.indices.contains(i) {
                            Image(systemName: symbols[i]).font(.system(size: 11.5, weight: .medium))
                        }
                        Text(values[i]).font(.system(size: 12.5, weight: active ? .semibold : .medium))
                            .lineLimit(1).minimumScaleFactor(0.76)
                    }.foregroundStyle(active ? accent : Color.primary.opacity(0.77))
                        .frame(maxWidth: .infinity, minHeight: 29)
                        .background(
                            active
                                ? (dark ? Color.white.opacity(0.14) : Color.white)
                                : hover == values[i] ? Color.primary.opacity(0.05) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 9)
                        )
                        .shadow(color: .black.opacity(active ? 0.07 : 0), radius: 1.8, y: 1)
                }.onHover { hover = $0 ? values[i] : nil }.accessibilityAddTraits(active ? .isSelected : [])
            }
        }.padding(3).background(wash, in: RoundedRectangle(cornerRadius: 12))
    }
    private var speeds: some View {
        VStack(alignment: .leading, spacing: 6) {
            title("优化模式")
            let modes: [Speed] = [.quick, .smart, .deep]
            segments(
                ["极速", "智能", "深度"], symbols: modes.map(\.symbol),
                selected: modes.firstIndex(of: plan.speed) ?? 1
            ) { i in model.change { $0.speed = modes[i] } }
            Text(
                plan.speed == .smart
                    ? "按问题难度调整改写程度 · 通常调用 1 次"
                    : plan.speed == .quick ? "精简润色，减少上文用量 · 通常调用 1 次" : "先改写再复核 · 最多调用 2 次"
            )
            .font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.86)
        }
    }
    private let symbols = [
        "sparkles", "scissors", "questionmark.bubble", "list.bullet", "magnifyingglass",
        "arrow.left.arrow.right", "pencil.tip", "lightbulb",
    ]
    private let notes = [
        "根据当前草稿判断适合的表达方式", "缩短冗余内容，保留原意", "明确问题和必要条件", "理清顺序和层次", "引导分析依据与局限", "统一比较标准和取舍", "保留创作空间和想象力",
        "采用容易理解的语言",
    ]
    private var styles: some View {
        VStack(alignment: .leading, spacing: 6) {
            title("优化方式")
            Button(action: {
                withAnimation(motion) {
                    model.expanded.toggle(); model.relayout()
                }
            }) {
                HStack(spacing: 8) {
                    Image(systemName: symbols[plan.style.rawValue]).foregroundStyle(accent).frame(width: 16)
                    Text(plan.style.name).fontWeight(.medium)
                    Spacer()
                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary).rotationEffect(.degrees(model.expanded ? 180 : 0))
                }.padding(.horizontal, 11).frame(height: 34).background(
                    wash, in: RoundedRectangle(cornerRadius: 10))
            }.help("选择本次优化方式")
            if model.expanded {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 4) {
                    ForEach(Style.allCases, id: \.rawValue) { style in
                        let active = plan.style == style
                        Button(action: {
                            withAnimation(motion) {
                                model.expanded = false; model.change { $0.style = style }
                            }
                        }) {
                            HStack(spacing: 6) {
                                Image(systemName: symbols[style.rawValue]).frame(width: 15)
                                Text(style.name).lineLimit(1).minimumScaleFactor(0.83)
                                Spacer(minLength: 1)
                                if active { Image(systemName: "checkmark").font(.caption.bold()) }
                            }.font(.system(size: 12.5)).padding(.horizontal, 8).frame(height: 30)
                                .foregroundStyle(active ? accent : Color.primary)
                                .background(
                                    active ? accent.opacity(0.13) : hover == style.name ? wash : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 8))
                        }.onHover { hover = $0 ? style.name : nil }.help(notes[style.rawValue])
                    }
                }
            }
        }
    }
    private var context: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                title("上下文"); Spacer()
                if !plan.baseline.enabled { Text("全局已关闭").font(.caption).foregroundStyle(.secondary) }
            }
            let choices = ContextChoice.allCases
            segments(choices.map(\.rawValue), selected: choices.firstIndex(of: plan.choice) ?? 2) { i in
                model.context(choices[i])
            }
            .disabled(!plan.baseline.enabled).opacity(plan.baseline.enabled ? 1 : 0.64)
            if plan.choice == .fixed {
                let list: [Scope] = [.one, .three, .five, .ten]
                segments(["1 轮", "3 轮", "5 轮", "10 轮"], selected: list.firstIndex(of: model.rounds) ?? 1) {
                    i in
                    model.rounds = list[i]; model.context(.fixed)
                }
            }
            if plan.history.enabled {
                Button(action: model.preview) {
                    HStack(spacing: 5) {
                        Image(systemName: "text.bubble").font(.system(size: 12))
                        Text(model.stale ? "重新预览本次上文" : "预览本次上文")
                        Spacer(minLength: 1)
                        Text(
                            model.history == nil
                                ? (plan.choice == .smart
                                    ? (plan.history.automatic ? "仅追问时引用" : "每次筛选") : plan.history.scope.label)
                                : model.chosen == 0 ? "仅草稿" : "已选 \(model.chosen) 轮"
                        )
                        .foregroundStyle(Color.primary.opacity(0.68)).font(.system(size: 11.5))
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                    }.foregroundStyle(accent).font(.system(size: 12, weight: .medium)).frame(height: 23)
                }.disabled(state.browsing)
            } else {
                Text("无聊天上文，可能带偏好和项目说明").font(.caption).foregroundStyle(.secondary).frame(height: 23)
                    .help("Shift 点星光同时排除聊天上文、表达偏好和项目说明。")
            }
        }
    }
    private var review: some View {
        Button(action: { withAnimation(motion) { model.change { $0.review.toggle() } } }) {
            HStack {
                Text("回填前先对比").font(.system(size: 13, weight: .medium))
                Spacer()
                if model.alwaysCompare {
                    Label("可在常规设置中关闭", systemImage: "lock.fill")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.85)
                }
                Capsule().fill(compareEnabled ? accent : Color.secondary.opacity(0.32)).frame(
                    width: 33, height: 20
                )
                .overlay(
                    Circle().fill(.white).shadow(color: .black.opacity(0.13), radius: 1, y: 1).frame(
                        width: 16, height: 16
                    ).offset(x: compareEnabled ? 6.5 : -6.5))
            }.frame(height: 24)
        }.disabled(model.alwaysCompare)
            .accessibilityValue(compareEnabled ? "已开启" : "已关闭")
            .help(model.alwaysCompare ? "已开启「总是先对比」，请在常规设置中关闭。" : "仅本次先查看改动，再决定是否回填。")
    }
    private var options: some View {
        VStack(alignment: .leading, spacing: 12) {
            if state.phase != nil {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(state.phase?.name ?? "").font(.headline)
                    Spacer()
                    Text("\(state.elapsed) 秒").monospacedDigit().foregroundStyle(.secondary)
                }.padding(.top, 12)
                Text(
                    (model.owner?.chosenSpeed.title ?? plan.speed.title) + " · "
                        + (model.owner?.chosenStyle.name ?? plan.style.name)
                )
                .font(.callout).foregroundStyle(.secondary)
                Text(state.phase?.canStop == true ? "取消后保留原稿，已发出的请求可能计入用量。" : "正在核对或回填，请稍候。").font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                if !state.failure.isEmpty {
                    HStack {
                        Text(state.failure).lineLimit(3).foregroundStyle(.red).font(.caption)
                        Spacer(); small("重试", "arrow.clockwise") { model.retry(true) }
                    }.padding(8).background(Color.red.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                }
                if state.pending || state.available {
                    HStack(spacing: 3) {
                        small(state.pending ? "待核对" : "对比", "square.split.2x1", action: model.compare)
                        Spacer(minLength: 2)
                        if state.retryOriginal != nil {
                            small("用原稿重试", "arrow.clockwise") { model.retry(false) }
                        }
                        if state.undo {
                            Spacer(minLength: 2); small("还原", "arrow.uturn.backward", action: model.undo)
                        }
                    }.padding(.horizontal, 7).padding(.vertical, 5).background(
                        wash, in: RoundedRectangle(cornerRadius: 10))
                }
                speeds
                styles
                context
                review
                if !model.hint.isEmpty {
                    Text(model.hint).font(.caption).foregroundStyle(model.stale ? Color.orange : accent)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }.padding(.vertical, 4)
    }

    private var previews: some View {
        VStack(alignment: .leading, spacing: 9) {
            if model.busy {
                HStack {
                    ProgressView().controlSize(.small); Text("正在本机筛选上文…")
                }
            } else if let history = model.history {
                if history.count == 0 {
                    Text(history.label).foregroundStyle(.secondary).padding(.top, 18)
                } else {
                    HStack {
                        title("已选 \(model.chosen) / \(history.count) 轮"); Spacer()
                        small("全选") { model.plan.mask?.selected = Set(history.turns.indices) }
                        small("清空") { model.plan.mask?.selected = [] }
                        small("恢复筛选") { model.plan.mask = TurnMask(history) }
                    }
                    ForEach(history.turns.indices, id: \.self) { i in
                        let turn = history.turns[i], included = plan.mask?.selected.contains(i) == true
                        VStack(alignment: .leading, spacing: 6) {
                            Button(action: {
                                if included {
                                    model.plan.mask?.selected.remove(i)
                                } else {
                                    model.plan.mask?.selected.insert(i)
                                }
                            }) {
                                HStack {
                                    Image(systemName: included ? "checkmark.square.fill" : "square")
                                        .foregroundStyle(accent)
                                    Text("第 \(i+1) 轮").fontWeight(.semibold)
                                    Spacer()
                                    Text(included ? "已选" : "已排除").font(.caption).foregroundStyle(.secondary)
                                }.frame(minHeight: 22)
                            }
                            Text("你").font(.caption.bold()).foregroundStyle(accent)
                            Text(verbatim: turn.user).fixedSize(horizontal: false, vertical: true)
                            if !turn.assistant.isEmpty {
                                Text("ChatGPT").font(.caption.bold()).foregroundStyle(accent)
                                Text(verbatim: turn.assistant).fixedSize(horizontal: false, vertical: true)
                            }
                        }.font(.system(size: 12)).padding(11).background(
                            wash, in: RoundedRectangle(cornerRadius: 12))
                    }
                }
                Text(model.chosen == 0 ? "未选中上文，本次仅改草稿。" : "仅使用已勾选的内容，不会保存为默认记录。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func pair(_ key: String, _ value: String) -> some View {
        HStack {
            Text(key).foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Text(value).fontWeight(.medium).multilineTextAlignment(.trailing)
        }.frame(maxWidth: .infinity)
    }
    private var summary: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("以后单击星光时使用以下设置").foregroundStyle(.secondary)
            VStack(spacing: 12) {
                pair("优化模式", plan.speed.title)
                pair("优化方式", plan.style.name)
                pair("上下文", plan.contextTitle)
                pair("回填前先对比", model.alwaysCompare ? "始终开启" : plan.review ? "开启" : "关闭")
            }.padding(13).background(wash, in: RoundedRectangle(cornerRadius: 12))
            Text(compareEnabled
                 ? "保存后将总是先对比，可在常规设置中关闭。上文和本次勾选不会保存。"
                 : "只保存这四项偏好。上文内容与本次勾选不会保存。").font(.caption).foregroundStyle(.secondary).fixedSize(
                horizontal: false, vertical: true)
        }.padding(.top, 6)
    }
    private func mainButton(
        _ name: String, _ symbol: String, enabled: Bool = true, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                Text(name).lineLimit(1).minimumScaleFactor(0.85)
            }.font(.system(size: 13.5, weight: .semibold)).foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(brand, in: RoundedRectangle(cornerRadius: 12))
        }.opacity(enabled ? 1 : 0.43).disabled(!enabled)
    }
    @ViewBuilder private var footer: some View {
        if model.page == .save {
            HStack(spacing: 20) {
                small("取消", action: model.escape).frame(width: 68)
                mainButton("保存默认设置", "checkmark", action: model.save)
            }.padding(.bottom, 9)
        } else if model.page == .preview {
            if !model.compact {
                Label("本机预览，尚未提交模型", systemImage: "lock").font(.caption).foregroundStyle(.secondary)
            }
            mainButton("返回优化设置", "chevron.left", action: model.escape).padding(.bottom, 7)
        } else {
            if let p = state.phase {
                mainButton(
                    p.canStop ? "取消优化" : "请稍候", p.canStop ? "stop.fill" : "clock", enabled: p.canStop,
                    action: model.execute)
            } else if state.browsing {
                mainButton("定位输入框", "text.cursor", action: model.focus)
            } else if state.pending {
                mainButton("查看待核对改动", "square.split.2x1", action: model.compare)
            } else {
                mainButton(
                    state.empty ? "请先输入草稿" : model.stale ? "请重新预览上文" : state.undo ? "再次优化" : "开始优化",
                    "sparkles", enabled: model.canRun, action: model.execute)
            }
            if !model.compact {
                HStack(spacing: 5) {
                    if state.phase == nil { small("设为默认") { model.show(.save) } }
                    Spacer(minLength: 1)
                    small(state.locked ? "解锁" : "锁定", state.locked ? "lock.open" : "lock", action: model.lock)
                    small("恢复位置", "arrow.uturn.backward", action: model.reset)
                }
            }
        }
    }
    var body: some View {
        VStack(spacing: 7) {
            header
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 8) {
                    switch model.page {
                    case .main: options.frame(maxWidth: .infinity, alignment: .leading)
                    case .save: summary
                    case .preview: previews
                    }
                    if model.compact && model.page == .main && state.phase == nil {
                        HStack {
                            small("设为默认") { model.show(.save) }; Spacer();
                            small(state.locked ? "解锁" : "锁定", action: model.lock);
                            small("恢复位置", action: model.reset)
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 1)
            }.scrollBounceBehavior(.basedOnSize).id(model.page)
            footer
        }.padding(.horizontal, 16).padding(.top, 5).padding(.bottom, 9)
            .font(.system(size: 13)).buttonStyle(DeckButton()).tint(accent)
            .background {
                ZStack {
                    if !solid { Frost() }
                    LinearGradient(
                        colors: dark
                            ? [
                                Color(red: 0.15, green: 0.15, blue: 0.22),
                                Color(red: 0.09, green: 0.09, blue: 0.13),
                            ]
                            : [
                                Color(red: 0.975, green: 0.969, blue: 1),
                                Color(red: 0.99, green: 0.992, blue: 1),
                            ], startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                    .opacity(solid ? 1 : 0.89)
                    RadialGradient(
                        colors: [accent.opacity(0.065), .clear], center: .topLeading, startRadius: 8,
                        endRadius: 218)
                }
            }.clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(
                    dark ? Color.white.opacity(0.22) : Color.indigo.opacity(0.15), lineWidth: 1
                ).allowsHitTesting(false))
    }
}
