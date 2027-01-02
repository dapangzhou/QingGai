import AppKit

enum Changes {
    struct Edit: Identifiable {
        let id: Int
        let before, after, location, preview: String
        let beforeRange, afterRange: NSRange
        let isCoarse: Bool
        fileprivate let snapshot: UUID

        var kind: String { before.isEmpty ? "新增" : (after.isEmpty ? "删除" : "替换") }
    }

    struct Review {
        let marks: (IndexSet, IndexSet)
        let edits: [Edit]
        var isCoarse: Bool { edits.contains { $0.isCoarse } }
        fileprivate let source, result: String

        func reverting(_ edit: Edit, from original: String, in current: String) -> String? {
            guard source.utf8.elementsEqual(original.utf8) else { return nil }
            return reverting(edit, in: current)
        }

        func reverting(_ edit: Edit, in current: String) -> String? {
            guard edits.indices.contains(edit.id), edits[edit.id].snapshot == edit.snapshot,
                result.utf8.elementsEqual(current.utf8),
                let range = Range(edit.afterRange, in: current)
            else { return nil }
            var restored = current
            restored.replaceSubrange(range, with: edit.before)
            return restored
        }
    }

    private struct Difference {
        var removed = IndexSet(), added = IndexSet(), coarse = IndexSet()
        var budget = 3200 * 3200

        // The sum of the quadratic work bounds stays within the previous single-diff limit.
        mutating func compare(_ a: ArraySlice<Character>, _ b: ArraySlice<Character>) {
            let size = a.count + b.count
            if a.isEmpty || b.isEmpty || (min(a.count, b.count) >= 256 && Set(a).isDisjoint(with: b)) {
                removed.insert(integersIn: a.indices)
                added.insert(integersIn: b.indices)
            } else if size <= 3200, size * size <= budget {
                budget -= size * size
                for change in b.difference(from: a, by: Changes.same) {
                    switch change {
                    case .insert(let i, _, _): added.insert(b.startIndex + i)
                    case .remove(let i, _, _): removed.insert(a.startIndex + i)
                    }
                }
            } else {
                coarse.insert(integersIn: a.indices)
                removed.insert(integersIn: a.indices)
                added.insert(integersIn: b.indices)
            }
        }
    }

    // Character equality alone treats composed and decomposed spellings as identical.
    private static func same(_ a: Character, _ b: Character) -> Bool { a.utf8.elementsEqual(b.utf8) }

    // Search both sides outward for the next shared run. A hit at distance d consumes at
    // least d input characters. The two fixed-width windows are never compared quadratically.
    private static func anchor(_ a: ArraySlice<Character>, _ b: ArraySlice<Character>) -> (Int, Int)? {
        let width = 12
        guard min(a.count, b.count) >= width else { return nil }
        var left = [String: Int](), right = [String: Int]()
        for step in 0...(max(a.count, b.count) - width) {
            let i = a.startIndex + step, j = b.startIndex + step
            if i + width <= a.endIndex {
                let key = String(a[i..<(i + width)])
                if let k = right[key], key.elementsEqual(b[k..<(k + width)], by: same) { return (i, k) }
                left[key] = i
            }
            if j + width <= b.endIndex {
                let key = String(b[j..<(j + width)])
                if let k = left[key], key.elementsEqual(a[k..<(k + width)], by: same) { return (k, j) }
                right[key] = j
            }
        }
        return nil
    }

    // Example: inserting “金额9元\n” before “金额8元” can leave the character diff
    // starting after “金额”. Move a pure insertion/deletion to its line boundary only
    // if the displaced suffix is byte-identical. Keep a gap to the preceding edit.
    private static func alignedLine(
        _ chars: [Character], _ run: Range<Int>, shared: Int
    ) -> Range<Int> {
        guard shared > 0, run.count > 1, chars[run].contains(where: \.isNewline),
            !(run.upperBound == chars.count && chars[run.lowerBound].isNewline)
        else { return run }
        var lo = run.lowerBound, hi = run.upperBound
        let minimum = lo - min(shared, run.count - 1)
        while lo > minimum && !chars[lo - 1].isNewline && same(chars[lo - 1], chars[hi - 1]) {
            lo -= 1; hi -= 1
        }
        guard lo == 0 || chars[lo - 1].isNewline, chars[hi - 1].isNewline else { return run }
        return lo..<hi
    }

    private static func alignLines(_ diff: inout Difference, _ a: [Character], _ b: [Character]) {
        guard
            diff.removed.contains(where: { a[$0].isNewline })
                || diff.added.contains(where: { b[$0].isNewline })
        else { return }
        var removed = IndexSet(), added = IndexSet()
        var i = 0, j = 0, gap = 0
        while i < a.count || j < b.count {
            let p = i, q = j
            while diff.removed.contains(i) { i += 1 }
            while diff.added.contains(j) { j += 1 }
            if p == i && q == j {
                i += 1; j += 1; gap += 1
                continue
            }
            let shared = (p == gap && q == gap) ? gap : max(0, gap - 1)
            if p != i {
                removed.insert(integersIn: q == j ? alignedLine(a, p..<i, shared: shared) : p..<i)
            }
            if q != j {
                added.insert(integersIn: p == i ? alignedLine(b, q..<j, shared: shared) : q..<j)
            }
            gap = 0
        }
        diff.removed = removed; diff.added = added
    }

