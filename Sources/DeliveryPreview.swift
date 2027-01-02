import SwiftUI

// The overview reads exactly the frozen, outbound fields. Never look up a live
// preference, unmask the payload, or derive the receiver from the target style.
struct DeliveryOverview {
    let body, profile, supplement: String
    let material: Bool
    let packet: Delivery
    let selectedOnly: Bool
    init(_ packet: Delivery, selection: Bool) {
        self.packet = packet
        let parts = Material(packet.envelope.body)
        body = parts.masked
        material = parts.hasParts
        profile = packet.guide.frozenProfile ?? ""
        supplement = packet.supplemental
        selectedOnly = selection
    }
    var route: String { packet.main.receiver + "  /  " + packet.main.model }
    var review: String? {
        if packet.cap == 1 { return nil }
        return packet.needsReviewConfirm
            ? packet.review.receiver + "  /  " + packet.review.model + "（含初稿）"
            : "同一模型，必要时附上初稿"
    }
    var privacy: String {
        var labels = [packet.mode.name]
        if packet.privacy.isolated && packet.mode != .isolated { labels.append("完全隔离") }
        if packet.privacy.enhanced && packet.mode != .enhanced { labels.append("隐私增强") }
        if packet.envelope.masked { labels.append("正文已脱敏") }
        if material { labels.append("原文材料留在本机") }
        return labels.joined(separator: " · ")
    }
    var context: String {
        let history = packet.history.count == 0 ? "无上文" : "上文 \(packet.history.count) 轮"
        let attachments = profile.isEmpty && supplement.isEmpty ? "无偏好或项目资料" : "含偏好或项目资料"
        return (selectedOnly ? "选区  ·  " : "") + history + "  ·  " + attachments
    }
}

struct PayloadSheet: View {
    let text: String
    let overview: DeliveryOverview
    let dismiss: () -> Void, accept: () -> Void
    var returnAction: (() -> Void)? = nil
    var localStar = false
    var excludeHistory: (() -> Void)? = nil
    @State var full = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("发送前预览").font(.title2.bold())
                Text("尚未发送").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Picker("预览类型", selection: $full) {
                    Text("发送概览").tag(false)
                    Text("完整请求").tag(true)
                }.pickerStyle(.segmented).labelsHidden().frame(width: 176)
            }
            if full {
                Text("显示第一次请求的地址与内容，省略认证信息。复核时会附加本次初稿。")
                    .font(.callout).foregroundStyle(.secondary)
            }
            ScrollView {
                Group {
                    if full {
                        Text(verbatim: text).font(.system(size: 12, design: .monospaced))
                    } else {
                        overviewBody
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled).padding(15)
            }.background(.background, in: RoundedRectangle(cornerRadius: 12)).id(full)
            if returnAction != nil {
                Text("「优化并复制返回」会在来源可核对时临时复制 60 秒并切回聊天。请核对窗口和选区后手动按 ⌘V。")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            } else if localStar {
                Text("工作台仍在前台且内容未变时，改写会填回原处，可撤销。").font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                Button("返回编辑", action: dismiss).keyboardShortcut(.cancelAction)
                if let excludeHistory { Button("排除上文，返回编辑", action: excludeHistory) }
                Spacer()
                if let returnAction {
                    Button(localStar ? "填回草稿" : "仅优化", action: accept)
                    Button("优化并复制返回", action: returnAction).buttonStyle(.borderedProminent)
                } else {
                    Button(localStar ? "确认优化并填回工作台" : "确认并优化", action: accept)
                        .buttonStyle(.borderedProminent)
                }
            }
        }.padding(20).frame(width: 610, height: 460)
            .background(Color(nsColor: .windowBackgroundColor)).tint(.indigo)
    }
    private var overviewBody: some View {
        let p = overview.packet
        return VStack(alignment: .leading, spacing: 11) {
            HStack {
                Label(p.speed.title, systemImage: "sparkles").font(.headline).foregroundStyle(.indigo)
                Text("最多 \(p.cap) 次").fontWeight(.medium)
                Spacer()
                Text("目标环境 · " + p.guide.target).foregroundStyle(.secondary)
            }
            info("发送至", overview.route)
            if let review = overview.review { info("可能复核", review) }
            info("隐私", overview.privacy)
            info("附带内容", overview.context)
            Divider()
            Text("本次正文").font(.headline)
            Text(verbatim: overview.body).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            if !overview.profile.isEmpty {
                section("匹配的表达偏好", overview.profile)
            }
            if !overview.supplement.isEmpty {
                section("附加的偏好或项目要求", overview.supplement)
            }
            ForEach(p.history.turns.indices, id: \.self) { i in
                let turn = p.history.turns[i]
                section("第 \(i + 1) 轮上文", "你\n" + turn.user + "\n\n助手\n" + turn.assistant)
            }
            Text("系统编辑规则与请求格式可在「完整请求」中核对。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
    private func info(_ title: String, _ content: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title).frame(width: 60, alignment: .leading).foregroundStyle(.secondary)
            Text(verbatim: content).fixedSize(horizontal: false, vertical: true)
        }
    }
    @ViewBuilder private func section(_ title: String, _ content: String) -> some View {
        Divider()
        Text(title).font(.headline)
        Text(verbatim: content).fixedSize(horizontal: false, vertical: true)
    }
}
