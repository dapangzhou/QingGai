import SwiftUI
import AppKit
@main @MainActor enum Views {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let owner = QingGai()
        let rect = NSRect(x: 0, y: 0, width: 764, height: 570)
        let win = NSWindow(contentRect: rect, styleMask: .titled, backing: .buffered, defer: false)
        let location = URL(fileURLWithPath: CommandLine.arguments[1])
        for number in 0..<Preferences.tabs.count {
            let view = NSHostingView(rootView: Preferences(owner: owner, tab: number))
            win.contentView = view; view.frame = rect
            view.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.08))
            let bitmap = view.bitmapImageRepForCachingDisplay(in: rect)!
            view.cacheDisplay(in: rect, to: bitmap)
            try! bitmap.representation(using: .png, properties: [:])!.write(
                to: location.appendingPathComponent("tab\(number).png"))
            print("PASS", Preferences.tabs[number])
        }
        let (lost, gained) = Changes.mark("想看📚月亮", "想看📚星星")
        precondition(lost.count == 2 && gained.count == 2)
        let attributed = Changes.render("想看📚月亮", lost, true)
        precondition(attributed.attribute(.strikethroughStyle, at: 4, effectiveRange: nil) != nil)
        let large = String(repeating: "🥹", count: 6000)
        precondition(Changes.mark(large + "a", large + "b").0.count == 1)
        let review = Comparison(
            [Revision(before: "想看📚月亮", after: "想看📚星星", at: Date(), style: .smart, speed: .quick)],
            review: true)
        review.popup.addItem(withTitle: "测试"); review.render()
        precondition(review.left.string == "想看📚月亮" && review.right.string == "想看📚星星")
        print("PASS 红绿对比、表情、长文字")
    }
}
