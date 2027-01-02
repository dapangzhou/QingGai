import AppKit
import SwiftUI
// Isolated offline process. Never accesses a live chat, credentials or a model.
@main @MainActor enum SoakChecks {
    static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let owner = QingGai()
        let bounds = CGRect(x: 0, y: 0, width: 840, height: 640)
        let w = NSWindow(
            contentRect: bounds, styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false
        )
        let start = Timing.now
        var cycles = 0
        func wait(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
        while Timing.now - start < 1800 {
            autoreleasepool {
                owner.studio.reset("规划两天的杭州行程，尽量不赶路", result: "请按片区安排杭州两天行程，留出休息时间。")
                let page = cycles % 5
                if page == 4 {
                    let row = SavedText(text: owner.studio.text, draft: owner.studio.draft, kind: "手动保存")
                    owner.studio.library.loadFixture(.init(history: [row]))
                }
                owner.studio.page = [0, 1, 0, 0, 3][page]
                owner.studio.display = [0, 0, 1, 2, 0][page]
                w.contentView = NSHostingView(rootView: StudioView(owner))
                w.contentView?.layoutSubtreeIfNeeded(); wait(0.15)
                w.contentView = NSHostingView(
                    rootView: Preferences(owner: owner, tab: [9, 6, 10, 5][cycles % 4]))
                w.contentView?.layoutSubtreeIfNeeded(); wait(0.15)
                let demo = Playground(frame: CGRect(x: 0, y: 0, width: 480, height: 170))
                w.contentView = demo
                demo.choose(1); wait(0.25); demo.choose(2); wait(0.2); demo.choose(0)
                _ = Plan.build("请比较方案，保持原来的数量限制", style: .smart, speed: .smart)
                w.contentView = nil
            }
            cycles += 1
            print("Cycle", cycles, "Elapsed", Int(Timing.now - start)); fflush(stdout)
            wait(max(0, min(29.2, 1800 - (Timing.now - start))))
        }
        print("PASS", cycles, Timing.now - start)
    }
}
