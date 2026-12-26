import AppKit

@MainActor func runChecks(_ m: Playback, _ window: NSWindow) {
    #if FILM
        if CommandLine.arguments.contains("--film") { exportComparison(window) }
    #endif
    var count = 0
    func check(_ ok: Bool, _ name: String) {
        if !ok { print("FAIL", name); exit(1) }
        count += 1
    }
    for r in Run.allCases {
        let seq = SequencePlan(run: r, finish: r.duration)
        check(seq.at(0).phase == .prepare, "press")
        check(seq.at(0.4).phase == .context, "context")
        check(seq.at(1.5).phase == .generate, "generation")
        check(seq.at(r.duration - 0.5).phase == .check, "guard")
        check(!seq.at(r.duration - 0.3).phase.canStop, "lock write")
        check(seq.at(r.duration + 0.1).phase == .done, "validated")
        check(seq.at(r.duration + 0.5).check == 1, "draw checkmark")
        check(seq.at(r.duration + 3.3).phase == .undoable, "settle")
        check(seq.at(r.duration + 0.1, celebrate: false).phase == .undoable, "no celebration")
        let samples = stride(from: 0.0, to: seq.end, by: 1 / 60.0).map { seq.at($0) }
        check(samples.allSatisfy { (0...1).contains($0.expanded) && $0.elapsed <= r.duration }, "bounded")
        check(samples.contains { $0.phase == .review } == (r == .deep), "review only deep")
        m.replay(r); m.beginSeek(); m.seek(r.duration - 0.12)
        m.activate(m.phase); check(m.phase == .write, "cannot cancel paste"); m.endSeek()
        m.jump(1.65, play: false); m.activate(m.phase); check(m.phase == .cancelled, "cancel")
        m.jump(m.plan.end, play: false); check(m.phase == .idle, "cancelled idle")
    }
    m.outcome(.failure); check(m.phase == .error, "failure")
    m.activate(m.phase); check(m.phase == .prepare, "retry")
    m.outcome(.review); check(m.phase == .manual, "wait user")
    m.outcome(.success, approved: true)
    check(m.previewText == Playback.edited + Playback.addedLimit, "manual text kept")
    m.activate(m.phase); check(m.phase == .restoring, "restore")
    m.jump(m.plan.end, play: false); check(m.previewText == Playback.original, "restore original")
    m.idle(true); check(m.empty, "hide"); m.idle(); check(!m.empty, "appear")
    m.choices.slow = true; check(m.choices.rate == 0.5, "half speed")
    m.updateDefaults(); check(m.choices == Choices() && m.style == .aurora, "defaults")
    m.reduced = true; m.opaque = true; check(!m.glass && !m.motion && !m.full, "accessibility")
    m.reduced = false; m.opaque = false
    let orb = Orb(clock: m)
    orb.frame = CGRect(x: 0, y: 0, width: 728, height: 160)
    window.contentView = orb
    window.setContentSize(orb.frame.size)
    window.contentView?.layoutSubtreeIfNeeded()
    orb.birth = Playback.now - 2
    for s in Look.allCases {
        m.style = s
        for mode in 0...2 {
            m.choices.density = mode
            for r in Run.allCases {
                m.replay(r)
                for t in [0.46, 1.6, r.duration - 0.14, r.duration + 0.68, r.duration + 3.5] {
                    m.jump(t, play: false)
                    orb.drawAt(Playback.now)
                    let rect = orb.hit
                    check(orb.bounds.contains(rect) && rect.width > 0, "in bounds")
                    if orb.visiblePhase.processing || orb.visiblePhase == .done {
                        check(orb.heading.opacity > 0.6, "heading fits \(s) \(mode) \(t) \(orb.visiblePhase)")
                    }
                    check(orb.stop.isHidden != orb.visiblePhase.canStop, "matched cancel zone")
                }
            }
        }
    }
    for result in Outcome.allCases {
        m.outcome(result)
        m.jump(m.plan.finish + 0.55, play: false); orb.drawAt(Playback.now)
        check(orb.heading.opacity > 0.8, "outcome \(result)")
    }
    m.replay(.long)
    for (t, msg) in [(12.2, "模型处理中"), (24.5, "本次处理较久"), (31.9, "仍在等待，可取消")] {
        m.jump(t, play: false); orb.drawAt(Playback.now)
        check((orb.heading.string as? NSAttributedString)?.string == msg, "slow network")
        check(orb.heading.opacity > 0.75, "long text fits")
    }
    m.choices = Choices(); m.zoomed = true; m.zoom = 2
    m.replay(.deep); m.jump(3.8, play: false)
    let board = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 1640, pixelsHigh: 520, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: board)!
    NSGraphicsContext.current = ctx
    let g = ctx.cgContext
    g.translateBy(x: 0, y: 520); g.scaleBy(x: 2, y: -2)
    // Standalone bitmap contexts use the opposite text coordinate system from the flipped AppKit view.
    CATransaction.begin(); CATransaction.setDisableActions(true)
    for l in [orb.heading, orb.time, orb.detail, orb.cta] {
        l.setAffineTransform(CGAffineTransform(scaleX: 1, y: -1))
    }
    CATransaction.commit()
    for (i, s) in Look.allCases.enumerated() {
        let x = Double(i) * 274
        m.style = s
        let c = [(0xc9d2ed, 0xdbeaf9), (0xbaadfa, 0x99e7fc), (0x281947, 0x474289)][i]
        let colors = [ink(c.0), ink(c.1)] as CFArray
        g.saveGState(); g.clip(to: CGRect(x: x, y: 0, width: 274, height: 260))
        g.drawLinearGradient(
            CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors, locations: nil)!,
            start: CGPoint(x: x, y: 0), end: CGPoint(x: x + 274, y: 260), options: [])
        let txt = NSAttributedString(
            string: s.letter + "    " + s.name,
            attributes: [
                .font: NSFont.systemFont(ofSize: 15, weight: .semibold),
                .foregroundColor: tone(i == 2 ? 0xf1eeff : 0x262344),
            ])
        g.saveGState(); g.translateBy(x: x + 137, y: 53); g.scaleBy(x: 1, y: -1);
        txt.draw(at: CGPoint(x: -txt.size().width / 2, y: 0)); g.restoreGState()
        for (j, t) in [3.8, 6.8, 10.71].enumerated() {
            m.jump(t, play: false); orb.dark = i == 2; orb.drawAt(Playback.now)
            g.saveGState(); g.translateBy(x: x + 137, y: 96 + CGFloat(j) * 59)
            g.scaleBy(x: 1.03, y: 1.03);
            g.translateBy(x: -orb.group.bounds.width / 2, y: -orb.group.bounds.height / 2)
            orb.group.render(in: g); g.restoreGState()
        }
        g.restoreGState()
    }
    ctx.flushGraphics(); NSGraphicsContext.restoreGraphicsState()
    if let arg = CommandLine.arguments.firstIndex(of: "--samples"), arg + 1 < CommandLine.arguments.count {
        let dest = URL(fileURLWithPath: CommandLine.arguments[arg + 1])
        do {
            try board.representation(using: .png, properties: [:])!.write(
                to: dest, options: .withoutOverwriting)
        } catch { print("Sample export failed", error.localizedDescription); exit(2) }
    }
    print(
        "PASS \(count) · 3 styles, 3 durations, 3 densities, 5 outcomes, reduced motion, user review, restored text"
    )
    exit(0)
}
