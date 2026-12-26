import SwiftUI

struct Palette {
    var dark: Bool
    var page: Color { Color(hex: dark ? 0x15161d : 0xf6f7fb) }
    var card: Color { Color(hex: dark ? 0x20212b : 0xffffff) }
    var field: Color { Color(hex: dark ? 0x2d2e3c : 0xf0f1f7) }
    var text: Color { Color(hex: dark ? 0xf2f2fb : 0x202139) }
    var faint: Color { Color(hex: dark ? 0xb0b4c8 : 0x6b7088) }
    var brand: Color { Color(hex: dark ? 0xb4a7ff : 0x5c4bea) }
    var purple: Color { Color(hex: 0x6554ee) }
    var line: Color { Color(hex: dark ? 0xffffff : 0x292452, 0.10) }
}
extension View {
    func tile(_ c: Palette, _ radius: CGFloat = 16) -> some View {
        self.background(c.card, in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(c.line, lineWidth: 0.9))
    }
}
struct HueButton: ButtonStyle {
    var selected = false
    var value: Palette
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.background(
            selected ? value.brand.opacity(0.1) : value.faint.opacity(hovering ? 0.10 : 0.0),
            in: RoundedRectangle(cornerRadius: 9)
        )
        .contentShape(Rectangle()).opacity(configuration.isPressed ? 0.64 : 1).onHover { hovering = $0 }
    }
}
struct TopBar: View {
    @Bindable var m: Playback
    let c: Palette
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "sparkles").font(.system(size: 17, weight: .semibold)).frame(
                width: 31, height: 31
            ).foregroundColor(.white)
                .background(
                    LinearGradient(
                        colors: [Color(hex: 0x9881fc), Color(hex: 0x5a48ed)], startPoint: .topLeading,
                        endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 9))
            Text("轻改").font(.system(size: 17, weight: .bold))
            Text("3.1").font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundStyle(c.brand)
                .padding(.horizontal, 7).padding(.vertical, 3).background(
                    c.brand.opacity(0.11), in: Capsule()
                ).padding(.leading, -6)
            Rectangle().fill(c.line).frame(width: 1, height: 17)
            Text("动画实验室").font(.system(size: 16, weight: .medium))
            Spacer()
            Label("本机模拟", systemImage: "lock.shield").font(.system(size: 12, weight: .medium))
                .foregroundStyle(c.faint).help("只使用预设内容，不联网，不读取聊天")
            Rectangle().fill(c.line).frame(width: 1, height: 20)
            HStack(spacing: 2) {
                ForEach(0..<3, id: \.self) { i in
                    Button {
                        m.choices.theme = i
                    } label: {
                        Image(systemName: ["circle.lefthalf.filled", "sun.max", "moon"][i]).font(
                            .system(size: 13, weight: .medium)
                        )
                        .frame(width: 31, height: 25).foregroundStyle(
                            m.choices.theme == i ? c.brand : c.faint
                        )
                        .background(
                            m.choices.theme == i ? c.card : Color.clear, in: RoundedRectangle(cornerRadius: 7)
                        )
                        .contentShape(Rectangle())
                    }.help(["跟随系统", "浅色模式", "深色模式"][i]).accessibilityLabel(["跟随系统", "浅色模式", "深色模式"][i])
                }
            }.padding(3).background(c.field, in: RoundedRectangle(cornerRadius: 9))
            Button {
                m.showAppearance.toggle()
            } label: {
                Image(systemName: "slider.horizontal.3").font(.system(size: 15, weight: .medium))
                    .foregroundStyle(m.showAppearance ? c.brand : c.text).frame(width: 32, height: 32)
                    .background(c.field, in: RoundedRectangle(cornerRadius: 9))
            }.accessibilityLabel("外观与动画").help("外观与动画")
        }.buttonStyle(.plain).padding(.leading, 92).padding(.trailing, 22).frame(height: 62)
    }
}
struct StageHint: View {
    let m: Playback
    let c: Palette
    var tip: String {
        if m.empty { return "点「写入示例」查看星光出现" }
        switch m.phase {
        case .done, .undoable: return "点击绿色图标还原示例"
        case .manual: return "点击胶囊核对改动"
        case .idle: return "点击星光开始模拟"
        case .error: return "点击胶囊重试"
        case .check, .write: return "正在模拟本地回填"
        case .restored, .restoring, .cancelled: return m.phase.name
        default:
            if m.choices.density != 1 { return "点击右侧方块停止模拟" }
            return "悬停查看详情，点击方块停止"
        }
    }
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "cursorarrow").font(.system(size: 10, weight: .semibold))
            Text(tip).font(.system(size: 12, weight: .medium))
        }.foregroundStyle(c.dark ? Color.white.opacity(0.82) : Color(hex: 0x3a4265))
            .padding(.vertical, 7).padding(.horizontal, 13).background(c.card.opacity(0.54), in: Capsule())
            .allowsHitTesting(false)
    }
}
struct MockInput: View {
    let m: Playback
    let c: Palette
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(m.previewText)
                .foregroundStyle(m.empty ? c.faint : c.text).font(.system(size: 14)).lineSpacing(3).frame(
                    maxWidth: .infinity, minHeight: 41, alignment: .topLeading)
            HStack(spacing: 16) {
                Image(systemName: "plus")
                Spacer()
                Image(systemName: "mic")
                Image(systemName: "arrow.up").font(.system(size: 14, weight: .bold)).foregroundStyle(c.card)
                    .frame(width: 29, height: 29).background(c.text, in: Circle())
            }.font(.system(size: 16, weight: .medium)).foregroundStyle(c.text)
        }
        .padding(.horizontal, 19).padding(.top, 18).padding(.bottom, 12)
        .background(c.card.opacity(0.94), in: RoundedRectangle(cornerRadius: 23)).overlay(
            RoundedRectangle(cornerRadius: 23).stroke(c.line)
        )
        .shadow(color: .black.opacity(0.07), radius: 12, y: 6)
        .allowsHitTesting(false)
    }
}
struct StudioStage: View {
    @Bindable var m: Playback
    let c: Palette
    var body: some View {
        ZStack {
            Landscape(style: m.style, dark: c.dark).equatable()
            VStack {
                HStack {
                    HStack(spacing: 1) {
                        ForEach(0..<2, id: \.self) { i in
                            let on = m.zoomed == (i == 0)
                            Button {
                                m.zoomed = i == 0; if m.empty { m.idle() }
                            } label: {
                                Label(
                                    i == 0 ? "动效特写" : "输入框实景",
                                    systemImage: i == 0 ? "viewfinder" : "text.bubble"
                                )
                                .font(.system(size: 12, weight: on ? .semibold : .regular))
                                .foregroundStyle(on ? c.text : c.faint)
                                .padding(.horizontal, 12).frame(height: 29).background(
                                    on ? c.card : Color.clear, in: RoundedRectangle(cornerRadius: 8)
                                ).contentShape(Rectangle())
                            }
                        }
                    }.padding(3).background(c.card.opacity(0.58), in: RoundedRectangle(cornerRadius: 11))
                    Spacer()
                    if m.zoomed {
                        HStack(spacing: 4) {
                            Button {
                                m.zoom = max(1, m.zoom - 0.5)
                            } label: {
                                Image(systemName: "minus").frame(width: 21, height: 27)
                            }.disabled(m.zoom <= 1).accessibilityLabel("缩小")
                            Text(String(format: "%.1f×", m.zoom)).monospacedDigit().frame(width: 36)
                            Button {
                                m.zoom = min(2.5, m.zoom + 0.5)
                            } label: {
                                Image(systemName: "plus").frame(width: 21, height: 27)
                            }.disabled(m.zoom >= 2.5).accessibilityLabel("放大")
                        }.padding(.horizontal, 5).padding(.vertical, 3).background(
                            c.card.opacity(0.64), in: RoundedRectangle(cornerRadius: 10))
                    } else {
                        Button {
                            m.idle(!m.empty)
                        } label: {
                            Text(m.empty ? "写入示例" : "清空示例").padding(.horizontal, 11).frame(height: 31)
                                .background(c.card.opacity(0.63), in: RoundedRectangle(cornerRadius: 9))
                        }
                    }
                }.font(.system(size: 12, weight: .medium)).buttonStyle(.plain)
                Spacer()
                StageHint(m: m, c: c)
            }.padding(18)
            if m.zoomed {
                OrbBridge(clock: m, dark: c.dark).frame(height: 158)
            } else {
                VStack(spacing: -8) {
                    OrbBridge(clock: m, dark: c.dark).frame(height: 78).zIndex(1)
                    MockInput(m: m, c: c)
                }.frame(maxWidth: 545).padding(.horizontal, 44).offset(y: -10)
            }
        }.clipShape(RoundedRectangle(cornerRadius: 18)).overlay(
            RoundedRectangle(cornerRadius: 18).stroke(c.line, lineWidth: 0.8).allowsHitTesting(false))
    }
}
struct Seekbar: View {
    let m: Playback
    let c: Palette
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let t = w * m.progress / m.plan.end
            ZStack(alignment: .leading) {
                Capsule().fill(c.faint.opacity(0.16)).frame(height: 5)
                Capsule().fill(
                    LinearGradient(
                        colors: [Color(hex: 0x8b5cf6), Color(hex: 0x5778ef), Color(hex: 0x39bdd2)],
                        startPoint: .leading, endPoint: .trailing)
                ).frame(width: max(0, t), height: 5)
                ForEach([0.82, m.currentRun.reviewStart, m.plan.finish], id: \.self) { s in
                    if s > 0 && s < m.plan.end {
                        Circle().fill(c.card).frame(width: 3, height: 3).offset(x: w * s / m.plan.end - 1.5)
                    }
                }
                Circle().fill(c.card).overlay(Circle().stroke(c.brand, lineWidth: 2.6)).frame(
                    width: 12, height: 12
                ).shadow(color: c.purple.opacity(0.19), radius: 3, y: 1).offset(x: max(0, min(w - 12, t - 6)))
            }.frame(width: w, height: 26, alignment: .leading).contentShape(Rectangle()).gesture(
                DragGesture(minimumDistance: 0).onChanged { v in
                    m.beginSeek(); m.seek(unit(v.location.x / w) * m.plan.end)
                }.onEnded { _ in m.endSeek() })
        }.frame(height: 26).help("拖动回看任意阶段，包含完成后的停留时间")
    }
}
struct Player: View {
    @Bindable var m: Playback
    let c: Palette
    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                ForEach(Run.allCases, id: \.self) { s in
                    Button {
                        m.replay(s)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: ["bolt", "square.3.layers.3d", "hourglass"][s.rawValue])
                            Text(s.name);
                            Text("\(Int(s.duration))s").font(
                                .system(size: 11, weight: .medium, design: .rounded)
                            ).opacity(0.78)
                        }.font(.system(size: 12.5, weight: .medium)).padding(.horizontal, 11).frame(
                            height: 32
                        )
                        .foregroundStyle(m.currentRun == s ? c.brand : c.faint)
                        .overlay(
                            RoundedRectangle(cornerRadius: 9).stroke(
                                m.currentRun == s ? c.brand.opacity(0.30) : c.line))
                    }.buttonStyle(HueButton(selected: m.currentRun == s, value: c))
                }
                Spacer()
                Button {
                    m.choices.slow.toggle()
                } label: {
                    Text("0.5×").font(.system(size: 13, weight: .semibold, design: .rounded)).frame(
                        width: 49, height: 31
                    ).foregroundStyle(m.choices.slow ? c.brand : c.faint)
                }.buttonStyle(HueButton(selected: m.choices.slow, value: c)).help("半速播放")
                Button {
                    m.looping.toggle(); if m.looping && m.atEnd { m.replay() }
                } label: {
                    Image(systemName: "repeat").font(.system(size: 15, weight: .semibold)).frame(
                        width: 36, height: 31
                    ).foregroundStyle(m.looping ? c.brand : c.faint)
                }.buttonStyle(HueButton(selected: m.looping, value: c)).help("循环播放").accessibilityLabel(
                    "循环播放")
            }
            HStack(spacing: 14) {
                Button {
                    m.toggle()
                } label: {
                    Image(systemName: m.playing ? "pause.fill" : "play.fill").foregroundStyle(.white).font(
                        .system(size: 14, weight: .bold)
                    )
                    .frame(width: 37, height: 37).background(c.purple, in: Circle())
                }.buttonStyle(.plain).keyboardShortcut(.space, modifiers: []).help("空格键播放或暂停")
                    .accessibilityLabel(m.playing ? "暂停" : "播放")
                Button {
                    m.replay()
                } label: {
                    Image(systemName: "arrow.counterclockwise").font(.system(size: 15, weight: .medium))
                        .foregroundStyle(c.faint).frame(width: 22, height: 30)
                }.buttonStyle(.plain).help("从头重播").accessibilityLabel("重播")
                Seekbar(m: m, c: c)
                Text(String(format: "%.1f / %.1f s", m.progress, m.plan.end)).monospacedDigit().font(
                    .system(size: 11.5, weight: .medium, design: .rounded)
                ).foregroundStyle(c.faint).frame(width: 92, alignment: .trailing).help("当前播放时间与总时长，包含结果展示")
            }
        }.padding(.horizontal, 20).padding(.vertical, 17).tile(c)
    }
}
struct SidePanel: View {
    @Bindable var m: Playback
    let c: Palette
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("动效方案").font(.system(size: 15, weight: .semibold))
                Spacer()
                Text("按 1 / 2 / 3 切换").font(.system(size: 11)).foregroundStyle(c.faint)
            }.padding(.bottom, 1)
            VStack(spacing: 9) {
                ForEach(Look.allCases, id: \.self) { s in
                    let on = m.style == s
                    Button {
                        m.style = s
                    } label: {
                        HStack(spacing: 11) {
                            Swatch(style: s)
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 6) {
                                    Text(s.letter).font(.system(size: 13, weight: .bold, design: .rounded))
                                        .foregroundStyle(on ? c.brand : c.faint)
                                    Text(s.name).font(.system(size: 13.5, weight: .semibold))
                                }
                                Text(s.note).font(.system(size: 11.5)).foregroundStyle(c.faint).fixedSize()
                            }
                            Spacer(minLength: 0)
                            if on {
                                Image(systemName: "checkmark.circle.fill").font(.system(size: 15))
                                    .foregroundStyle(c.brand)
                            } else {
                                Circle().stroke(c.faint.opacity(0.35)).frame(width: 14, height: 14)
                            }
                        }.frame(maxWidth: .infinity, minHeight: 68, maxHeight: 83).padding(.horizontal, 12)
                            .background(
                                on ? c.brand.opacity(0.075) : c.field.opacity(0.36),
                                in: RoundedRectangle(cornerRadius: 12)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12).stroke(
                                    on ? c.brand.opacity(0.93) : c.line, lineWidth: on ? 1.5 : 0.75)
                            )
                            .contentShape(Rectangle())
                    }.keyboardShortcut(KeyEquivalent(Character(String(s.rawValue + 1))), modifiers: [])
                        .buttonStyle(.plain)
                }
            }
            Rectangle().fill(c.line).frame(height: 1).padding(.vertical, 2)
            HStack {
                Text("状态模拟").font(.system(size: 15, weight: .semibold))
                Spacer()
                Button {
                    m.idle()
                } label: {
                    Label("待机", systemImage: "sparkles").font(.system(size: 12, weight: .medium))
                        .foregroundStyle(c.brand)
                }.buttonStyle(.plain)
            }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(Outcome.allCases, id: \.self) { o in
                    Button {
                        m.outcome(o)
                    } label: {
                        let tint = [0x13b486, 0xe79621, 0xf06976, 0x74839f, 0x7169db][o.rawValue]
                        HStack(spacing: 7) {
                            Image(systemName: o.icon).font(.system(size: 14, weight: .medium))
                                .foregroundStyle(Color(hex: tint))
                            Text(o.name).font(.system(size: 12.5, weight: .medium))
                        }.frame(maxWidth: .infinity).frame(height: 39).background(
                            c.field.opacity(0.75), in: RoundedRectangle(cornerRadius: 9))
                    }.buttonStyle(HueButton(value: c)).help("模拟" + o.name)
                }
                Button {
                    m.replay()
                } label: {
                    Label("重试", systemImage: "arrow.clockwise").font(.system(size: 12.5, weight: .medium))
                        .frame(maxWidth: .infinity).frame(height: 39).background(
                            c.field.opacity(0.75), in: RoundedRectangle(cornerRadius: 9))
                }.buttonStyle(HueButton(value: c))
            }
            Spacer(minLength: 0)
            Button {
                m.showAppearance = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "slider.horizontal.3").foregroundStyle(c.brand)
                    Text("外观与动画").font(.system(size: 13, weight: .medium))
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(c.faint)
                }.padding(.horizontal, 12).frame(height: 40).overlay(
                    RoundedRectangle(cornerRadius: 10).stroke(c.line))
            }.buttonStyle(HueButton(value: c))
        }.padding(19).frame(width: 292).tile(c)
    }
}
struct AppearanceSheet: View {
    @Bindable var m: Playback
    let c: Palette
    func row(_ label: String, _ binding: Binding<Int>, _ names: [String]) -> some View {
        HStack {
            Text(label)
            Spacer()
            Picker(label, selection: binding) {
                ForEach(names.indices, id: \.self) { i in Text(names[i]).tag(i) }
            }.labelsHidden().pickerStyle(.segmented).frame(width: 242)
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text("外观与动画").font(.title3.bold())
                Spacer()
                Button("完成") { m.showAppearance = false }.keyboardShortcut(.defaultAction)
            }
            OrbBridge(clock: m, dark: c.dark).frame(height: 88).background(
                Landscape(style: m.style, dark: c.dark)
            ).clipShape(RoundedRectangle(cornerRadius: 12))
            row("动画效果", $m.choices.effects, ["完整", "简约", "关闭"])
            row("动画速度", $m.choices.tempo, ["舒缓", "标准", "快捷"])
            row("窗口外观", $m.choices.theme, ["跟随系统", "浅色", "深色"])
            row("运行信息", $m.choices.density, ["极简", "标准", "详细"])
            row("待机按钮大小", $m.choices.scale, ["小", "标准", "大"])
            Divider()
            HStack(spacing: 40) {
                VStack(alignment: .leading, spacing: 13) {
                    Toggle("流光效果", isOn: $m.choices.shine)
                    Toggle("玻璃材质", isOn: $m.choices.glass)
                }
                VStack(alignment: .leading, spacing: 13) {
                    Toggle("显示运行耗时", isOn: $m.choices.seconds)
                    Toggle("成功动画", isOn: $m.choices.celebrate)
                }
            }.toggleStyle(.switch).controlSize(.small)
            Text(m.reduced || m.opaque ? "正在遵循系统的减少动态效果或降低透明度设置。" : "仅保存到动画实验室。系统的减少动态效果和降低透明度设置优先。")
                .font(.callout).foregroundStyle(c.faint).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("恢复默认") { m.updateDefaults() }
                Spacer()
                Button("重播预览") { m.replay() }
            }
        }.padding(24).frame(width: 464).background(c.page).foregroundStyle(c.text).tint(c.purple)
    }
}
struct Studio: View {
    @Bindable var m: Playback
    @Environment(\.colorScheme) var system
    var body: some View {
        let dark = m.choices.theme == 2 || (m.choices.theme == 0 && system == .dark)
        let c = Palette(dark: dark)
        VStack(spacing: 0) {
            TopBar(m: m, c: c)
            HStack(alignment: .top, spacing: 16) {
                VStack(spacing: 14) {
                    StudioStage(m: m, c: c).frame(maxWidth: .infinity, maxHeight: .infinity)
                    Player(m: m, c: c)
                }
                SidePanel(m: m, c: c)
            }.padding(.horizontal, 20).padding(.bottom, 20)
        }.frame(minWidth: 952, minHeight: 654)
            .foregroundStyle(c.text).background(c.page).tint(c.purple)
            .sheet(isPresented: $m.showAppearance) {
                AppearanceSheet(m: m, c: c).environment(\.colorScheme, dark ? .dark : .light)
            }
            .sheet(isPresented: $m.showReview) {
                VStack(alignment: .leading, spacing: 16) {
                    Text("核对改动").font(.title2.bold())
                    Text("模拟新增了一项限制，确认后只会更新样机中的文字。").foregroundStyle(c.faint)
                    VStack(alignment: .leading, spacing: 7) {
                        Text("原稿").font(.headline)
                        Text(Playback.original)
                    }.padding(16).frame(maxWidth: .infinity, alignment: .leading).tile(c, 10)
                    VStack(alignment: .leading, spacing: 7) {
                        Text("待确认").font(.headline)
                        Text(Playback.edited) + Text(Playback.addedLimit).foregroundColor(.orange)
                    }.padding(16).frame(maxWidth: .infinity, alignment: .leading).tile(c, 10)
                    HStack {
                        Button("保留原稿") {
                            m.showReview = false; m.idle()
                        }.keyboardShortcut(.cancelAction)
                        Spacer()
                        Button("模拟回填") {
                            m.showReview = false; m.outcome(.success, approved: true)
                        }.buttonStyle(.borderedProminent)
                    }
                }.padding(25).frame(width: 455).background(c.page).foregroundStyle(c.text).environment(
                    \.colorScheme, dark ? .dark : .light)
            }.environment(\.colorScheme, dark ? .dark : .light).ignoresSafeArea()
    }
}
