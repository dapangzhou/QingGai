import AppKit
import SwiftUI

enum Phase: Int {
    case idle, context, generate, review, check, write, done, undoable, manual, error, cancelled, restoring,
        restored, info
    var name: String {
        [
            "优化提示词", "正在读取上文", "正在优化", "正在复核", "核对内容", "正在回填", "已优化", "撤销上次优化", "请核对改动", "优化失败", "已取消", "正在还原",
            "已还原", "保留原稿",
        ][rawValue]
    }
    var canStop: Bool { self == .context || self == .generate || self == .review }
    // The label collapses after two seconds, but the arrow still does the same thing.
    var controlPhase: Phase { self == .done ? .undoable : self }
    var processing: Bool { canStop || self == .check || self == .write }
    var success: Bool { self == .done || self == .undoable || self == .restoring || self == .restored }
}
func unit(_ x: Double) -> Double { min(1, max(0, x)) }
func ease(_ t: Double) -> Double { let x = unit(t); return x * x * (3 - 2 * x) }
func rise(_ t: Double) -> Double { 1 - pow(1 - unit(t), 3) }
enum Timing {
    static var now: Double { ProcessInfo.processInfo.systemUptime }
}

struct MistOptions: Equatable {
    var effects = 0, tempo = 1, theme = 0, density = 1, scale = 1
    var shine = true, glass = true, seconds = true, celebrate = true
    var reduced = false, opaque = false
    var smart = true, tools = true, feedback = true
    var rate: Double { tempo == 0 ? 0.78 : tempo == 1 ? 1 : 1.25 }
    var diameter: Double { [28.0, 34, 40][max(0, min(2, scale))] }
    var motion: Bool { !reduced && effects != 2 }
    var full: Bool { motion && effects == 0 }
    var transparent: Bool { glass && !opaque }
    @MainActor static var current: Self {
        let d = UserDefaults.standard
        func n(_ key: String, _ value: Int) -> Int { d.object(forKey: "mist." + key) as? Int ?? value }
        return Self(
            effects: n("effects", 0), tempo: n("tempo", 1), theme: n("theme", 0), density: n("density", 1),
            scale: n("scale", 1),
            shine: !d.bool(forKey: "mist.noShine"), glass: !d.bool(forKey: "mist.noGlass"),
            seconds: !d.bool(forKey: "mist.noSeconds"), celebrate: !d.bool(forKey: "mist.noSuccess"),
            reduced: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
            opaque: NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency,
            smart: !d.bool(forKey: "mist.noSmart"),
            tools: !d.bool(forKey: "mist.noTools") && d.integer(forKey: "v4.placement") != 1,
            feedback: !d.bool(forKey: "mist.noFeedback"))
    }
}
struct HUD: Equatable {
    var phase: Phase = .idle
    var started: Double = 0
    var elapsed: Double = 0
    var count = 0
    var speed: Speed = .smart
    var delta = ""
    var title = ""
    var tip = ""
    var retry = false
    var hiddenMode = false
    var preview = false
    var fallback: Phase = .idle
    var browsing = false, empty = false, waiting = false
    var verified: Double = 0
    var useFocus: Bool { browsing || empty }
    func phaseAt(_ now: Double) -> Phase {
        guard verified > 0, phase == .done || phase == .undoable else { return phase }
        let age = now - verified
        return age >= 8 ? .idle : age >= 2 ? .undoable : .done
    }
}
struct Beat {
    let phase: Phase, age: Double, elapsed: Double, expanded: Double, morph: Double, check: Double
}
struct MistTimeline {
    var state = HUD()
    var changed = 0.0
    mutating func enter(_ new: HUD, at now: Double) {
        if new.phase != state.phase || new.started != state.started { changed = now }
        state = new
    }
    func sample(at now: Double, options k: MistOptions) -> Beat {
        let age = max(0, now - changed), u = age * k.rate
        let elapsed = state.phase.processing ? max(0, now - state.started) : state.elapsed
        var p = state.phaseAt(now)
        var open = 1.0
        func shrink(_ start: Double) -> Double {
            k.motion ? 1 - ease((age - start) * k.rate / 0.28) : (age < start ? 1 : 0)
        }
        switch p {
        case .idle, .undoable: open = 0
        case .context, .generate, .review, .check, .write:
            open = k.motion ? rise((elapsed * k.rate - 0.10) / 0.24) : 1
        case .done:
            let passed = state.verified > 0 ? now - state.verified : age
            open = k.motion && k.celebrate ? 1 - ease((passed - 1.82) / 0.18) : 1
            if passed >= 2 { p = .undoable; open = 0 }
        case .cancelled, .restored:
            open = shrink(1.42)
            if open <= 0 { p = state.fallback }
        case .restoring: open = k.motion ? rise(u / 0.26) : 1
        case .manual: open = shrink(4.7)
        default: break
        }
        return Beat(
            phase: p, age: age, elapsed: elapsed, expanded: open, morph: k.motion ? ease(u / 0.18) : 1,
            check: k.motion ? ease((u - 0.18) / 0.22) : 1)
    }
}
