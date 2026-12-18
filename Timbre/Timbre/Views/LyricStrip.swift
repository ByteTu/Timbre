import AppKit
import SwiftUI
import CoreText

struct StripPreview: NSViewRepresentable {
    let showControls: Bool
    func makeNSView(context: Context) -> LyricStrip {
        let view = LyricStrip(frame: .zero)
        view.previewInset = showControls ? 138 : 0
        view.displayFrame(Self.demo.frame(at: 1, duration: 13), time: 1, dots: false)
        installPreviewTimer(view, context: context)
        return view
    }
    func updateNSView(_ view: LyricStrip, context: Context) {
        view.previewInset = showControls ? 138 : 0
        view.needsDisplay = true
    }

    static let demo = Karaoke("[00:00]晚风轻轻吹过你的发梢\n[00:04]沿着星光走过长街，看远处的灯火一点一点亮起来，直到清晨第一缕阳光落在窗前", duration: 13)
    final class Coordinator {
        var timer: Timer?
        let start = ProcessInfo.processInfo.systemUptime

    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    static func dismantleNSView(_ nsView: LyricStrip, coordinator: Coordinator) {
        coordinator.timer?.invalidate()
        coordinator.timer = nil
    }
    private func installPreviewTimer(_ nsView: LyricStrip, context: Context) {
        if context.coordinator.timer == nil {
            let start = context.coordinator.start
            let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak nsView] _ in
                MainActor.assumeIsolated {
                    guard let view = nsView, view.window != nil, !view.bounds.isEmpty else { return }
                    let t = (ProcessInfo.processInfo.systemUptime - start).truncatingRemainder(dividingBy: 13)
                    view.displayFrame(Self.demo.frame(at: t, duration: 13), time: t, dots: false)
                }
            }
            context.coordinator.timer = timer
            RunLoop.main.add(timer, forMode: .common)
        }
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: LyricStrip, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 360, height: 38)
    }
}

