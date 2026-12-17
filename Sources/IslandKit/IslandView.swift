import AppKit

struct IslandState {
    var presentation: Presentation
    var activities: [Activity]
    var controlsFor: String?
    var showsCount = true
}

@MainActor
final class IslandView: NSView {
    private static let earRadius: CGFloat = 6
    private static let hiddenBlur: CGFloat = 8

    var onHover: (HoverZone?) -> Void = { _ in }
    var onClick: (String?) -> Void = { _ in }
    var onControl: (MediaControl) -> Void = { _ in }
    var onAppearance: () -> Void = {}

    private let body = CALayer()
    private let keyline = CALayer()
    private let leftEar = CAShapeLayer()
    private let rightEar = CAShapeLayer()
    private let leftEarLine = CAShapeLayer()
    private let rightEarLine = CAShapeLayer()
    private let compact = CompactContent()
    private let expanded = ExpandedContent()
    private var presentation = Presentation.idle
    private var layout: Layout?
    private var anchor = CGPoint.zero
    private var island = CGRect.zero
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

    override func mouseDown(with event: NSEvent) {
        guard zone == .island, let hit = hit(event), let control = hit.control else { return }
        pressing(control, in: hit.id)
    }

    override func mouseUp(with event: NSEvent) {
        pressing(nil, in: nil)
        guard zone == .island else { return }
        guard let hit = hit(event) else {
            onClick(nil)
            return
        }
        guard let control = hit.control else {
            onClick(hit.id)
            return
        }
        onControl(control)
    }

    private func hit(_ event: NSEvent) -> (id: String, control: MediaControl?)? {
        guard presentation == .expanded else { return nil }
        let point = flipped(convert(event.locationInWindow, from: nil))
        return expanded.hit(at: CGPoint(x: point.x - anchor.x, y: point.y - anchor.y))
    }

    private func pressing(_ control: MediaControl?, in id: String?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        expanded.press(control, in: id)
        CATransaction.commit()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        onAppearance()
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

        let front = state.activities.first
        let others = state.showsCount ? max(state.activities.count - 1, 0) : 0
        compact.update(front, others: others, scale: scale, motion: motion)
        expanded.update(state.activities, controlsFor: state.controlsFor, scale: scale, motion: motion)

        let side = layout.compactSide(compact.trailing, badge: compact.badgeWidth)
        let compactFrame = layout.frame(for: .compact, side: side)
        let expandedWidth = layout.expandedWidth
        let expandedHeight = expanded.layout(
            width: expandedWidth,
            layout: layout,
            spring: wasExpanded && state.presentation == .expanded ? motion.shape : nil,
            motion: motion
        )
        let outline = layout.frame(
            for: state.presentation,
            side: side,
            expanded: CGSize(width: expandedWidth, height: expandedHeight)
        )
        let anchor = CGPoint(x: bounds.midX, y: layout.topInset)

        shapeIsland(outline, anchor: anchor, layout: layout, presentation: state.presentation, motion: motion)
        paintKeylines(front, visible: state.presentation == .expanded)
        compact.layout(compactFrame, motion: motion)
        reveal(compact.group, state.presentation == .compact, hiddenScale: 1.2, motion: motion)
        reveal(expanded.group, state.presentation == .expanded, hiddenScale: 0.85, motion: motion)
        CATransaction.commit()
        settle(after: motion.settlingDuration)

        self.layout = layout
        self.anchor = anchor
        island = outline.offsetBy(dx: anchor.x, dy: anchor.y)
        let resting = compactFrame.offsetBy(dx: anchor.x, dy: anchor.y)
        let menuBar = CGRect(x: 0, y: 0, width: bounds.width, height: layout.notch.menuBarHeight)
        let next = front == nil ? island : island.union(resting).union(menuBar)
        guard next != footprint else { return }
        footprint = next
        updateTrackingAreas()
    }

