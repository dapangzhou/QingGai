import AppKit

@main @MainActor enum ComparisonChecks {
    // Rebuild both directions from untouched gaps and exact changed runs. String == alone
    // could miss a normalization change. AppKit ranges must also be grapheme boundaries.
    @discardableResult static func check(_ before: String, _ after: String) -> Changes.Review {
        let review = Changes.review(before, after)
        let (removed, added) = Changes.mark(before, after)
        precondition(review.marks.0 == removed && review.marks.1 == added)
        precondition(review.edits.isEmpty == before.utf8.elementsEqual(after.utf8))
        var old = "", new = "", left = before.startIndex, right = after.startIndex
        for (i, edit) in review.edits.enumerated() {
            guard let x = Range(edit.beforeRange, in: before), let y = Range(edit.afterRange, in: after)
            else { fatalError("range bisects a character") }
            precondition(edit.id == i && !edit.preview.isEmpty)
            precondition(!edit.before.isEmpty || !edit.after.isEmpty)
            precondition(before[x].utf8.elementsEqual(edit.before.utf8))
            precondition(after[y].utf8.elementsEqual(edit.after.utf8))
            old += String(after[right..<y.lowerBound]) + edit.before
            new += String(before[left..<x.lowerBound]) + edit.after
            left = x.upperBound; right = y.upperBound
            let restored = review.reverting(edit, from: before, in: after)
            let expected = String(after[..<y.lowerBound]) + edit.before + String(after[y.upperBound...])
            precondition(restored?.utf8.elementsEqual(expected.utf8) == true)
        }
        old += String(after[right...]); new += String(before[left...])
        precondition(old.utf8.elementsEqual(before.utf8) && new.utf8.elementsEqual(after.utf8))
        // Reverse the entire snapshot using AppKit's original UTF-16 offsets. Adjacent
        // pieces can temporarily form CRLF or an extended grapheme while being restored.
        var restored = Array(after.utf16)
        for edit in review.edits.reversed() {
            let range = edit.afterRange.location..<NSMaxRange(edit.afterRange)
            precondition(restored[range].elementsEqual(edit.after.utf16))
            restored.replaceSubrange(range, with: edit.before.utf16)
        }
        precondition(restored.elementsEqual(before.utf16))
        precondition(String(decoding: restored, as: UTF16.self).utf8.elementsEqual(before.utf8))
        return review
    }

    private static func wholeLines() {
        for separator in ["\n", "\r\n", "\u{2028}"] {
            let head = "项目甲，限7天。" + separator, tail = "项目乙，限8天。"
            let extra = "项目乙，限9天。" + separator
            for prefix in ["", head, String(repeating: head, count: 270)] {
                let original = prefix + tail, changed = prefix + extra + tail
                let insert = check(original, changed), delete = check(changed, original)
                precondition(insert.edits.map(\.after) == [extra])
                precondition(delete.edits.map(\.before) == [extra])
                let start = prefix.count
                precondition(insert.marks.1 == IndexSet(integersIn: start..<(start + extra.count)))
                precondition(delete.marks.0 == insert.marks.1)
                precondition(insert.reverting(insert.edits[0], in: changed) == original)
                precondition(delete.reverting(delete.edits[0], in: original) == changed)
            }
            let multi = head + extra + extra + tail
            let repeated = check(head + tail, multi)
            precondition(repeated.edits.map(\.after) == [extra, extra])
            precondition(repeated.reverting(repeated.edits[1], in: multi) == head + extra + tail)
        }
        let inline = check("金额8元", "金额增加\n金额改为8元")
        precondition(inline.edits.map(\.after) == ["增加", "\n金额改为"])
        let accent = check("é8元", "é9元\ne\u{301}8元")
        precondition(accent.edits[0].beforeRange.location == 1)
        let same = check("段落", "段落\n段落")
        precondition(same.edits.map(\.after) == ["\n段落"])
        // A separate first-line change must not be consumed by alignment of the next line.
        let both = check("甲款\n限8天", "乙款\n限9天\n限8天")
        precondition(both.reverting(both.edits.last!, in: "乙款\n限9天\n限8天") == "乙款\n限8天")
        print("PASS 同前缀整行增删、重复段落、独立改动与不同编码边界")
    }

