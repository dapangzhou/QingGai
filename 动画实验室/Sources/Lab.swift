import SwiftUI
import AppKit
@main @MainActor final class Lab: NSObject, NSApplicationDelegate, NSWindowDelegate {
    static func main() {
        let app = NSApplication.shared
        let verify = CommandLine.arguments.contains("--verify")
        let delegate = Lab(verify: verify)
        app.setActivationPolicy(verify ? .prohibited : .regular)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
    let verify: Bool
    let clock: Playback
    var win: NSWindow!
    var asleep = false
    init(verify: Bool) {
        self.verify = verify; clock = Playback(persist: !verify)
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        let commands = NSMenu(title: "动画实验室")
        menu.addItem(withTitle: "动画实验室", action: nil, keyEquivalent: "").submenu = commands
        func command(_ name: String, _ action: Selector, _ key: String) {
            let item = commands.addItem(withTitle: name, action: action, keyEquivalent: key);
            item.target = self
        }
        command("外观与动画…", #selector(preferences), ",")
        command("重播", #selector(replay), "r")
        commands.addItem(.separator())
        commands.addItem(withTitle: "隐藏动画实验室", action: #selector(NSApp.hide(_:)), keyEquivalent: "h")
        commands.addItem(withTitle: "退出动画实验室", action: #selector(NSApp.terminate(_:)), keyEquivalent: "q")
        let w = NSMenu(title: "窗口")
        w.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        w.addItem(withTitle: "关闭", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        menu.addItem(withTitle: "窗口", action: nil, keyEquivalent: "").submenu = w
        NSApp.mainMenu = menu; NSApp.windowsMenu = w
        win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1070, height: 700),
            styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        win.title = "轻改 3.1 动画实验室"
        win.titlebarAppearsTransparent = true; win.titleVisibility = .hidden
        win.isReleasedWhenClosed = false; win.delegate = self
        win.contentView = NSHostingView(rootView: Studio(m: clock))
        win.contentMinSize = CGSize(width: 952, height: 654)
        win.setContentSize(CGSize(width: 1070, height: 700))
        win.center()
        if verify { runChecks(clock, win); return }
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        clock.start()
    }
    @objc func preferences() { if win.attachedSheet == nil { clock.showAppearance = true } }
    @objc func replay() { if win.attachedSheet == nil { clock.replay() } }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func windowDidChangeOcclusionState(_ notification: Notification) {
        guard let win, !verify else { return }
        if win.occlusionState.contains(.visible) {
            if asleep { asleep = false; clock.toggle() }
        } else if clock.playing {
            clock.toggle(); asleep = true
        }
    }
}