    private func track(_ event: NSEvent) {
        guard let layout else { return }
        let point = flipped(convert(event.locationInWindow, from: nil))
        enter(Layout.hoverZone(at: point, island: island, menuBarHeight: layout.notch.menuBarHeight, from: zone))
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
        keyline.cornerCurve = .continuous
        keyline.anchorPoint = CGPoint(x: 0.5, y: 0)
        keyline.borderWidth = Layout.keyline
        body.addSublayer(keyline)

        leftEar.path = Self.earPath(mirrored: false)
        rightEar.path = Self.earPath(mirrored: true)
        leftEarLine.path = Self.earLine(mirrored: false)
        rightEarLine.path = Self.earLine(mirrored: true)
        leftEar.anchorPoint = CGPoint(x: 1, y: 0)
        rightEar.anchorPoint = CGPoint(x: 0, y: 0)
        for (ear, line) in [(leftEar, leftEarLine), (rightEar, rightEarLine)] {
            ear.bounds = CGRect(x: 0, y: 0, width: Self.earRadius, height: Self.earRadius)
            ear.fillColor = .black
            ear.opacity = 0
            line.frame = ear.bounds
            line.fillColor = nil
            line.lineWidth = Layout.keyline
            ear.addSublayer(line)
        }

        for layer in [leftEar, rightEar, body] {
            root.addSublayer(layer)
        }
    }

    /// `outline` is relative to the notch's center, and the layer's own coordinates keep the
    /// notch's center at zero, so the content groups lay out around the camera.
    private func shapeIsland(_ outline: CGRect, anchor: CGPoint, layout: Layout, presentation: Presentation, motion: Motion) {
        let corners: CACornerMask = layout.notch.isHardware
            ? [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
            : [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        let radius = layout.cornerRadius(for: presentation, height: outline.height)
        body.maskedCorners = corners
        body.spring(position: CGPoint(x: anchor.x + outline.midX, y: anchor.y), motion.shape)
        body.spring(bounds: CGRect(x: outline.minX, y: 0, width: outline.width, height: outline.height), motion.shape)
        body.spring(cornerRadius: radius, motion.shape)

        // The keyline follows the body with the same springs. Hanging from the bezel, it starts
        // one point above the island so the body clips its top edge away.
        let lift: CGFloat = layout.notch.isHardware ? Layout.keyline : 0
        keyline.maskedCorners = corners
        keyline.spring(position: CGPoint(x: outline.midX, y: -lift), motion.shape)
        keyline.spring(bounds: CGRect(x: 0, y: 0, width: outline.width, height: outline.height + lift), motion.shape)
        keyline.spring(cornerRadius: radius, motion.shape)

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

    /// The expanded island hangs over windows, so on dark backgrounds it takes the thin key line
    /// iOS draws, tinted like its content; artwork keeps a neutral one. Collapsed, the black
    /// shape already stands out against the menu bar, and a line would outline the bare notch.
    private func paintKeylines(_ front: Activity?, visible: Bool) {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let color = visible ? Self.keylineColor(front, dark: dark) : .clear
        keyline.borderColor = color
        leftEarLine.strokeColor = color
        rightEarLine.strokeColor = color
    }

    private static func keylineColor(_ activity: Activity?, dark: Bool) -> CGColor {
        guard dark, let activity else { return .clear }
        if activity.icon.map(Artwork.isFile) == true {
            return NSColor(white: 1, alpha: 0.16).cgColor
        }
        return NSColor.tint(activity.tint).withAlphaComponent(0.38).cgColor
    }

    /// Runs once the springs of the last render have come to rest: hides what is invisible and
    /// drops the blur filters, so a settled island composites as plain layers and a spinner or
    /// waveform in it never runs through Core Image. Each new render reschedules it.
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

    /// The concave flare joining the island to the bezel.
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

    /// The keyline along the flare's curve, half a point inside the black so it meets the
    /// body's keyline, which a border draws half a point inside the island's edge.
    private static func earLine(mirrored: Bool) -> CGPath {
        let radius = earRadius
        let path = CGMutablePath()
        let center = CGPoint(x: mirrored ? radius : 0, y: radius)
        path.addArc(
            center: center,
            radius: radius + Layout.keyline / 2,
            startAngle: mirrored ? .pi : 0,
            endAngle: 1.5 * .pi,
            clockwise: !mirrored
        )
        return path
    }
}