    private static func boundaries() {
        let inline = "原文，补充\n甲\n乙"
        let append = check("原文", inline)
        precondition(append.edits.map(\.after) == ["，补充", "\n甲", "\n乙"])
        precondition(append.reverting(append.edits[0], in: inline) == "原文\n甲\n乙")
        precondition(append.reverting(append.edits[2], in: inline) == "原文，补充\n甲")
        let remove = check(inline, "原文")
        precondition(remove.reverting(remove.edits[1], in: "原文") == "原文\n甲")
        let prefix = check("原文", "\n甲\r\n乙\r原文")
        precondition(prefix.edits.map(\.after) == ["\n", "甲\r\n", "乙\r"])
        let pairs = [
            ("X\rA\n\nB", "X\rB"), ("🇨\n🇳", "🇨🇳"), ("A\r\nB", "A\rB"),
            ("e\n\u{301}", "e\u{301}"), ("\u{301}\u{301}", ""),
            ("👨‍👩‍👧‍👦\n\n👩‍🔧", "👩‍🔧\n👨‍👩‍👧‍👦"), ("✈️\u{2028}✈︎", "✈︎\u{2029}✈️"),
            ("重复\n重复\n重复\n尾", "重复\n中\n重复\n尾"),
        ]
        for (x, y) in pairs {
            for (a, b) in [(x, y), (y, x)] {
                var value = b
                for _ in 0..<16 {
                    let review = check(a, value)
                    guard let last = review.edits.last else { break }
                    guard let next = review.reverting(last, from: a, in: value) else {
                        fatalError("fresh snapshot rejected")
                    }
                    value = next
                }
                precondition(value.utf8.elementsEqual(a.utf8))
            }
        }
        let shared = String(repeating: "相同段👩🏽‍💻\r\ne\u{301}。", count: 330)
        let before = "甲" + shared + "中" + shared + "乙"
        let after = "丙" + shared + "中\n增" + shared + "丁"
        let long = check(before, after)
        precondition(!long.isCoarse && long.edits.count == 3)
        for count in [255, 256, 257] {
            let rows = String(repeating: "👋🏽\r\n", count: count)
            for review in [check("", rows), check(rows, "")] {
                precondition(review.edits.count == min(256, count))
                precondition(review.isCoarse == (count > 256))
            }
        }
        // At the cap the final edit spans untouched separators as well as replacements.
        let mixed = check(String(repeating: "甲。", count: 260), String(repeating: "乙。", count: 260))
        precondition(mixed.edits.count == 256 && mixed.edits.last?.isCoarse == true)
        precondition(mixed.edits.last?.before == "甲。甲。甲。甲。甲")
        print("PASS 逐项逆序还原、连续空行、组合字符、长文重复段、255/256/257 组合并边界")
    }

