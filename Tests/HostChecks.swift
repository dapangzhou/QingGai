import AppKit

// Run explicitly against a foreground supported host. No draft, selection or conversation reads.
// Reports only booleans about AX layout and document availability.
@main @MainActor enum HostChecks {
    static func main() {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let passive = PassiveComposer()
        guard let id = Composer.app?.bundleIdentifier, ChatAccess.allowed(host: id) else {
            print("SKIP 无前台授权目标"); return
        }
        print("目标", id)
        defer { passive.clear() }
        var found: Composer?
        for _ in 0..<3 {
            if let c = passive.visible() { found = c; break }
            RunLoop.main.run(until: Date().addingTimeInterval(1.45))
        }
        guard let c = found else { print("SKIP 未定位输入框"); return }
        let stamp = ThreadStamp(c)
        print("输入框", true, "会话容器", Transcript.container(c.field) != nil, "已确认会话", stamp.identified)
        func isThread(_ value: Any?) -> Bool {
            let location = (value as? URL)?.absoluteString ?? (value as? String) ?? ""
            return location.range(
                of: #"(?i)[a-f\d]{8}(-[a-f\d]{4}){3}-[a-f\d]{12}"#, options: .regularExpression) != nil
        }
        print("窗口文档含标识", isThread(AX.attr(c.window, "AXDocument")))
        var item: AXUIElement? = c.field
        for _ in 0..<28 {
            guard let a = item else { break }
            if ["AXDOMIdentifier", "AXIdentifier", "AXURL"].contains(where: { isThread(AX.attr(a, $0)) }) {
                print("定位到含标识的父级元素")
            }
            if (AX.attr(a, "AXRole") as? String) == "AXWebArea" {
                for key in ["AXURL", "AXDocument"] {
                    let dependency = AX.attr(a, key)
                    let path = (dependency as? URL)?.path ?? (dependency as? String) ?? ""
                    print(
                        "网页", key, "存在", dependency != nil, "含标识", isThread(dependency), "含会话路径",
                        path.range(
                            of: #"(?i)(?:/c/|/conversation/|/thread/|/threads/)[a-z0-9_-]{6,}"#,
                            options: .regularExpression) != nil)
                }
                break
            }
            item = AX.element(a, "AXParent")
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        print("再次定位匹配", passive.visible().map { stamp.matches($0) } ?? false)
    }
}