final class LyricStrip: NSView {
    private var phrase = ""
    private var position = 0.0
    private var opacity = 1.0
    private var lift = 0.0
    private var pulse = 1.0
    private var line: CTLine?
    private var offsets = [CGFloat]()
    private var cachedFont = ""
    private var cachedText = ""
    private var lastOrigin: CGFloat?
    private var lastTime = -1.0
    private var lastStart = -1.0
    private var interval = 0.0
    private var currentWidth = 0.0
    private var isDots = false
    private var following = ""
    private var nextLine: CTLine?
    private var cachedNext = ""
    var previewInset: CGFloat = 0
    private var hardware = false
    var viewport: NSRect {
        if !hardware { return bounds.divided(atDistance: min(bounds.width, previewInset), from: .minXEdge).remainder }
        var area = visibleRect
        if let root = window?.contentView {
            area = area.intersection(convert(root.bounds, from: root))
        }
        return area.isEmpty ? .zero : area
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: hardware ? 1085 : NSView.noIntrinsicMetric, height: 30)
    }
    func configureHardware() {
        hardware = true
        invalidateIntrinsicContentSize()
        setContentHuggingPriority(.defaultLow, for: .horizontal)
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        // Prefer filling the strip, but let AppKit reserve space for system items.
        let expand = widthAnchor.constraint(greaterThanOrEqualToConstant: 1085)
        expand.priority = .init(rawValue: 749)
        expand.isActive = true
        allowedTouchTypes = [.direct]
        let one = NSClickGestureRecognizer(target: self, action: #selector(clickOnce))
        let two = NSClickGestureRecognizer(target: self, action: #selector(clickTwice))
        two.numberOfClicksRequired = 2
        let hold = NSPressGestureRecognizer(target: self, action: #selector(press(_:)))
        let swipe = NSPanGestureRecognizer(target: self, action: #selector(pan(_:)))
        for recognizer in [one, two, hold, swipe] as [NSGestureRecognizer] {
            recognizer.allowedTouchTypes = [.direct]
            addGestureRecognizer(recognizer)
        }
    }
    private var pendingTap: Task<Void,Never>?
    @objc private func clickOnce() {
        let style = BarOptions.shared.style
        guard style.tap else { return }
        pendingTap?.cancel()
        pendingTap = Task {
            if style.twice { try? await Task.sleep(for: .milliseconds(350)) }
            if !Task.isCancelled { BarDriver.shared.toggle() }
        }
    }
    @objc private func clickTwice() {
        let o = BarOptions.shared
        guard o.style.twice else { return }
        pendingTap?.cancel()
        o.select((o.style.theme + 1) % BarOptions.palette.count)
    }
    @objc private func press(_ sender: NSPressGestureRecognizer) {
        if sender.state == .began && BarOptions.shared.style.hold { BarDriver.shared.suspend() }
    }
    @objc private func pan(_ sender: NSPanGestureRecognizer) {
        guard sender.state == .ended else { return }
        let x = sender.translation(in: self).x
        let s = BarOptions.shared.style
        if x < -40 && s.forward { BarDriver.shared.skip(true) }
        if x > 40 && s.back { BarDriver.shared.skip(false) }
    }

    func displayFrame(_ frame: (Karaoke.Line, Double)?, time: Double, dots: Bool) {
        let s = BarOptions.shared.style
        interval = time - lastTime
        let start = frame?.0.start ?? -1
        if start != lastStart || interval < 0 || interval > 0.25 { lastOrigin = nil }
        lastStart = start
        lastTime = time
        phrase = frame?.0.text ?? (dots ? "•  •  •" : "")
        following = BarOptions.shared.showNext ? (frame?.0.following ?? "") : ""
        isDots = frame == nil && dots
        position = frame?.1 ?? (time * 2).truncatingRemainder(dividingBy: 7)
        opacity = 1
        lift = 0
        pulse = 0.65 + 0.35 * sin(time * 5)
        if let row = frame?.0 {
            let half = min(s.transition / 2, (row.end - row.start) / 3)
            if half > 0 && (s.transitionMode == 1 || s.transitionMode == 2) {
                let incoming = max(0, 1 - (time - row.start) / half)
                let outgoing = max(0, 1 - (row.end - time) / half)
                opacity = max(0.08, 1 - max(incoming,outgoing))
                if s.transitionMode == 2 { lift = (outgoing - incoming) * 14 }
            }
        } else if dots { opacity = pulse }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let options = BarOptions.shared
        let v = options.values, s = options.style
        let bg = BarOptions.color(v.background)
        bg.setFill()
        bounds.fill()
        guard !phrase.isEmpty, let ctx = NSGraphicsContext.current?.cgContext else { return }
        var box = viewport.insetBy(dx: s.margin, dy: 0)
        guard box.width > 0 else { return }
        let key = "\(v.font):\(s.weight):\(v.size):\(s.spacing)"
        if cachedFont != key || cachedText != phrase || cachedNext != following {
            let font = NSFontManager.shared.font(withFamily: v.font, traits: s.weight == 2 ? .boldFontMask : [],
                                                weight: [5,6,9][s.weight], size: v.size)
                ?? NSFont.systemFont(ofSize: v.size, weight: [NSFont.Weight.regular, .medium, .bold][s.weight])
            let attributes: [NSAttributedString.Key:Any] = [
                .font: font, .kern: s.spacing,
                NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true
            ]
            let built = CTLineCreateWithAttributedString(NSAttributedString(string: phrase, attributes: attributes))
            line = built
            cachedNext = following
            nextLine = following.isEmpty ? nil : CTLineCreateWithAttributedString(
                NSAttributedString(string: following, attributes: attributes))
            offsets = phrase.indices.map { CTLineGetOffsetForStringIndex(built, $0.utf16Offset(in: phrase), nil) }
            offsets.append(CTLineGetOffsetForStringIndex(built, phrase.utf16.count, nil))
            cachedFont = key
            cachedText = phrase
            lastOrigin = nil
        }
        guard let line, offsets.count > 1 else { return }
        var ascent: CGFloat = 0, descent: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, nil))
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.clip(to: box)
        let fit = StripLayout.fit(width: box.width, text: width)
        if fit < 1 {
            ctx.translateBy(x: box.midX, y: box.midY)
            ctx.scaleBy(x: fit, y: fit)
            ctx.translateBy(x: -box.midX, y: -box.midY)
            box = box.insetBy(dx: (box.width - width) / 2, dy: 0)
        }
        let index = max(0, min(offsets.count - 2, Int(position)))
        let a = offsets[index], b = offsets[index+1]
        let edge = a + (b - a) * max(0, min(1, position - Double(index)))
        var origin = StripLayout.origin(width: box.width, text: width, edge: edge,
                                        alignment: s.alignment, scroll: v.scroll)
        if width > box.width, v.scroll, origin > box.width - width, currentWidth == box.width, let lastOrigin,
           interval > 0 && interval < 0.15 && origin < lastOrigin && edge + lastOrigin < box.width * 0.88 {
            origin = lastOrigin + (origin - lastOrigin) * (1 - exp(-interval / 0.04))
        }
        currentWidth = box.width
        lastOrigin = origin
        let x = box.minX + origin
        let y = (box.midY - (ascent - descent) / 2).rounded() + lift
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.clip(to: box)
        ctx.textMatrix = .identity
        ctx.setAlpha(opacity)
        let ink = options.ink
        func drawRange(_ left: CGFloat, _ right: CGFloat, _ color: NSColor, focus: Bool = false) {
            guard right > left else { return }
            ctx.saveGState()
            defer { ctx.restoreGState() }
            if focus && s.zoom > 0 {
                let cx = x + (a + b) / 2
                ctx.translateBy(x: cx, y: box.midY)
                ctx.scaleBy(x: 1+s.zoom, y: 1+s.zoom)
                ctx.translateBy(x: -cx, y: -box.midY)
            }
            ctx.clip(to: CGRect(x: x + left, y: box.minY, width: right-left, height: box.height))
            ctx.setFillColor(color.cgColor)
            ctx.textPosition = CGPoint(x: x, y: y)
            if color == ink && s.theme == 7 {
                ctx.setTextDrawingMode(.clip)
                CTLineDraw(line, ctx)
                NSGradient(starting: ink, ending: .systemBlue)?.draw(in: CGRect(x: x, y: box.minY, width: width, height: box.height), angle: 0)
            } else { CTLineDraw(line, ctx) }
        }
        let pending = BarOptions.color(v.pending)
        if s.mode == 1 || isDots { drawRange(-3, width+3, ink) }
        else {
            let focus = s.mode == 2
            drawRange(focus ? b : edge, width+3, focus ? ink.withAlphaComponent(0.40) : pending)
            if focus { drawRange(-3, a, ink.withAlphaComponent(0.60)) }
            drawRange(focus ? a : -3, focus ? b : edge, ink, focus: focus)
            if s.glow > 0, position < Double(offsets.count-1) {
                let strength = s.transitionMode == 3 ? pulse : 1.0
                let center = CGPoint(x: x + (focus ? (a+b)/2 : edge), y: box.midY)
                NSGradient(starting: ink.withAlphaComponent(s.glow * strength), ending: ink.withAlphaComponent(0))?
                    .draw(fromCenter: center, radius: 0, toCenter: center, radius: min(15, v.size * 0.58), options: [])
            }
        }
        if let nextLine, width < box.width {
            let scale = 0.83
            let nextWidth = CTLineGetTypographicBounds(nextLine, nil, nil, nil) * scale
            if let nextX = StripLayout.nextX(width: box.width, currentEnd: origin + width, next: nextWidth) {
                ctx.saveGState()
                ctx.setFillColor(pending.withAlphaComponent(0.8).cgColor)
                ctx.translateBy(x: box.minX + nextX, y: box.midY)
                ctx.scaleBy(x: scale, y: scale)
                ctx.textPosition = CGPoint(x: 0, y: y - box.midY)
                CTLineDraw(nextLine, ctx)
                ctx.restoreGState()
            }
        }
        ctx.setAlpha(1)
        let fade = min(s.feather, box.width/7)
        if fade > 0, width > box.width {
            let mask = NSGradient(starting: bg, ending: bg.withAlphaComponent(0))
            if origin < -0.5 {
                mask?.draw(in: NSRect(x: box.minX, y: box.minY, width: min(fade, -origin), height: box.height), angle: 0)
            }
            if width + origin > box.width + 0.5 {
                let trailing = min(fade, width + origin - box.width)
                mask?.draw(in: NSRect(x: box.maxX-trailing, y: box.minY, width: trailing, height: box.height), angle: 180)
            }
        }
    }
}