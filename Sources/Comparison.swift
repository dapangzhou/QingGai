import AppKit

enum Changes {
    static func mark(_ lhs: String, _ rhs: String) -> (IndexSet, IndexSet) {
        let a = Array(lhs), b = Array(rhs)
        var removed = IndexSet(), added = IndexSet()
        // Without a common character the minimal edit is a full replacement.
        if a.count + b.count <= 3200 {
            if min(a.count, b.count) >= 256 && Set(a).isDisjoint(with: b) {
                return (IndexSet(integersIn: a.indices), IndexSet(integersIn: b.indices))
            }
            for change in b.difference(from: a) {
                switch change {
                case .insert(let i, _, _): added.insert(i)
                case .remove(let i, _, _): removed.insert(i)
                }
            }
        } else {
            var start = 0, end = 0
            while start < min(a.count, b.count) && a[start] == b[start] { start += 1 }
            while end < min(a.count, b.count) - start && a[a.count - end - 1] == b[b.count - end - 1] {
                end += 1
            }
            removed.insert(integersIn: start..<(a.count - end))
            added.insert(integersIn: start..<(b.count - end))
        }
        return (removed, added)
    }
    static func render(_ s: String, _ marked: IndexSet, _ removed: Bool) -> NSAttributedString {
        let style = NSMutableParagraphStyle(); style.lineSpacing = 4
        let text = NSMutableAttributedString(
            string: s,
            attributes: [
                .foregroundColor: NSColor.labelColor, .paragraphStyle: style,
                .font: NSFont.systemFont(ofSize: 14),
            ])
        var offsets = [0]
        for c in s { offsets.append(offsets.last! + c.utf16.count) }
        for range in marked.rangeView {
            let r = NSRange(
                location: offsets[range.lowerBound],
                length: offsets[range.upperBound] - offsets[range.lowerBound])
            text.addAttribute(
                .backgroundColor,
                value: (removed ? NSColor.systemRed : NSColor.systemGreen).withAlphaComponent(0.18), range: r)
            if removed {
                text.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: r)
            }
        }
        return text
    }
}

@MainActor final class Comparison: NSObject {
    enum Decision { case keep, copy, paste, restore, studio }
    let items: [Revision], reasons: [String], review: Bool
    let popup = NSPopUpButton(), left = NSTextView(), right = NSTextView()
    let a = NSTextField(labelWithString: ""), b = NSTextField(labelWithString: "")
    var selected: Revision { items[max(0, popup.indexOfSelectedItem)] }
    init(_ items: [Revision], reasons: [String] = [], review: Bool = false) {
        self.items = items; self.reasons = reasons; self.review = review
    }
    @objc func render() {
        let r = selected
        a.stringValue = "原稿  ·  \(r.before.count) 字　　红色为删去的部分"
        b.stringValue = "改写  ·  \(r.after.count) 字　　绿色为新增的部分"
        let (lost, gained) = Changes.mark(r.before, r.after)
        left.textStorage?.setAttributedString(Changes.render(r.before, lost, true))
        right.textStorage?.setAttributedString(Changes.render(r.after, gained, false))
        left.scrollToBeginningOfDocument(nil); right.scrollToBeginningOfDocument(nil)
    }
    func run(writable: Bool = true) -> Decision {
        let alert = NSAlert()
        alert.messageText = review ? (reasons.isEmpty ? "确认改写结果" : "请先核对关键条件") : "对比与还原"
        alert.informativeText =
            review
            ? (reasons.isEmpty ? "原稿尚未替换，确认后只会填入输入框。" : reasons.joined(separator: "\n"))
            : "选择最近 10 分钟内的版本。还原原稿或使用改写，都不会发送聊天。"
        if !reasons.isEmpty { alert.alertStyle = .warning }
        let height = min(300, max(132, (NSScreen.main?.visibleFrame.height ?? 750) - 435))
        let width = min(756, max(432, (NSScreen.main?.visibleFrame.width ?? 1100) - 200))
        let base = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height + 70))
        popup.frame = CGRect(x: 0, y: height + 38, width: width, height: 28)
        for (i, item) in items.enumerated() {
            popup.addItem(
                withTitle:
                    "\(i==0 ? (review ? "待确认":"最近一次"):"往前第 \(i+1) 次")    ·    \(item.at.formatted(date:.omitted,time:.standard))    ·    \(item.speed.title)    ·    \(item.style.name)"
            )
        }
        popup.target = self; popup.action = #selector(render); base.addSubview(popup)
        for (idx, view) in [left, right].enumerated() {
            let col = (width - 14) / 2, xx = CGFloat(idx) * (col + 14)
            let title = idx == 0 ? a : b
            title.frame = CGRect(x: xx, y: height + 7, width: col, height: 22)
            title.font = .systemFont(ofSize: 12, weight: .medium)
            title.textColor = idx == 0 ? .systemRed : .systemGreen; base.addSubview(title)
            let scroll = NSScrollView(frame: NSRect(x: xx, y: 0, width: col, height: height))
            scroll.hasVerticalScroller = true; scroll.borderType = .bezelBorder
            view.frame = scroll.contentView.bounds; view.isEditable = false; view.isSelectable = true
            view.isVerticallyResizable = true; view.isHorizontallyResizable = false
            view.textContainerInset = NSSize(width: 9, height: 9); view.autoresizingMask = .width
            view.textContainer?.widthTracksTextView = true
            scroll.documentView = view; base.addSubview(scroll)
        }
        render(); alert.accessoryView = base
        alert.addButton(withTitle: review ? "保留原稿" : "关闭")
        alert.addButton(withTitle: review ? "确认回填" : "使用此改写").isEnabled = writable
        if !review { alert.addButton(withTitle: "还原此原稿").isEnabled = writable }
        alert.addButton(withTitle: "复制改写")
        alert.addButton(withTitle: "在工作台调整…")
        NSApp.activate(ignoringOtherApps: true)
        let button = alert.runModal().rawValue
        if button == 1001 { return .paste }
        if button == 1002 && !review { return .restore }
        if button == (review ? 1002 : 1003) { return .copy }
        if button == (review ? 1003 : 1004) { return .studio }
        return .keep
    }
}
