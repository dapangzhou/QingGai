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
    func identifies(_ link: SelectionLink?) -> Bool {
        guard let link else { return false }
        return link.created == created && link.pid == pid && link.bundle == bundle
            && link.source.utf8.elementsEqual(source.utf8)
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

// User-selected return after preview. This can copy and switch apps, never paste.
struct SelectionReturn {
    let scope: UUID
    let raw: String
    let clipboard: Int

    func allowed(
        scope: UUID, draft: String, output: EditOutcome, clipboard: Int, focused: Bool,
        review: Bool, writeMode: Int
    ) -> Bool {
        self.scope == scope && self.clipboard == clipboard && focused && !review
            && (writeMode == 0 || writeMode == 1) && !output.keepsOriginal && output.warnings.isEmpty
            && raw.utf16.elementsEqual(draft.utf16) && !TextPolicy.sameContent(raw, output.text)
    }
}

@MainActor extension QingGai {
    var canOfferReturn: Bool {
        let preferences = UserDefaults.standard
        return studio.link != nil && !preferences.bool(forKey: "review")
            && [0, 1].contains(preferences.integer(forKey: "v4.write"))
    }

    func optimizeAndReturn(_ packet: Delivery, beforeReturn: ((EditOutcome) -> Void)? = nil) {
        guard studio.pending?.confirmation == packet.confirmation else { return }
        guard canOfferReturn, studio.returningFromDraft, studio.pendingTarget?.fragment == nil,
            packet.privacy.isolated, packet.history.count == 0 else {
            studio.notice = "返回设置已变化，请重新预览"
            studio.cancelPreview()
            return
        }
        guard let link = studio.link, let host = NSRunningApplication(processIdentifier: link.pid),
            !host.isTerminated, host.bundleIdentifier == link.bundle,
            (0..<600).contains(Date.timeIntervalSinceReferenceDate - link.created)
        else {
            studio.notice = "来源应用已变化或选区已过期，请重新打开选区"
            studio.cancelPreview()
            return
        }
        let focus = studio.focusRevision
        let ticket = SelectionReturn(
            scope: studio.scope, raw: studio.assembled,
            clipboard: NSPasteboard.general.changeCount)
        studio.run(packet) { [weak self] result in
            guard let self else { return }
            let preferences = UserDefaults.standard
            guard link.identifies(self.studio.link),
                ticket.allowed(
                    scope: self.studio.scope, draft: self.studio.assembled,
                    output: result, clipboard: NSPasteboard.general.changeCount,
                    focused: self.studioFocused && self.studio.focusRevision == focus,
                    review: preferences.bool(forKey: "review"),
                    writeMode: preferences.integer(forKey: "v4.write"))
            else {
                self.studio.notice += " · 未自动复制，请在工作台核对"
                return
            }
            self.copyAndReturn(result.text, afterCopy: { beforeReturn?(result) })
        }
    }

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

    func copyAndReturn(_ result: String, afterCopy: (() -> Void)? = nil) {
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
            afterCopy?()
            returnExpiry = Task { [weak self] in
                do { try await Task.sleep(nanoseconds: 60_000_000_000) } catch { return }
                let restored = self?.returnClipboard?.stillOurs == true
                self?.restoreReturnClipboard()
                if self?.studio.notice.hasPrefix("已临时复制") == true {
                    self?.studio.notice = restored ? "临时复制已到期，需粘贴请重新复制。" : "剪贴板已更新，已保留新内容。"
                }
            }
            studio.notice = "已临时复制 60 秒。请核对聊天和选区后手动按 ⌘V，撤销用 ⌘Z。"
            if !host.activate() { studio.notice = "已临时复制 60 秒，请手动切回原窗口并核对选区。" }
        } catch { studio.notice = error.localizedDescription }
    }
}
