import AppKit
import ApplicationServices

// A failed check cannot be undone by switching back to an identical draft.
@MainActor final class WriteGuard {
    private(set) var valid = true
    private var observer: AXObserver?
    private var activation: NSObjectProtocol?
    private(set) var observingFocus = false

    func invalidate() { valid = false }

    @discardableResult func check(_ matches: @autoclosure () -> Bool) -> Bool {
        if valid && !matches() { invalidate() }
        return valid
    }

    // Watch only the originating chat process. Capture no keystrokes or text.
    func watch(_ pid: pid_t) {
        let center = NSWorkspace.shared.notificationCenter
        activation = center.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { if app?.processIdentifier != pid { self?.invalidate() } }
        }
        var created: AXObserver?
        let callback: AXObserverCallback = { _, _, _, context in
            guard let context else { return }
            MainActor.assumeIsolated {
                Unmanaged<WriteGuard>.fromOpaque(context).takeUnretainedValue().invalidate()
            }
        }
        guard AXObserverCreate(pid, callback, &created) == .success, let created else { return }
        let root = AXUIElementCreateApplication(pid)
        let pointer = Unmanaged.passUnretained(self).toOpaque()
        observingFocus =
            AXObserverAddNotification(
                created, root, kAXFocusedUIElementChangedNotification as CFString, pointer) == .success
        _ = AXObserverAddNotification(
            created, root, kAXFocusedWindowChangedNotification as CFString, pointer)
        observer = created
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
    }
    deinit {
        if let activation { NSWorkspace.shared.notificationCenter.removeObserver(activation) }
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
    }
}
