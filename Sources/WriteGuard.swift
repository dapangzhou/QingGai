import AppKit
import ApplicationServices

// A failed check cannot be undone by switching back to an identical draft.
@MainActor final class WriteGuard {
    private(set) var valid = true
    private var origin: Composer?
    private var observer: AXObserver?
    private var activation: NSObjectProtocol?
    private(set) var observingFocus = false

    func invalidate() { valid = false }

    @discardableResult func check(_ matches: @autoclosure () -> Bool) -> Bool {
        if valid && !matches() { invalidate() }
        return valid
    }

    // Watch only the originating chat process. Capture no keystrokes or text.
    func watch(_ composer: Composer) {
        origin = composer
        let pid = composer.pid
        let center = NSWorkspace.shared.notificationCenter
        activation = center.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { if app?.processIdentifier != pid { self?.invalidate() } }
        }
        var created: AXObserver?
        let callback: AXObserverCallback = { _, element, event, context in
            guard let context else { return }
            MainActor.assumeIsolated {
                let guardState = Unmanaged<WriteGuard>.fromOpaque(context).takeUnretainedValue()
                // ProseMirror reannounces the focused editor when committing a paste.
                // Never ignore a window event or a notification from a different field.
                if event as String == kAXFocusedUIElementChangedNotification,
                    let origin = guardState.origin, CFEqual(origin.field, element),
                    let focused = Composer.active(), origin.identical(to: focused)
                { return }
                guardState.invalidate()
            }
        }
        guard AXObserverCreate(pid, callback, &created) == .success, let created else { return }
        let root = AXUIElementCreateApplication(pid)
        let pointer = Unmanaged.passUnretained(self).toOpaque()
        let fieldObserved =
            AXObserverAddNotification(
                created, root, kAXFocusedUIElementChangedNotification as CFString, pointer) == .success
        let windowObserved =
            AXObserverAddNotification(
                created, root, kAXFocusedWindowChangedNotification as CFString, pointer) == .success
        observingFocus = fieldObserved && windowObserved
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
