import Foundation

// The original expression is a reference for range, order and byte-preserving comparisons.
@main enum PathChecks {
    static func main() throws {
        let previous = try NSRegularExpression(
            pattern:
                #"(?:https?://|~/|/(?:Users|tmp|opt|Volumes|Applications|var|Library)/|[A-Za-z]:\\)[^\s，。！？；、）)】”]+|[A-Za-z0-9_./-]+\.(?i:swift|stp|step|dwg|dxf|sldprt|prt|pdf|xlsx?|docx?|pptx?|py|md|txt|json)\b"#
        )
        let current = try NSRegularExpression(pattern: Audit.path)
        let parts = [
            "A-7", "resume.SWIFT", ".STP", "../rev.3.xlsx", "name.md.pdf", "file.json.", "size.DwG", "/tmp/a",
            "/Users/example/a", "http://example.invalid/a", "https://example.invalid/路径", "~/文件",
            "D:\\folder\\file.step",
            "abc...", "_", "-", " .", "=", "】", "中文", "é", "e\u{301}", "a.cpp", "a/b/D.PRT", "©", "🙂",
            "abc.md/def.txt", "a.py,abc.sldprt", "a.xlsx.beta", " ", "\n", "１２", "\t", ">", "。",
        ]
        var n = 0
        func compare(_ text: String) {
            let area = NSRange(text.startIndex..., in: text)
            let a = previous.matches(in: text, range: area).map(\.range)
            let b = current.matches(in: text, range: area).map(\.range)
            precondition(a == b, "文件名或路径匹配发生变化 \(text)")
            n += 1
        }
        for l in parts {
            for r in parts {
                for glue in ["", " ", "/", ".", "，", "://", ":\\"] { compare(l + glue + r) }
            }
        }
        let large = String(repeating: "BuildStage2027", count: 1140)
        precondition(TextPolicy.matches(large, Audit.path).isEmpty)
        precondition(TextPolicy.matches(large + ".sldprt", Audit.path) == [large + ".sldprt"])
        precondition(!Audit.reasons("请检查 A7.step", "请检查 A7.stp", history: .empty("本机")).isEmpty)
        print("PASS 文件名、路径、编码与相邻标点", n, "组范围一致，另验连续英文数字与扩展名变更")
    }
}