    private static func difference(_ a: [Character], _ b: [Character]) -> Difference {
        var result = Difference()
        var i = 0, j = 0, endA = a.count, endB = b.count
        while i < endA && j < endB && same(a[i], b[j]) { i += 1; j += 1 }
        while i < endA && j < endB && same(a[endA - 1], b[endB - 1]) { endA -= 1; endB -= 1 }
        while endA - i + endB - j > 3200, let (p, q) = anchor(a[i..<endA], b[j..<endB]) {
            result.compare(a[i..<p], b[j..<q])
            i = p; j = q
            while i < endA && j < endB && same(a[i], b[j]) { i += 1; j += 1 }
        }
        result.compare(a[i..<endA], b[j..<endB])
        alignLines(&result, a, b)
        return result
    }

    static func mark(_ lhs: String, _ rhs: String) -> (IndexSet, IndexSet) {
        let result = difference(Array(lhs), Array(rhs))
        return (result.removed, result.added)
    }

    private static func excerpt(_ value: String) -> String {
        let short = value.count > 26 ? String(value.prefix(16)) + "…" + String(value.suffix(9)) : value
        var result = ""
        for c in short {
            if c == "\r\n" {
                result += "␍↵"
            } else if c == "\r" {
                result += "␍"
            } else if c.isNewline {
                result += "↵"
            } else if c == "\t" {
                result += "⇥"
            } else if c == "　" {
                result += "全角空格"
            } else if c.isWhitespace {
                result += "␣"
            } else {
                result.append(c)
            }
        }
        return result
    }

    private static func preview(
        _ a: [Character], _ range: Range<Int>, _ old: String, _ new: String
    ) -> String {
        let prefix = a[max(0, range.lowerBound - 7)..<range.lowerBound]
        let suffix = a[range.upperBound..<min(a.count, range.upperBound + 7)]
        let left = String(prefix.reversed().prefix { !$0.isNewline }.reversed())
        let right = String(suffix.prefix { !$0.isNewline })
        let change = [old, new].filter { !$0.isEmpty }.map(excerpt).joined(separator: " → ")
        let encoding = old == new ? "（字符编码不同）" : ""
        return left + "「" + change + "」" + right + encoding
    }

    // Keep a line break with the paragraph it introduces at the end of a draft.
    // For a full line inserted before existing text, its following break belongs to it.
    private static func lines(_ chars: [Character], _ range: Range<Int>) -> [Range<Int>] {
        guard !range.isEmpty else { return [] }
        var parts: [Range<Int>] = [], start = range.lowerBound
        // An inline addition may itself be followed by new paragraphs. Reverting only
        // the inline text must not join the original line with the next paragraph.
        let leadingBreak = start > 0 && !chars[start - 1].isNewline
        for i in range where chars[i].isNewline {
            let end = leadingBreak ? i : i + 1
            if start < end { parts.append(start..<end); start = end }
        }
        if start < range.upperBound { parts.append(start..<range.upperBound) }
        return parts
    }

