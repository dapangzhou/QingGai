import SwiftUI
import AppKit
@main @MainActor enum Views {
    static func main() {
        func release(_ tag: String, _ flags: String = "", status: Int = 200) -> StableRelease? {
            let data = Data("{\"tag_name\":\"\(tag)\"\(flags)}".utf8)
            return try? StableRelease.parse(data, status: status)
        }
        for previous in ["4.0.4", "4.0.5", "3.7.1"] {
            precondition(release("v4.0.6")?.newer(than: previous) == true)
        }
        precondition(release("4.0.6")?.newer(than: "4.0.6") == false)
        precondition(release("v4.0.6")?.newer(than: "4.0.10") == false)
        precondition(release("v4.0.10")?.newer(than: "4.0.9") == true)
        precondition(release("v4.0.6", ",\"prerelease\":true") == nil)
        precondition(release("v4.0.6", ",\"draft\":true") == nil)
        precondition(release("v4.0.6", status: 503) == nil)
        for tag in ["v4.0.6-rc1", "v4.0.6\\n", "v4", "vv4.0.6", "v4.0.6/"] {
            precondition(release(tag) == nil)
        }
        print("PASS 稳定版识别与数值比较")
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
        for provider in [Provider.deepseek, .openai, .custom, .qwen, .go, .bedrock] {
            let item = provider == .go ? ModelService.legacy : ModelService(provider)
            let host = NSHostingView(rootView: ServiceEditor(store: owner.services, item: item))
            win.contentView = host
            win.setContentSize(host.fittingSize)
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.08))
            let bounds = host.bounds
            precondition(bounds.width <= 550 && bounds.height < 550)
            let bitmap = host.bitmapImageRepForCachingDisplay(in: bounds)!
            host.cacheDisplay(in: bounds, to: bitmap)
            try! bitmap.representation(using: .png, properties: [:])!.write(
                to: location.appendingPathComponent(provider.rawValue + ".png"))
            print("PASS", provider.preset.title, bounds.size)
        }
        owner.menuNeedsUpdate(owner.menu)
        let services = owner.menu.items.first { $0.title.hasPrefix("模型服务") }?.submenu
        precondition(services?.items.first?.representedObject as? UUID == ModelService.legacy.id)
        precondition(services?.items.last?.title == "管理模型服务…")
        let (lost, gained) = Changes.mark("想看📚月亮", "想看📚星星")
        precondition(lost.count == 2 && gained.count == 2)
        let attributed = Changes.render("想看📚月亮", lost, true)
        precondition(attributed.attribute(.strikethroughStyle, at: 4, effectiveRange: nil) != nil)
        let large = String(repeating: "🥹", count: 6000)
        precondition(Changes.mark(large + "a", large + "b").0.count == 1)
        let entirelyNew = Changes.mark(String(repeating: "甲", count: 1600), String(repeating: "乙", count: 1600))
        precondition(entirelyNew.0 == IndexSet(integersIn: 0..<1600) && entirelyNew.1 == entirelyNew.0)
        let common = String(repeating: "星", count: 300)
        let shared = Changes.mark("前" + common + "甲", "后" + common + "乙")
        precondition(shared.0 == IndexSet([0, 301]) && shared.1 == shared.0)
        let review = Comparison(
            [Revision(before: "想看📚月亮", after: "想看📚星星", at: Date(), style: .smart, speed: .quick)],
            review: true)
        review.popup.addItem(withTitle: "测试"); review.render()
        precondition(review.left.string == "想看📚月亮" && review.right.string == "想看📚星星")
        print("PASS 红绿对比、表情、长文字")
    }
}
