import SwiftUI

struct Landscape: View, Equatable {
    let style: Look
    let dark: Bool
    var body: some View {
        Canvas(opaque: true, rendersAsynchronously: false) { ctx, size in
            let w = size.width, h = size.height
            let frame = Path(CGRect(origin: .zero, size: size))
            let muted = style == .mist
            let nebula = style == .nebula
            let violet = nebula ? 0xbc6dff : muted ? 0x939dc6 : 0x8962ff
            let cyan = nebula ? 0x8586ff : muted ? 0x8fbacb : 0x5ce3f6
            let blue = nebula ? 0x974bef : muted ? 0x7184a9 : 0x5682fa
            func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: w * x, y: h * y) }
            func glow(_ x: Double, _ y: Double, _ radius: Double, _ c: Int, _ alpha: Double) {
                ctx.fill(
                    frame,
                    with: .radialGradient(
                        Gradient(colors: [Color(hex: c, alpha), Color(hex: c, 0)]), center: pt(x, y),
                        startRadius: 0, endRadius: radius * w))
            }
            let top = dark ? (nebula ? 0x151127 : 0x151932) : (nebula ? 0xf5eaff : 0xedeffd)
            let base = dark ? (nebula ? 0x332250 : 0x24295a) : 0xe2eafa
            ctx.fill(
                frame,
                with: .linearGradient(
                    Gradient(colors: [Color(hex: top), Color(hex: base)]), startPoint: .zero,
                    endPoint: pt(0.85, 1)))
            glow(0.98, 0.75, 0.74, cyan, dark ? 0.39 : 0.51)
            glow(0.02, 0.57, 0.71, violet, dark ? 0.42 : 0.40)
            glow(0.61, 0.43, 0.53, dark ? 0x6f66db : 0xffffff, dark ? 0.24 : 0.73)
            glow(0.3, 1, 0.45, blue, 0.49)
            glow(0.79, -0.05, 0.4, blue, 0.16)
            let grid = Color(hex: dark ? 0xdde6ff : 0x6f68c8, dark ? 0.18 : 0.17)
            var dots = Path()
            for x in stride(from: 15.0, to: Double(w), by: 20) {
                for y in stride(from: 12.0, to: Double(h), by: 20) {
                    dots.addEllipse(in: circ(x, y, 0.65))
                }
            }
            ctx.fill(dots, with: .color(grid))
            func wave(_ k: Double, _ kind: Int) -> Path {
                var p = Path()
                switch kind {
                case 0:
                    p.move(to: pt(-0.08, 0.27 + k * 0.38))
                    p.addCurve(
                        to: pt(1.1, 0.56 + k * 0.4), control1: pt(0.28, 1.16 - k * 0.20),
                        control2: pt(0.48, 0.82 + k * 0.42))
                case 1:
                    p.move(to: pt(-0.08, 0.99 - k * 0.26))
                    p.addCurve(
                        to: pt(1.09, 0.14 + k * 0.48), control1: pt(0.31, 0.61 + k * 0.4),
                        control2: pt(0.78, 1.06 - k * 0.24))
                default:
                    p.move(to: pt(-0.1, 0.23 - k * 0.32))
                    p.addCurve(
                        to: pt(1.06, 0.05 + k * 0.27), control1: pt(0.28, -0.27 + k * 0.14),
                        control2: pt(0.73, 0.43 - k * 0.12))
                }
                return p
            }
            for kind in [2, 1, 0] {
                var band = wave(0, kind)
                band.addLine(to: pt(1.1, kind == 2 ? -0.1 : 1.2))
                band.addLine(to: pt(-0.1, kind == 2 ? -0.1 : 1.2))
                band.closeSubpath()
                let color = kind == 0 ? violet : cyan
                let opacity = kind == 2 ? 0.08 : 0.28
                let grad = Gradient(colors: [
                    Color(hex: color, opacity), Color(hex: dark ? blue : 0xffffff, opacity * 0.62),
                    Color(hex: color, opacity),
                ])
                ctx.fill(band, with: .linearGradient(grad, startPoint: pt(0, 0.6), endPoint: pt(1, 0.9)))
                let count = kind == 2 ? 12 : 30
                for i in 0...count {
                    let k = Double(i) / Double(count)
                    let value = (kind == 2 ? 0.2 : 1.0) * (i == 0 ? 0.57 : 0.28 * pow(1 - k, 1.4))
                    let grad = Gradient(colors: [
                        Color.white.opacity(value), Color(hex: dark ? 0x8fcaff : 0xffffff, value * 0.29),
                        Color.white.opacity(value),
                    ])
                    ctx.stroke(
                        wave(k, kind),
                        with: .linearGradient(grad, startPoint: pt(0, 0.3), endPoint: pt(1, 0.55)),
                        lineWidth: i == 0 ? 1.2 : 0.68)
                }
            }
            if !muted {
                let stars: [(Double, Double, Double)] = [
                    (0.18, 0.29, 5.6), (0.14, 0.32, 2), (0.79, 0.69, 4.8), (0.84, 0.66, 2.7),
                    (0.72, 0.22, 3.9), (0.36, 0.75, 2.9), (0.28, 0.23, 2.2), (0.89, 0.4, 1.7),
                ]
                for (x, y, r) in stars {
                    let p = pt(x, y)
                    ctx.fill(Path(star(p.x, p.y, r)), with: .color(.white.opacity(0.8)))
                }
                if nebula {
                    for i in 1...155 {
                        let a = Double(i)
                        let p = pt(
                            (0.61803 * a).truncatingRemainder(dividingBy: 1), 0.5 + 0.487 * sin(a * 13.25))
                        ctx.fill(
                            Path(ellipseIn: circ(p.x, p.y, i % 11 == 0 ? 1.4 : 0.6)),
                            with: .color(.white.opacity(0.7)))
                    }
                }
            }
        }.allowsHitTesting(false)
    }
}
struct Swatch: View {
    let style: Look
    var body: some View {
        ZStack {
            let mist = style == .mist
            let nova = style == .nebula
            let c: [Color] =
                mist
                ? [Color(hex: 0xdce7ff), Color(hex: 0xaebbe1)]
                : nova
                    ? [Color(hex: 0x382952), Color(hex: 0x211739)]
                    : [Color(hex: 0x6564fb), Color(hex: 0x392b87)]
            RoundedRectangle(cornerRadius: 12).fill(
                LinearGradient(colors: c, startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle().stroke(.white.opacity(0.25), lineWidth: 1.2).padding(9)
            Circle().trim(from: 0.02, to: 0.78).stroke(
                AngularGradient(
                    colors: mist
                        ? [.white, .white.opacity(0.2)]
                        : [.white, Color(hex: 0x69f4ff), Color(hex: nova ? 0xff83fd : 0x907bff), .clear],
                    center: .center), style: StrokeStyle(lineWidth: 1.8, lineCap: .round)
            ).padding(9).rotationEffect(.degrees(-44))
            if nova {
                Circle().trim(from: 0.12, to: 0.84).stroke(Color(hex: 0xd18afb), lineWidth: 0.8).padding(6)
                ForEach(0..<9, id: \.self) { i in
                    Circle().fill(.white.opacity(0.85)).frame(width: i % 2 == 0 ? 2 : 1.2).offset(y: 18)
                        .rotationEffect(.degrees(Double(i) * 40))
                }
            }
            Image(systemName: "sparkles").font(.system(size: 15, weight: .medium)).foregroundStyle(.white)
        }.frame(width: 46, height: 46).accessibilityHidden(true)
    }
}