    static func main() {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let before = "价格 8 元，不能延期。\r\n周三开会。", after = "价格 9 元，不能延期。\r\n周五开会。"
        let r = check(before, after)
        precondition(r.edits.count == 2 && r.edits.allSatisfy { $0.kind == "替换" })
        precondition(r.edits[0].preview.contains("8 → 9"))
        precondition(r.edits[1].location == "原稿第 2 行第 2 列")
        precondition(r.reverting(r.edits[0], from: before, in: after) == "价格 8 元，不能延期。\r\n周五开会。")
        precondition(r.reverting(r.edits[1], in: after) == "价格 9 元，不能延期。\r\n周三开会。")
        precondition(r.reverting(r.edits[0], from: before + " ", in: after) == nil)
        precondition(r.reverting(r.edits[0], in: after + " ") == nil)
        precondition(r.reverting(Changes.review(before, after).edits[0], in: after) == nil)
        print("PASS 局部还原、改动位置、拒绝失效的原稿及结果")

        let original = "👨‍👩‍👦\r\n保留空格  ", extra = original + "\r\n甲段。\r\n乙段！"
        let lines = check(original, extra)
        precondition(lines.edits.map(\.after) == ["\r\n甲段。", "\r\n乙段！"])
        precondition(lines.edits[0].preview.contains("␍↵") && lines.edits[0].kind == "新增")
        precondition(lines.reverting(lines.edits[0], in: extra) == original + "\r\n乙段！")
        let repeated = check("甲\n甲\n乙", "甲\n乙")
        precondition(repeated.edits.count == 1 && repeated.edits[0].kind == "删除")
        let nfc = "☕️é", nfd = "☕️e\u{301}"
        let accent = check(nfc, nfd)
        precondition(accent.edits.count == 1 && accent.edits[0].preview.contains("编码"))
        precondition(accent.reverting(accent.edits[0], in: nfc) == nil)
        precondition(accent.reverting(accent.edits[0], from: nfd, in: nfd) == nil)
        let examples = ["", "\n", " ", "　", "👩🏽‍💻，📚", "甲\n乙\n", "甲\r\n乙\t", "A🇨🇳B", nfc, nfd]
        for a in examples { for b in examples { check(a, b) } }
        print("PASS 空稿、重复段、单独移除追加段、标点、空白、换行与 Unicode 编码")

        let common = String(repeating: "星", count: 6400)
        let a = "头甲" + common + "中间原词" + common + "尾乙"
        let b = "头丙" + common + "中间增补原词" + common + "尾丁"
        let long = check(a, b)
        precondition(!long.isCoarse && long.edits.count == 3)
        precondition(long.marks.0.count == 2 && long.marks.1.count == 4)
        precondition(long.reverting(long.edits[1], in: b) == "头丙" + common + "中间原词" + common + "尾丁")
        let coarse = check(
            String(repeating: "甲", count: 1800) + "！乙", String(repeating: "丙", count: 1800) + "！丁")
        precondition(coarse.isCoarse && coarse.edits.count == 1 && coarse.edits[0].isCoarse)
        let many = check("原稿", "原稿" + String(repeating: "\n追加", count: 300))
        precondition(many.edits.count == 256 && many.isCoarse && many.edits.last?.isCoarse == true)
        print("PASS 长文局部对齐、插入偏移、受限合并与大量改动提示")

        boundaries()
        wholeLines()

        let viewer = Comparison([
            Revision(before: before, after: after, at: Date(), style: .smart, speed: .quick),
            Revision(before: "相同", after: "相同", at: Date(), style: .smart, speed: .quick),
        ])
        viewer.popup.addItems(withTitles: ["第一版", "第二版"])
        viewer.render()
        precondition(
            viewer.status.stringValue.hasPrefix("1 / 2") && !viewer.previous.isEnabled
                && viewer.next.isEnabled)
        viewer.nextChange()
        precondition(
            viewer.status.stringValue.hasPrefix("2 / 2") && viewer.previous.isEnabled
                && !viewer.next.isEnabled)
        for (i, text) in [viewer.left, viewer.right].enumerated() {
            let ranges = r.edits.map { i == 0 ? $0.beforeRange : $0.afterRange }
            let storage = text.textStorage!
            precondition(
                storage.attribute(.underlineStyle, at: ranges[0].location, effectiveRange: nil) == nil)
            precondition(
                storage.attribute(.underlineStyle, at: ranges[1].location, effectiveRange: nil) != nil)
        }
        viewer.previousChange()
        precondition(viewer.status.stringValue.hasPrefix("1 / 2"))
        precondition(
            viewer.left.string.utf8.elementsEqual(before.utf8)
                && viewer.right.string.utf8.elementsEqual(after.utf8))
        viewer.popup.selectItem(at: 1); viewer.render()
        precondition(
            viewer.status.stringValue == "没有改动" && !viewer.previous.isEnabled && !viewer.next.isEnabled)
        viewer.popup.selectItem(at: 0); viewer.render()
        precondition(viewer.status.stringValue.hasPrefix("1 / 2"))
        print("PASS 核对窗口双栏同步标注、前后定位、切换版本归位")
    }
}
