import AppKit

// macOS activates the provider before it delivers the selection. Each Service has
// a single NSRequiredContext bundle ID and a matching NSUserData routing hint.
// A routing hint permits returning focus only. It never authorizes a write.
struct SelectionLink {
    let pid: pid_t
    let bundle: String
    let source: String
    let created: TimeInterval
    init(pid: pid_t, bundle: String, source: String, now: TimeInterval = Date.timeIntervalSinceReferenceDate)
    {
        self.pid = pid
        self.bundle = bundle
        self.source = source
        created = now
    }
    func validate(
        _ value: String, pid: pid_t, bundle: String,
        at now: TimeInterval = Date.timeIntervalSinceReferenceDate
    ) throws {
        guard Composer.hosts.contains(bundle), bundle == self.bundle, pid == self.pid,
            (0..<600).contains(now - created)
        else { throw Problem("来源应用已变化或选区已过期，请重新从服务打开") }
        guard !source.utf16.elementsEqual(value.utf16) else { throw Problem("文字尚未修改") }
        _ = try TextPolicy.validate(value)
        guard value.utf16.count <= 16000 else { throw Problem("改写内容过长") }
    }
}

@MainActor extension QingGai {
    func serviceHost(_ context: String?) -> NSRunningApplication? {
        guard let context, Composer.hosts.contains(context) else { return nil }
        if let host = Composer.app { return host.bundleIdentifier == context ? host : nil }
        guard
            NSWorkspace.shared.frontmostApplication?.processIdentifier
                == ProcessInfo.processInfo.processIdentifier
        else { return nil }
        let matches = NSRunningApplication.runningApplications(withBundleIdentifier: context)
        return matches.count == 1 ? matches.first : nil
    }

    func restoreReturnClipboard() {
        returnExpiry?.cancel()
        returnExpiry = nil
        returnClipboard?.restore()
        returnClipboard = nil
    }

    func copyAndReturn(_ result: String) {
        guard !studio.working, !paused, !writing, running == nil, let link = studio.link,
            let host = NSRunningApplication(processIdentifier: link.pid), !host.isTerminated,
            let bundle = host.bundleIdentifier
        else { studio.notice = "来源应用不可用或任务未完成"; return }
        do {
            try link.validate(result, pid: host.processIdentifier, bundle: bundle)
            restoreReturnClipboard()
            let snapshot = try ClipboardSnapshot()
            try snapshot.place(result)
            returnClipboard = snapshot
            returnExpiry = Task { [weak self] in
                do { try await Task.sleep(nanoseconds: 60_000_000_000) } catch { return }
                self?.restoreReturnClipboard()
            }
            studio.notice = "已临时复制 60 秒。核对聊天和选区后按 ⌘V，撤销用 ⌘Z。"
            if !host.activate() { studio.notice = "已临时复制 60 秒，请手动切回原窗口并核对选区。" }
        } catch { studio.notice = error.localizedDescription }
    }
}
