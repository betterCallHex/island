import AppKit

struct IslandState {
    var presentation: Presentation
    var primary: Activity?
    var secondary: Activity?
}

@MainActor
final class IslandView: NSView {
    private static let earRadius: CGFloat = 6
    private static let bubbleIconBox = CGSize(width: 16, height: 16)
    private static let hiddenBlur: CGFloat = 8

    var onHover: (HoverZone?) -> Void = { _ in }
    var onClick: () -> Void = {}

    private let body = CALayer()
    private let leftEar = CAShapeLayer()
    private let rightEar = CAShapeLayer()
    private let bubble = CALayer()
    private let bubbleIcon = Icon()
    private let compact = CompactContent()
    private let expanded = ExpandedContent()
    private var presentation = Presentation.idle
    private var layout: Layout?
    private var centerX: CGFloat = 0
    private var footprint = CGRect.zero
    private var zone: HoverZone?
    private var hoverArea: NSTrackingArea?
    private var settling: DispatchWorkItem?

    private let canvas = CALayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        layer = CALayer()
        wantsLayer = true
        layerUsesCoreImageFilters = true
        canvas.isGeometryFlipped = true
        layer?.addSublayer(canvas)
        buildLayers(in: canvas)
    }

    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseEntered(with event: NSEvent) { track(event) }

    override func mouseMoved(with event: NSEvent) { track(event) }

    override func mouseExited(with event: NSEvent) { enter(nil) }

    override func mouseUp(with event: NSEvent) {
        guard zone == .handle || zone == .body else { return }
        onClick()
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.frame = bounds
        canvas.frame = bounds
        CATransaction.commit()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let tracking = NSTrackingArea(
            rect: flipped(footprint),
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways],
            owner: self
        )
        addTrackingArea(tracking)
        hoverArea = tracking
    }

    func render(_ state: IslandState, layout: Layout, motion: Motion) {
        let scale = window?.backingScaleFactor ?? 2
        let wasExpanded = presentation == .expanded
        presentation = state.presentation
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        compact.update(state.primary, scale: scale, motion: motion)
        expanded.update(state.primary, scale: scale)
        let tint = NSColor.tint(state.secondary?.tint)
        bubbleIcon.show(state.secondary?.icon, tint: tint, box: Self.bubbleIconBox, scale: scale)

        let slot = layout.slot(trailingWidth: compact.trailingWidth)
        let compactFrame = layout.frame(for: .compact, slot: slot)
        let minimalFrame = layout.frame(for: .minimal)
        let expandedWidth = layout.expandedWidth(trailingWidth: expanded.trailingWidth)
        let expandedHeight = expanded.layout(
            width: expandedWidth,
            layout: layout,
            spring: wasExpanded && state.presentation == .expanded ? motion.shape : nil,
            motion: motion
        )
        let outline = layout.frame(
            for: state.presentation,
            slot: slot,
            expanded: CGSize(width: expandedWidth, height: expandedHeight)
        )
        let anchor = CGPoint(x: bounds.midX, y: layout.topInset)
        let minimal = state.presentation == .minimal

        shapeIsland(outline, anchor: anchor, layout: layout, presentation: state.presentation, motion: motion)
        compact.layout(leading: minimal ? minimalFrame : compactFrame, compact: compactFrame, minimal: minimal, motion: motion)
        reveal(compact.group, state.presentation == .compact || minimal, hiddenScale: 1.2, motion: motion)
        reveal(expanded.group, state.presentation == .expanded, hiddenScale: 0.85, motion: motion)
        let bubbleSlot = placeBubble(
            visible: minimal,
            outline: outline,
            resting: minimalFrame,
            anchor: anchor,
            layout: layout,
            motion: motion
        )
        CATransaction.commit()
        settle(after: motion.settlingDuration)

        self.layout = layout
        centerX = anchor.x
        let island = outline.offsetBy(dx: anchor.x, dy: anchor.y)
        let resting = (state.secondary == nil ? compactFrame : minimalFrame).offsetBy(dx: anchor.x, dy: anchor.y)
        let next = [state.primary == nil ? nil : resting, state.secondary == nil ? nil : bubbleSlot]
            .compactMap { $0 }
            .reduce(island) { $0.union($1) }
        guard next != footprint else { return }
        footprint = next
        updateTrackingAreas()
    }

    private func track(_ event: NSEvent) {
        guard let layout else { return }
        let point = flipped(convert(event.locationInWindow, from: nil))
        enter(layout.hoverZone(at: point, centerX: centerX))
    }

    private func enter(_ next: HoverZone?) {
        guard next != zone else { return }
        zone = next
        onHover(next)
    }

    private func buildLayers(in root: CALayer) {
        body.backgroundColor = .black
        body.cornerCurve = .continuous
        body.masksToBounds = true
        body.anchorPoint = CGPoint(x: 0.5, y: 0)
        body.opacity = 0
        body.addSublayer(compact.group)
        body.addSublayer(expanded.group)
        for group in [compact.group, expanded.group] {
            group.opacity = 0
            group.isHidden = true
        }

        leftEar.path = Self.earPath(mirrored: false)
        rightEar.path = Self.earPath(mirrored: true)
        leftEar.anchorPoint = CGPoint(x: 1, y: 0)
        rightEar.anchorPoint = CGPoint(x: 0, y: 0)
        for ear in [leftEar, rightEar] {
            ear.bounds = CGRect(x: 0, y: 0, width: Self.earRadius, height: Self.earRadius)
            ear.fillColor = .black
            ear.opacity = 0
        }

        bubble.backgroundColor = .black
        bubble.opacity = 0
        bubble.isHidden = true
        bubble.addSublayer(bubbleIcon.layer)

        for layer in [leftEar, rightEar, body, bubble] {
            root.addSublayer(layer)
        }
    }

    /// `outline` is relative to the notch's center, so the island can grow on one side only,
    /// as the minimal presentation does. The layer's own coordinates keep the notch's center at
    /// zero, which lets the content groups ignore which way the outline grows.
    private func shapeIsland(_ outline: CGRect, anchor: CGPoint, layout: Layout, presentation: Presentation, motion: Motion) {
        body.maskedCorners = layout.notch.isHardware
            ? [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
            : [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        body.spring(position: CGPoint(x: anchor.x + outline.midX, y: anchor.y), motion.shape)
        body.spring(bounds: CGRect(x: outline.minX, y: 0, width: outline.width, height: outline.height), motion.shape)
        body.spring(cornerRadius: layout.cornerRadius(for: presentation, height: outline.height), motion.shape)
        leftEar.spring(position: CGPoint(x: anchor.x + outline.minX, y: 0), motion.shape)
        rightEar.spring(position: CGPoint(x: anchor.x + outline.maxX, y: 0), motion.shape)

        let visible = presentation != .idle
        guard layout.notch.isHardware else {
            body.spring(opacity: visible ? 1 : 0, visible ? motion.fade : motion.conceal)
            return
        }
        guard visible else { return }
        for layer in [body, leftEar, rightEar] {
            layer.opacity = 1
        }
    }

    /// Runs once the springs of the last render have come to rest: hides what is invisible and
    /// drops the blur filters, so a settled island composites as plain layers and a spinner in
    /// it never runs through Core Image. Each new render reschedules it.
    private func settle(after delay: Double) {
        settling?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.settle() }
        }
        settling = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func settle() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if presentation == .idle, layout?.notch.isHardware == true {
            for layer in [body, leftEar, rightEar] {
                layer.opacity = 0
            }
        }
        for group in [compact.group, expanded.group] {
            group.filters = nil
            group.isHidden = group.opacity == 0
        }
        bubble.isHidden = bubble.opacity == 0
        CATransaction.commit()
    }

    private func reveal(_ group: CALayer, _ visible: Bool, hiddenScale: CGFloat, motion: Motion) {
        let target: Float = visible ? 1 : 0
        if visible {
            group.isHidden = false
        }
        if motion.effects, group.filters == nil, group.opacity != target {
            group.filters = [Self.blurFilter(radius: visible ? Self.hiddenBlur : 0)]
        }
        group.spring(opacity: target, visible ? motion.fade : motion.conceal)
        group.spring("transform.scale", to: visible || !motion.effects ? 1 : hiddenScale, motion.shape)
        guard group.filters != nil else { return }
        group.spring("filters.blur.inputRadius", to: visible ? 0 : Self.hiddenBlur, visible ? motion.fade : motion.conceal)
    }

    /// The detached minimal presentation: it is pulled out from under the trailing end of the
    /// island and tucks back under it when it goes.
    private func placeBubble(
        visible: Bool,
        outline: CGRect,
        resting: CGRect,
        anchor: CGPoint,
        layout: Layout,
        motion: Motion
    ) -> CGRect {
        let diameter = layout.bubbleDiameter
        let edge = anchor.x + outline.maxX
        let centerX = visible ? edge + Layout.bubbleGap + diameter / 2 : edge - diameter / 2
        if visible {
            bubble.isHidden = false
        }
        bubble.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
        bubble.cornerRadius = diameter / 2
        bubbleIcon.layer.position = CGPoint(x: diameter / 2, y: diameter / 2)
        bubble.spring(position: CGPoint(x: centerX, y: anchor.y + diameter / 2), motion.shape)
        bubble.spring(opacity: visible ? 1 : 0, visible ? motion.fade : motion.conceal)
        bubble.spring("transform.scale", to: visible ? 1 : 0.4, motion.shape)
        let visibleMinX = anchor.x + resting.maxX + Layout.bubbleGap
        return CGRect(x: visibleMinX, y: anchor.y, width: diameter, height: diameter)
    }

    private func flipped(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: bounds.height - rect.maxY, width: rect.width, height: rect.height)
    }

    private func flipped(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x, y: bounds.height - point.y)
    }

    private static func blurFilter(radius: CGFloat) -> CIFilter {
        let filter = CIFilter(name: "CIGaussianBlur")!
        filter.name = "blur"
        filter.setValue(radius, forKey: kCIInputRadiusKey)
        return filter
    }

    private static func earPath(mirrored: Bool) -> CGPath {
        let radius = earRadius
        let path = CGMutablePath()
        let outer: CGFloat = mirrored ? radius : 0
        let inner: CGFloat = mirrored ? 0 : radius
        path.move(to: CGPoint(x: outer, y: 0))
        path.addLine(to: CGPoint(x: inner, y: 0))
        path.addLine(to: CGPoint(x: inner, y: radius))
        path.addArc(
            tangent1End: CGPoint(x: inner, y: 0),
            tangent2End: CGPoint(x: outer, y: 0),
            radius: radius
        )
        path.closeSubpath()
        return path
    }
}
