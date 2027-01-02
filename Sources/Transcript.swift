import AppKit
import ApplicationServices

// The scanner is scoped to the transcript which owns the focused composer.
// It never walks up to a window, web area or sibling chat to look for messages.
struct ElementInfo<Node> {
    let role: String
    let classes: [String]
    let children: [Node]
}

enum TranscriptRules {
    enum Kind { case skip, group, user, answer }
    static let ignored: Set<String> = [
        "AXButton", "AXPopUpButton", "AXMenuButton", "AXTextField", "AXTextArea", "AXSearchField",
        "AXComboBox", "AXCheckBox", "AXRadioButton", "AXMenu", "AXMenuItem", "AXImage", "AXWebArea",
        "AXWindow", "AXSheet", "AXToolbar", "AXTabGroup", "AXNavigationArea", "AXScrollBar", "AXDialog",
        "AXSlider", "AXSplitter", "AXProgressIndicator",
    ]
    static func kind(_ role: String, _ classes: [String]) -> Kind {
        if ignored.contains(role) { return .skip }
        let css = classes.map { $0.lowercased() }
        for c in css {
            if c == "prosemirror" || c == "sr-only" || c == "hidden" || c == "invisible"
                || c == "thread-scroll-container" || c.hasPrefix("composerlayoutbody-")
                || c.hasPrefix("composerchrome-") || c.hasPrefix("footer-")
                || c.contains("sidebar-navigation") || c.contains("toolcall-") || c.contains("tool-call-")
                || c.contains("thoughtsummary-") || c.contains("thinkingblock-")
                || c.contains("reasoningblock-") || c.contains("attachmentpill-") || c.contains("actionrow-")
                || c.contains("thread-user-message-navigation-rail") || c.contains("fileattachment-")
                || c.hasPrefix("composerattachment") || c.hasPrefix("tooltip-")
                || c.hasPrefix("popovercontent-")
            {
                return .skip
            }
        }
        if css.contains(where: {
            $0 == "group/user-message" || $0 == "user-message-bubble" || $0.hasPrefix("usermessagebubble-")
                || $0 == "bubble-vbnidz" || $0 == "user-message"
        }) {
            return .user
        }
        if css.contains(where: {
            $0.hasPrefix("markdownroot-") || $0 == "markdown" || $0 == "assistant-message"
                || $0 == "group/assistant-message"
        }) {
            return .answer
        }
        return .group
    }
}

// Read the newest turns first, with limits on both work and text. Unknown nodes
// never contribute strings unless a message root gave them an explicit role.
struct TranscriptReader<Node> {
    let describe: (Node) -> ElementInfo<Node>?
    let text: (Node) -> String?
    let mayContinue: () -> Bool
    let maxTurns: Int
    var visited = 0
    var stopped = false
    private(set) var turns = [Turn]()
    private var reply = [String]()
    private var invalidReply = false
    init(
        limit: Int, describe: @escaping (Node) -> ElementInfo<Node>?, text: @escaping (Node) -> String?,
        mayContinue: @escaping () -> Bool
    ) {
        maxTurns = limit; self.describe = describe; self.text = text; self.mayContinue = mayContinue
    }
    mutating func read(_ roots: [Node]) -> [Turn] {
        for item in roots.reversed() {
            if turns.count >= maxTurns || stopped { break }
            walk(item, 0)
        }
        return turns.reversed()
    }
    private mutating func info(_ e: Node) -> ElementInfo<Node>? {
        visited += 1
        if stopped || visited > 3200 || !mayContinue() { stopped = true; return nil }
        return describe(e)
    }
    private mutating func walk(_ e: Node, _ depth: Int) {
        guard depth < 38, turns.count < maxTurns, let node = info(e) else { return }
        let kind = TranscriptRules.kind(node.role, node.classes)
        switch kind {
        case .skip: return
        case .group:
            for c in node.children.reversed() {
                if stopped || turns.count >= maxTurns { break }
                walk(c, depth + 1)
            }
        case .user, .answer:
            var pieces = [String](), size = 0, bad = false
            gather(e, node, 0, &pieces, &size, &bad)
            if stopped { return }
            let body = TextPolicy.plain(pieces.joined(separator: "\n"))
            if kind == .answer {
                if bad || size > 80000 || reply.count > 22 { invalidReply = true; return }
                if !body.isEmpty { reply.append(body) }
            } else {
                let response = reply.reversed().joined(separator: "\n\n")
                if !body.isEmpty && !bad && !invalidReply {
                    turns.append(Turn(user: body, assistant: response))
                } else {
                    // Count unavailable turns so a request for one turn cannot pull earlier ones.
                    turns.append(Turn(user: "", assistant: ""))
                }
                reply.removeAll(keepingCapacity: true); invalidReply = false
            }
        }
    }
    private mutating func gather(
        _ e: Node, _ node: ElementInfo<Node>, _ depth: Int, _ pieces: inout [String], _ size: inout Int,
        _ bad: inout Bool
    ) {
        if depth > 32 || size > 80000 { bad = true; return }
        if depth > 0 && TranscriptRules.kind(node.role, node.classes) == .skip { return }
        if node.role == "AXStaticText" || (node.role == "AXHeading" && node.children.isEmpty) {
            if let str = text(e), !str.isEmpty { pieces.append(str); size += str.utf16.count }
            return
        }
        for item in node.children {
            if bad || stopped { return }
            if let child = info(item) { gather(item, child, depth + 1, &pieces, &size, &bad) }
        }
    }
}

