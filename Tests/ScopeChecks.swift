import Foundation

// Ephemeral scope and privacy constraints must survive both retry routes.
@main enum ScopeChecks {
    static func main() throws {
        let d = UserDefaults.standard
        let saved = d.volatileDomain(forName: UserDefaults.argumentDomain)
        defer { d.setVolatileDomain(saved, forName: UserDefaults.argumentDomain) }
        var settings: [String: Any] = [
            "v4.privacy": 0, "v4.single": false, "v4.mask": false, "v4.routing": 0,
            "disableProfile3": false, Profile.general.key: "演示偏好海棠",
        ]
        d.setVolatileDomain(settings, forName: UserDefaults.argumentDomain)
        var count = 0
        func check(_ ok: Bool, _ reason: String) {
            precondition(ok, reason); count += 1
        }
        let raw = "🌱前段。请整理笔记。中段。请整理笔记。后段。"
        let part = "请整理笔记。"
        let original = (raw as NSString).range(of: part)
        let other = (raw as NSString).range(of: part, options: .backwards)
        let standard = PrivacyPolicy(.standard, project: nil)
        var scope = RetryScope(standard, previous: nil)
        func allowed(_ partial: Bool, _ range: NSRange?, _ current: String) -> Bool {
            (try? scope.checkSelection(partial, range: range, original: raw, current: current)) != nil
        }
        check(allowed(false, nil, raw), "全文重试")
        check(!allowed(true, original, raw), "全文重试中出现选区")
        for reference in [false, true] {
            scope.passage = .selected(original, reference: reference)
            check(allowed(true, original, raw), "原选区")
            check(!allowed(true, other, raw), "同字异位")
            check(!allowed(false, nil, raw), "选区取消")
            check(!allowed(false, NSRange(location: 0, length: raw.utf16.count), raw), "全选")
            check(!allowed(true, original, raw + "新稿"), "原稿变化")
            check(!allowed(true, nil, raw), "选区不可核验")
            var selected = RunOptions.current
            selected.retryScope = scope
            let version = Revision(
                before: raw, after: raw + "改", at: Date(), style: .smart, speed: .smart, options: selected)
            check(version.options?.retryScope == scope && version.before == raw, "撤销保留全文")
            check(RunOptions.current.retryScope == nil, "单次范围不成为默认值")
        }
        let history = History(turns: [.init(user: "测试上文", assistant: "答复")], label: "测试")
        let draft = "请整理笔记，邮箱 demo@example.org。"
        func packet(_ state: RetryScope, extra: String = "", service: ModelService = .legacy) throws
            -> Delivery
        {
            try Delivery(
                draft, history: history, speed: .smart, style: .smart,
                service: service, extra: extra, retry: state)
        }
        for initial in [
            PrivacyPolicy(.isolated, project: nil), PrivacyPolicy(.standard, project: nil, onlyDraft: true),
            PrivacyPolicy(.standard, project: 1),
        ] {
            var isolated = RetryScope(initial, previous: nil)
            for _ in 0..<3 {
                let p = try packet(isolated, extra: "演示项目")
                let body = try p.preview()
                check(p.privacy.isolated && p.history.count == 0 && !p.guide.preferences, "保持隔离")
                check(!body.contains("演示项目") && !body.contains("演示偏好海棠") && !body.contains("测试上文"), "隔离标记")
                check(!isolated.record(p), "相同范围")
                isolated = RetryScope(
                    PrivacyPolicy(.standard, project: nil, previous: isolated.privacy),
                    previous: isolated)
            }
        }
        var regular = RetryScope(standard, previous: nil)
        let first = try packet(regular)
        check(!regular.record(first), "首次记录")
        let project = try packet(regular, extra: "项目初稿")
        check(regular.record(project), "项目变化需要确认")
        var changed = ModelService.legacy; changed.model = "demo"
        let receiver = try packet(regular, extra: "项目初稿", service: changed)
        check(regular.record(receiver), "接收模型变化需要确认")
        settings[Profile.general.key] = "另一条演示偏好"
        d.setVolatileDomain(settings, forName: UserDefaults.argumentDomain)
        let profile = try packet(regular, extra: "项目初稿", service: changed)
        check(regular.record(profile), "偏好变化需要确认")
        let policy = PrivacyPolicy(.local, project: PrivacyLevel.enhanced.rawValue, onlyDraft: true)
        let strict = RetryScope(policy, previous: nil)
        check((try? packet(strict)) == nil, "仅本机不随全局设置放宽")
        var local = ModelService(.custom)
        local.address = "http://127.0.0.1:12345/v1"; local.model = "demo"
        let p = try packet(strict, extra: "不可附加", service: local)
        check(p.envelope.masked && p.privacy.isolated && p.privacy.enhanced && p.mode == .local, "三类限制取交集")
        settings["v4.single"] = true; settings["v4.mask"] = true
        d.setVolatileDomain(settings, forName: UserDefaults.argumentDomain)
        let restricted = RetryScope(standard, previous: nil)
        settings["v4.single"] = false; settings["v4.mask"] = false
        d.setVolatileDomain(settings, forName: UserDefaults.argumentDomain)
        let retry = try packet(restricted)
        check(retry.cap == 1 && retry.envelope.masked, "单次和脱敏不可静默放宽")
        var choice = RunOptions.current
        choice.mask = TurnMask(history)
        let stale = History(turns: [.init(user: "测试上文", assistant: "变更")], label: "测试")
        check((try? choice.apply(stale)) == nil, "上文变化停止")
        check(
            choice.constrained(by: .init(enabled: false, automatic: false, scope: .one)).history.enabled
                == false,
            "全局关闭上文")
        print("PASS 重试范围、选区与隐私交集", count)
    }
}
