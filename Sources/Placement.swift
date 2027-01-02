import AppKit

// All coordinates below are in AppKit points. Only ratios and short edge distances persist.
struct WindowPin: Codable, Equatable {
    struct Axis: Codable, Equatable {
        let fraction: Double
        let edge: Double?
        init(_ point: Double, origin: Double, span: Double) {
            let distance = min(max(0, point - origin), span)
            fraction = unit(distance / max(span, 1))
            let near = min(distance, span - distance)
            edge = near <= min(80, span * 0.18) ? near : nil
        }
        func position(_ origin: Double, _ span: Double) -> Double {
            if let edge, edge >= 0, edge < span * 0.45 {
                return origin + (fraction < 0.5 ? edge : span - edge)
            }
            return origin + unit(fraction) * span
        }
    }
    let x: Axis, y: Axis
    init(_ point: CGPoint, in window: CGRect) {
        x = Axis(point.x, origin: window.minX, span: window.width)
        y = Axis(point.y, origin: window.minY, span: window.height)
    }
    func center(in w: CGRect) -> CGPoint {
        CGPoint(x: x.position(w.minX, w.width), y: y.position(w.minY, w.height))
    }
}

struct PinStore {
    static let savedKey = "placement32.point"
    static let lockKey = "placement32.locked"
    static let snapKey = "placement32.snap"
    let defaults: UserDefaults
    init(_ d: UserDefaults = .standard) { defaults = d }
    var locked: Bool {
        get { defaults.bool(forKey: Self.lockKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.lockKey) }
    }
    var snapping: Bool { defaults.bool(forKey: Self.snapKey) }
    var saved: WindowPin? {
        get {
            guard let data = defaults.data(forKey: Self.savedKey) else { return nil }
            return try? JSONDecoder().decode(WindowPin.self, from: data)
        }
        nonmutating set {
            if let p = newValue, let data = try? JSONEncoder().encode(p) {
                defaults.set(data, forKey: Self.savedKey)
            } else {
                defaults.removeObject(forKey: Self.savedKey)
            }
        }
    }
    func reset() { saved = nil; locked = false }
}

struct PlacementArea: Equatable {
    let window: CGRect
    let displays: [CGRect]
    init?(window: CGRect, screens: [CGRect]) {
        guard !window.isNull, window.width >= 56, window.height >= 48 else { return nil }
        self.window = window
        displays = screens.map { window.intersection($0) }.filter {
            !$0.isNull && $0.width >= 56 && $0.height >= 48
        }
        if displays.isEmpty { return nil }
    }
    static func fromAX(_ rect: CGRect, top: Double) -> CGRect {
        CGRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height)
    }
    func visible(_ p: CGPoint) -> CGRect {
        func distance(_ b: CGRect) -> Double {
            let x = max(0, b.minX - p.x, p.x - b.maxX), y = max(0, b.minY - p.y, p.y - b.maxY)
            return x * x + y * y
        }
        return displays.min { distance($0) < distance($1) }!
    }
    func automatic(_ field: CGRect) -> CGPoint {
        let ref = CGPoint(x: field.maxX - 17, y: field.maxY + 26)
        let v = visible(ref)
        let y = ref.y + 24 <= v.maxY ? ref.y : field.minY - 26
        return Self.clamp(CGPoint(x: ref.x, y: y), in: v)
    }
    static func clamp(_ p: CGPoint, in v: CGRect, snap: Bool = false) -> CGPoint {
        func coordinate(_ x: Double, _ low: Double, _ high: Double) -> Double {
            if snap && x <= low + 12 { return low }
            if snap && x >= high - 12 { return high }
            return max(low, min(x, high))
        }
        return CGPoint(
            x: coordinate(p.x, v.minX + 26, v.maxX - 26), y: coordinate(p.y, v.minY + 24, v.maxY - 24))
    }
}

enum QuickAction: String {
    case interview = "访谈", studio = "工作台", isolated = "隔离"
    case optimize = "优化", focus = "定位输入框", preview = "上文", draft = "仅草稿", more = "•••"
    case undo = "撤销", compare = "对比", again = "再优化", stop = "停止", retry = "重试", verify = "核对"
    var title: String { self == .more ? "更多" : rawValue }
    var span: Double { self == .more ? 36 : max(46, Double(rawValue.count) * 13 + 20) }
}
struct PointerPress {
    let start: CGPoint
    let phase: Phase
    let started: Double
    let action: QuickAction?
    let fromBar: Bool
    let locked: Bool
    private(set) var moved = false
    mutating func sample(_ p: CGPoint) {
        if hypot(p.x - start.x, p.y - start.y) >= 4 { moved = true }
    }
    func accepts(_ p: Phase, started current: Double, action hit: QuickAction?, onBar: Bool) -> Bool {
        !moved && started == current && phase.controlPhase == p.controlPhase
            && action != nil && action == hit && fromBar == onBar
    }
}
struct Grip {
    let offset: CGPoint
    var cursor: CGPoint
    init(_ p: CGPoint, pin: CGPoint) {
        offset = CGPoint(x: p.x - pin.x, y: p.y - pin.y); cursor = p
    }
    func pin(in v: CGRect) -> CGPoint {
        PlacementArea.clamp(CGPoint(x: cursor.x - offset.x, y: cursor.y - offset.y), in: v)
    }
}
