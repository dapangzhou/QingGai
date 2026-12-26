import AppKit
import SwiftUI
import Observation

enum Look: Int, CaseIterable {
    case mist, aurora, nebula
    var letter: String { ["A", "B", "C"][rawValue] }
    var name: String { ["极简玻璃", "极光流动", "星云灵动"][rawValue] }
    var note: String { ["单层光环 · 轻柔克制", "彗星拖尾 · 呼吸星光", "双层光环 · 星尘环绕"][rawValue] }
}
enum Run: Int, CaseIterable {
    case normal, deep, long
    var duration: Double { [3, 10, 35][rawValue] }
    var name: String { ["普通", "深度", "长等待"][rawValue] }
    var label: String { name + "  " + String(Int(duration)) + "s" }
    var reviewStart: Double { self == .deep ? 5.35 : 1000 }
}
enum Outcome: Int, CaseIterable {
    case success, review, failure, cancel, restore
    var name: String { ["成功", "核对", "失败", "取消", "还原"][rawValue] }
    var icon: String {
        [
            "checkmark.circle", "doc.on.doc", "exclamationmark.triangle", "stop.circle",
            "arrow.uturn.backward",
        ][rawValue]
    }
}
enum Phase: Int {
    case idle, prepare, context, generate, review, check, write, done, undoable, manual, error, cancelled,
        restoring, restored
    var name: String {
        [
            "准备就绪", "准备优化", "正在读取上文", "正在优化", "正在复核", "核对内容", "正在回填", "已优化", "点击还原", "请核对改动", "连接失败", "已取消",
            "正在还原", "已还原",
        ][rawValue]
    }
    var canStop: Bool { [.prepare, .context, .generate, .review].contains(self) }
    var processing: Bool { canStop || self == .check || self == .write }
    var success: Bool { self == .done || self == .undoable || self == .restoring || self == .restored }
}
struct Beat {
    var phase: Phase
    var age: Double
    var elapsed: Double
    var expanded: Double
    var morph: Double = 0
    var check: Double = 0
}
func unit(_ x: Double) -> Double { min(1, max(0, x)) }
func ease(_ t: Double) -> Double { let x = unit(t); return x * x * (3 - 2 * x) }
func rise(_ t: Double) -> Double { 1 - pow(1 - unit(t), 3) }

struct SequencePlan {
    var run: Run = .deep
    var result: Outcome = .success
    var finish: Double = 10
    var end: Double {
        finish + [4.4, 1.9, 2.1, 2.15, 2.3][result.rawValue]
    }
    func at(_ time: Double, animate: Bool = true, celebrate: Bool = true) -> Beat {
        let t = max(0, time), f = finish
        if t < f {
            let phase: Phase
            if t < 0.25 {
                phase = .prepare
            } else if t < 0.82 {
                phase = .context
            } else if t >= f - 0.36 {
                phase = .write
            } else if t >= f - 0.65 {
                phase = .check
            } else if t >= run.reviewStart {
                phase = .review
            } else {
                phase = .generate
            }
            let expansion = animate ? rise((t - 0.10) / 0.24) : 1
            return Beat(phase: phase, age: t, elapsed: t, expanded: expansion)
        }
        let u = t - f
        func shrink(_ start: Double) -> Double {
            animate ? 1 - ease((u - start) / 0.28) : (u < start ? 1 : 0)
        }
        func state(_ p: Phase, _ expanded: Double, _ a: Double = 1, _ b: Double = 1) -> Beat {
            Beat(phase: p, age: u, elapsed: f, expanded: expanded, morph: a, check: b)
        }
        switch result {
        case .success:
            if u >= 3.18 { return state(.undoable, 0) }
            if !celebrate { return state(.undoable, 0) }
            return state(
                .done, shrink(2.9), animate ? ease(u / 0.18) : 1, animate ? ease((u - 0.18) / 0.22) : 1)
        case .review: return state(.manual, 1)
        case .failure: return state(.error, 1)
        case .cancel: return u >= 1.75 ? state(.idle, 0) : state(.cancelled, shrink(1.47))
        case .restore:
            if u < 0.38 { return state(.restoring, animate ? rise(u / 0.27) : 1) }
            return u >= 2.02 ? state(.idle, 0) : state(.restored, shrink(1.74))
        }
    }
}
struct Choices: Codable, Equatable {
    var effects = 0, tempo = 1, theme = 0, density = 1, scale = 1
    var shine = true, glass = true, seconds = true, celebrate = true
    var slow = false
    var rate: Double { (tempo == 0 ? 0.78 : tempo == 1 ? 1 : 1.25) * (slow ? 0.5 : 1) }
    var diameter: Double { [30.0, 34, 38][max(0, min(2, scale))] }
    static let key = "lab.preferences"
    static var stored: Self {
        guard let data = UserDefaults.standard.data(forKey: key),
            let value = try? JSONDecoder().decode(Self.self, from: data)
        else { return Self() }
        return value
    }
}