enum Transcript {
    static func container(_ field: AXUIElement) -> AXUIElement? {
        var cursor = field
        for _ in 0..<20 {
            guard let parent = AX.element(cursor, "AXParent") else { return nil }
            let names = AX.classes(parent)
            if names.contains("thread-scroll-container") || names.contains("peer/transcript")
                || names.contains(where: { $0.hasPrefix("group/thread-scroll-layout") })
            {
                return parent
            }
            if names.contains(where: {
                $0.hasPrefix("group/home-composer-layout") || $0 == "sidebar-navigation"
                    || $0 == "group/sidebar"
            }) {
                return nil
            }
            if ["AXWebArea", "AXWindow", "AXSheet", "AXDialog"].contains(
                AX.attr(parent, "AXRole") as? String ?? "")
            {
                return nil
            }
            cursor = parent
        }
        return nil
    }
    static func describe(_ e: AXUIElement, except field: AXUIElement) -> ElementInfo<AXUIElement>? {
        if CFEqual(e, field) { return nil }
        let keys = ["AXRole", "AXDOMClassList", "AXChildren"] as CFArray
        var values: CFArray?
        guard
            AXUIElementCopyMultipleAttributeValues(
                e, keys, AXCopyMultipleAttributeOptions(rawValue: 0), &values) == .success,
            let v = values as? [Any], v.count == 3, let role = v[0] as? String
        else { return nil }
        return ElementInfo(
            role: role, classes: v[1] as? [String] ?? [], children: v[2] as? [AXUIElement] ?? [])
    }
    static func readLimit(_ draft: String, _ options: HistoryOptions) -> Int {
        options.scope == .related && Guidance.needsReference(draft) ? 60 : options.scope.limit
    }
    static func select(
        _ turns: [Turn], draft: String, options: HistoryOptions, speed: Speed = .smart, style: Style = .smart
    ) -> History {
        let limit = Plan.build(draft, style: style, speed: speed).limit
        var sample = ContextRules.prepare(turns, draft: draft, scope: options.scope, budget: limit)
        let wide =
            turns.count > Scope.related.limit && sample.count == 0
            && readLimit(draft, options) > Scope.related.limit
        if wide {
            sample = ContextRules.prepare(turns, draft: draft, scope: .related, budget: limit, expanded: true)
        }
        if limit == 5000 && Plan.build(draft, style: style, speed: speed, history: sample).complex {
            sample = ContextRules.prepare(
                turns, draft: draft, scope: options.scope, budget: 12000, expanded: wide)
        }
        return sample
    }
    static func collect(
        _ composer: Composer, draft: String, options: HistoryOptions, skip: Bool, speed: Speed = .smart,
        style: Style = .smart
    ) async throws -> History {
        if let reason = options.reason(draft: draft, skip: skip) { return .empty(reason) }
        try Task.checkCancellation()
        guard let parent = container(composer.field) else { return .empty("未定位当前会话 · 仅当前草稿") }
        let root = AX.attr(parent, "AXChildren") as? [AXUIElement] ?? []
        let deadline = ProcessInfo.processInfo.systemUptime + 2.6
        var reader = TranscriptReader<AXUIElement>(
            limit: readLimit(draft, options),
            describe: { e in describe(e, except: composer.field) },
            text: { e in AX.attr(e, "AXValue") as? String },
            mayContinue: { !Task.isCancelled && ProcessInfo.processInfo.systemUptime < deadline })
        let turns = reader.read(root)
        try Task.checkCancellation()
        guard let current = container(composer.field), CFEqual(current, parent) else {
            throw Problem("会话已变化，未提交草稿")
        }
        if turns.isEmpty && reader.stopped { return .empty("读取超时 · 仅当前草稿") }
        let sample = select(turns, draft: draft, options: options, speed: speed, style: style)
        return reader.stopped ? History(turns: sample.turns, label: "部分上文 · " + sample.label) : sample
    }
}
