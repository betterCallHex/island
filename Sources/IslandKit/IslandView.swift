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
        presentation = state.presentation
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        compact.update(state.primary, scale: scale, motion: motion)
        expanded.update(state.primary, scale: scale)
        let tint = NSColor.tint(state.secondary?.tint)
        bubbleIcon.show(state.secondary?.icon, tint: tint, box: Self.bubbleIconBox, scale: scale)

        let slot = layout.slot(trailingWidth: compact.trailingWidth)
        let compactSize = layout.size(for: .compact, slot: slot, expandedHeight: 0)
        let expandedWidth = layout.size(for: .expanded, slot: slot, expandedHeight: 0).width
        let expandedHeight = expanded.layout(width: expandedWidth, notch: layout.notch, motion: motion)
        let size = layout.size(for: state.presentation, slot: slot, expandedHeight: expandedHeight)
        let anchor = CGPoint(x: bounds.midX, y: layout.topInset)

        shapeIsland(size: size, anchor: anchor, layout: layout, presentation: state.presentation, motion: motion)
        compact.layout(size: compactSize, motion: motion)
        reveal(compact.group, state.presentation == .compact, hiddenScale: 1.2, motion: motion)
        reveal(expanded.group, state.presentation == .expanded, hiddenScale: 0.85, motion: motion)
        let bubbleSlot = placeBubble(
            visible: state.presentation == .compact && state.secondary != nil,
            islandSize: size,
            compactWidth: compactSize.width,
            anchor: anchor,
            layout: layout,
            motion: motion
        )
        CATransaction.commit()

        self.layout = layout
        centerX = anchor.x
        let island = CGRect(x: anchor.x - size.width / 2, y: anchor.y, width: size.width, height: size.height)
        let compactSlot = CGRect(x: anchor.x - compactSize.width / 2, y: anchor.y, width: compactSize.width, height: compactSize.height)
        footprint = [state.primary == nil ? nil : compactSlot, state.secondary == nil ? nil : bubbleSlot]
            .compactMap { $0 }
            .reduce(island) { $0.union($1) }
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
            group.filters = [Self.blurFilter()]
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
        bubble.addSublayer(bubbleIcon.layer)

        for layer in [leftEar, rightEar, body, bubble] {
            root.addSublayer(layer)
        }
    }

    private func shapeIsland(size: CGSize, anchor: CGPoint, layout: Layout, presentation: Presentation, motion: Motion) {
        body.maskedCorners = layout.notch.isHardware
            ? [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
            : [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        body.spring(position: anchor, motion.shape)
        body.spring(bounds: CGRect(x: -size.width / 2, y: 0, width: size.width, height: size.height), motion.shape)
        body.spring(cornerRadius: layout.cornerRadius(for: presentation), motion.shape)
        leftEar.spring(position: CGPoint(x: anchor.x - size.width / 2, y: 0), motion.shape)
        rightEar.spring(position: CGPoint(x: anchor.x + size.width / 2, y: 0), motion.shape)

        let visible = presentation != .idle
        guard layout.notch.isHardware else {
            body.spring(opacity: visible ? 1 : 0, motion.fade)
            return
        }
        guard visible else {
            CATransaction.setCompletionBlock { [weak self] in self?.hideNotchIfIdle() }
            return
        }
        for layer in [body, leftEar, rightEar] {
            layer.opacity = 1
        }
    }

    private func hideNotchIfIdle() {
        guard presentation == .idle else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for layer in [body, leftEar, rightEar] {
            layer.opacity = 0
        }
        CATransaction.commit()
    }

    private func reveal(_ group: CALayer, _ visible: Bool, hiddenScale: CGFloat, motion: Motion) {
        group.spring(opacity: visible ? 1 : 0, motion.fade)
        guard motion.effects else { return }
        group.spring("transform.scale", to: visible ? 1 : hiddenScale, motion.shape)
        group.spring("filters.blur.inputRadius", to: visible ? 0 : 8, motion.fade)
    }

    private func placeBubble(
        visible: Bool,
        islandSize: CGSize,
        compactWidth: CGFloat,
        anchor: CGPoint,
        layout: Layout,
        motion: Motion
    ) -> CGRect {
        let diameter = layout.bubbleDiameter
        let edge = anchor.x + islandSize.width / 2
        let centerX = visible ? edge + Layout.bubbleGap + diameter / 2 : edge - diameter / 2
        bubble.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
        bubble.cornerRadius = diameter / 2
        bubbleIcon.layer.position = CGPoint(x: diameter / 2, y: diameter / 2)
        bubble.spring(position: CGPoint(x: centerX, y: anchor.y + diameter / 2), motion.shape)
        bubble.spring(opacity: visible ? 1 : 0, motion.fade)
        bubble.spring("transform.scale", to: visible ? 1 : 0.4, motion.shape)
        let visibleMinX = anchor.x + compactWidth / 2 + Layout.bubbleGap
        return CGRect(x: visibleMinX, y: anchor.y, width: diameter, height: diameter)
    }

    private func flipped(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: bounds.height - rect.maxY, width: rect.width, height: rect.height)
    }

    private func flipped(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x, y: bounds.height - point.y)
    }

    private static func blurFilter() -> CIFilter {
        let filter = CIFilter(name: "CIGaussianBlur")!
        filter.name = "blur"
        filter.setValue(0, forKey: kCIInputRadiusKey)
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