@MainActor @Observable final class Playback {
    var choices: Choices {
        didSet {
            if persistent {
                UserDefaults.standard.set(try? JSONEncoder().encode(choices), forKey: Choices.key)
            }
            if choices.rate != oldValue.rate {
                origin = origin + (Self.now - stamp) * (playing ? oldValue.rate : 0); stamp = Self.now
            }
        }
    }
    var style: Look = .aurora
    var plan = SequencePlan()
    var playing = true
    var looping = true
    var zoomed = true
    var zoom = 2.0
    var showAppearance = false
    var showReview = false
    var empty = false
    var reduced = false
    var opaque = false
    var dragging = false
    var progress = 0.0
    var phase: Phase = .prepare
    var revision = 0
    var approvedExample = false
    var currentRun: Run { plan.run }
    var motion: Bool { !reduced && choices.effects != 2 }
    var full: Bool { motion && choices.effects == 0 }
    var glass: Bool { !opaque && choices.glass }
    var atEnd: Bool { progress >= plan.end - 0.001 }
    var simulationResult: Bool { phase == .done || phase == .undoable || phase == .restoring }
    @ObservationIgnored var stamp = Playback.now
    @ObservationIgnored var origin = 0.0
    @ObservationIgnored var resumeSeek = false
    @ObservationIgnored let persistent: Bool
    @ObservationIgnored var timer: Timer?
    @ObservationIgnored var accessibility: NSObjectProtocol?
    nonisolated static var now: Double { ProcessInfo.processInfo.systemUptime }
    init(persist: Bool = true) {
        persistent = persist; choices = persist ? .stored : Choices()
        refreshAccessibility()
    }
    func refreshAccessibility() {
        reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        opaque = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    }
    func start() {
        accessibility = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshAccessibility() }
        }
        replay()
    }
    func arm() {
        timer?.invalidate(); timer = nil
        if !playing { return }
        let t = Timer(timeInterval: 1.0 / 20, repeats: true) { [weak self] value in
            MainActor.assumeIsolated {
                guard let self else { value.invalidate(); return }
                self.poll()
            }
        }
        RunLoop.main.add(t, forMode: .common); timer = t
    }
    func clock(_ now: Double = Playback.now) -> Double {
        min(plan.end, max(0, origin + (playing ? max(0, now - stamp) * choices.rate : 0)))
    }
    func beat(_ t: Double) -> Beat { plan.at(t, animate: motion, celebrate: choices.celebrate) }
    func publish(_ t: Double) {
        progress = t
        let p = beat(t).phase
        if p != phase { phase = p }
    }
    func poll() {
        if dragging { return }
        let t = clock()
        if t >= plan.end {
            if looping { replay() } else { jump(plan.end, play: false) }
        } else {
            publish(t)
        }
    }
    func jump(_ t: Double, play: Bool) {
        origin = min(plan.end, max(0, t)); stamp = Self.now
        playing = play; publish(origin); revision += 1; arm()
    }
    func replay(_ run: Run? = nil) {
        let r = run ?? currentRun
        empty = false; approvedExample = false
        plan = SequencePlan(run: r, result: .success, finish: r.duration)
        jump(0, play: true)
    }
    func toggle() {
        if playing {
            jump(clock(), play: false)
        } else if atEnd || empty {
            replay()
        } else {
            jump(clock(), play: true)
        }
    }
    func beginSeek() {
        guard !dragging else { return }
        resumeSeek = playing; dragging = true
        jump(clock(), play: false)
    }
    func seek(_ x: Double) { empty = false; jump(x, play: false) }
    func endSeek() {
        if !dragging { return }
        dragging = false
        if resumeSeek && !atEnd { jump(progress, play: true) }
    }
    func outcome(_ result: Outcome, approved: Bool = false) {
        if result != .restore { approvedExample = approved && result == .success }
        let t = clock(), p = beat(t).phase
        looping = false; empty = false
        let f: Double
        if result == .restore {
            f = 0
        } else if result == .cancel && p.canStop {
            f = t
        } else {
            f = currentRun.duration
        }
        let r = currentRun
        plan = SequencePlan(run: r, result: result, finish: f)
        jump(f, play: true)
    }
    func idle(_ hidden: Bool = false) {
        looping = false; empty = hidden; approvedExample = false
        plan = SequencePlan(run: currentRun, result: .cancel, finish: 0)
        jump(plan.end, play: false)
    }
    func activate(_ p: Phase) {
        if p.canStop { outcome(.cancel); return }
        switch p {
        case .idle, .error: replay()
        case .done, .undoable: outcome(.restore)
        case .manual:
            if playing { jump(clock(), play: false) }
            showReview = true
        default: break
        }
    }
    func updateDefaults() {
        choices = Choices(); style = .aurora; zoom = 2; zoomed = true; looping = true; replay()
    }
    static let addedLimit = " 请在 100 字以内回答。"
    var candidate: String { Self.edited + (approvedExample ? Self.addedLimit : "") }
    var previewText: String { empty ? "输入一条消息" : simulationResult ? candidate : Self.original }
    static let original = "为什么有时白天也看得到月亮？"
    static let edited = "请用简单的语言解释，为什么有时白天也能看到月亮？这与月相和太阳的位置有什么关系？"
}