    static func review(_ before: String, _ after: String) -> Review {
        let a = Array(before), b = Array(after), snapshot = UUID()
        let diff = difference(a, b)
        var edits: [Edit] = []
        var line = 1, column = 1, position = 0
        var offsetA = 0, offsetB = 0, indexB = 0
        // Bound the number of controls for very fragmented edits, including pasted line lists.
        let limit = 256
        let suffix = min(a.count - 1 - (diff.removed.last ?? -1), b.count - 1 - (diff.added.last ?? -1))
        let endA = a.count - suffix, endB = b.count - suffix
        func add(_ oldPart: Range<Int>, _ newPart: Range<Int>, coarse: Bool = false) {
            guard edits.count < limit else { return }
            let group = edits.count == limit - 1 && (oldPart.upperBound < endA || newPart.upperBound < endB)
            let x = group ? oldPart.lowerBound..<endA : oldPart
            let y = group ? newPart.lowerBound..<endB : newPart
            while position < x.lowerBound {
                let c = a[position]
                if c.isNewline { line += 1; column = 1 } else { column += 1 }
                offsetA += c.utf16.count; position += 1
            }
            while indexB < y.lowerBound { offsetB += b[indexB].utf16.count; indexB += 1 }
            let old = String(a[x]), new = String(b[y])
            edits.append(
                Edit(
                    id: edits.count, before: old, after: new, location: "原稿第 \(line) 行第 \(column) 列",
                    preview: preview(a, x, old, new),
                    beforeRange: NSRange(location: offsetA, length: old.utf16.count),
                    afterRange: NSRange(location: offsetB, length: new.utf16.count),
                    isCoarse: coarse || group, snapshot: snapshot))
        }
        var i = 0, j = 0
        while (i < endA || j < endB) && edits.count < limit {
            let p = i, q = j
            while diff.removed.contains(i) { i += 1 }
            while diff.added.contains(j) { j += 1 }
            if p == i && q == j {
                i += 1; j += 1
            } else if p == i {
                for part in lines(b, q..<j) { add(p..<i, part) }
            } else if q == j {
                for part in lines(a, p..<i) { add(part, q..<j) }
            } else {
                add(p..<i, q..<j, coarse: diff.coarse.contains(p))
            }
        }
        return Review(marks: (diff.removed, diff.added), edits: edits, source: before, result: after)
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
    let previous = NSButton(), next = NSButton(), status = NSTextField(labelWithString: "")
    private var edits: [Changes.Edit] = []
    private var current = 0

    @objc func previousChange() { show(current - 1) }
    @objc func nextChange() { show(current + 1) }

    private func show(_ index: Int) {
        guard edits.indices.contains(index) else { return }
        let old = edits[current], edit = edits[index]
        current = index
        previous.isEnabled = index > 0
        next.isEnabled = index + 1 < edits.count
        let action = edit.isCoarse ? "合并显示" : edit.kind
        status.stringValue =
            "\(index + 1) / \(edits.count)  ·  \(action)  ·  \(edit.location)  ·  \(edit.preview)"
        status.toolTip = status.stringValue
        for (view, last, target) in [
            (left, old.beforeRange, edit.beforeRange), (right, old.afterRange, edit.afterRange),
        ] {
            if last.length > 0 { view.textStorage?.removeAttribute(.underlineStyle, range: last) }
            if target.length > 0 {
                view.textStorage?.addAttribute(
                    .underlineStyle, value: NSUnderlineStyle.single.rawValue, range: target)
            }
            // Scroll to the start even if the edit spans more than the viewport.
            if view.enclosingScrollView != nil {
                view.scrollRangeToVisible(NSRange(location: target.location, length: 0))
            }
        }
    }

    @objc func render() {
        let r = selected, review = Changes.review(r.before, r.after)
        let (lost, gained) = review.marks
        a.stringValue = "原稿  ·  \(r.before.count) 字　　红色删去 \(lost.count) 字"
        b.stringValue = "改写  ·  \(r.after.count) 字　　绿色新增 \(gained.count) 字"
        left.textStorage?.setAttributedString(Changes.render(r.before, lost, true))
        right.textStorage?.setAttributedString(Changes.render(r.after, gained, false))
        left.scrollToBeginningOfDocument(nil); right.scrollToBeginningOfDocument(nil)
        edits = review.edits
        current = 0
        if edits.isEmpty {
            previous.isEnabled = false; next.isEnabled = false
            status.stringValue = "没有改动"; status.toolTip = nil
        } else {
            show(0)
        }
    }
    func run(writable: Bool = true) -> Decision {
        let alert = NSAlert()
        alert.messageText = review ? (reasons.isEmpty ? "确认改写结果" : "请先核对关键条件") : "对比与还原"
        alert.informativeText =
            review
            ? (reasons.isEmpty ? "原稿尚未替换，确认后只会填入输入框。" : reasons.joined(separator: "\n"))
            : "选择最近 10 分钟内的版本。还原原稿或使用改写，都不会发送聊天。"
        if !reasons.isEmpty { alert.alertStyle = .warning }
        let height = min(300, max(112, (NSScreen.main?.visibleFrame.height ?? 750) - 467))
        let width = min(756, max(432, (NSScreen.main?.visibleFrame.width ?? 1100) - 200))
        let base = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height + 102))
        popup.frame = CGRect(x: 0, y: height + 70, width: width, height: 28)
        for (i, item) in items.enumerated() {
            popup.addItem(
                withTitle:
                    "\(i==0 ? (review ? "待确认":"最近一次"):"往前第 \(i+1) 次")    ·    \(item.at.formatted(date:.omitted,time:.standard))    ·    \(item.speed.title)    ·    \(item.style.name)"
            )
        }
        popup.target = self; popup.action = #selector(render); base.addSubview(popup)
        status.frame = CGRect(x: 0, y: height + 39, width: width - 164, height: 22)
        status.font = .systemFont(ofSize: 12)
        status.lineBreakMode = .byTruncatingTail
        base.addSubview(status)
        for (i, button) in [previous, next].enumerated() {
            button.frame = CGRect(x: width - 160 + CGFloat(i) * 82, y: height + 35, width: 78, height: 30)
            button.title = i == 0 ? "上一处" : "下一处"
            button.bezelStyle = .rounded
            button.target = self
            button.action = i == 0 ? #selector(previousChange) : #selector(nextChange)
            base.addSubview(button)
        }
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
