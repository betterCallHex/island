import AppKit

/// Compact and minimal presentations. Both keep the activity's icon in the leading cap of the
/// capsule, concentric with its rounded end, so the icon slides rather than reappears when a
/// second activity turns the compact presentation into a minimal one.
@MainActor
final class CompactContent {
    private static let iconBox = CGSize(width: 18, height: 18)
    private static let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)

    let group = CALayer()
    private let icon = Icon()
    private let trailing = Label(alignment: .right)
    private let ring = Ring(diameter: 15, lineWidth: 2.5)

    var trailingWidth: CGFloat {
        if trailing.isVisible { return trailing.width }
        return ring.isVisible ? ring.layer.bounds.width : 0
    }

    init() {
        group.anchorPoint = CGPoint(x: 0.5, y: 0)
        for layer in [icon.layer, trailing.layer, ring.layer] {
            group.addSublayer(layer)
        }
    }

    func update(_ activity: Activity?, scale: CGFloat, motion: Motion) {
        let tint = NSColor.tint(activity?.tint)
        icon.show(activity?.icon, tint: tint, box: Self.iconBox, scale: scale)
        trailing.show(activity?.trailing, font: Self.font, color: tint, scale: scale)
        let showsRing = !trailing.isVisible
        ring.show(
            progress: showsRing ? activity?.progress : nil,
            busy: showsRing && activity?.progress == nil && activity?.busy == true,
            tint: tint,
            spring: motion.fade
        )
    }

    /// `leading` is the island's outline in this presentation and `compact` its compact
    /// outline, which always holds the trailing element; in the minimal presentation that
    /// element fades out where it stands instead of sliding under the camera.
    func layout(leading: CGRect, compact: CGRect, minimal: Bool, motion: Motion) {
        let middle = compact.height / 2
        let cap = compact.height / 2
        group.spring(bounds: CGRect(x: compact.minX, y: 0, width: compact.width, height: compact.height), motion.shape)
        icon.layer.spring(position: CGPoint(x: leading.minX + cap, y: middle), motion.shape)
        let trailingWidth = min(trailing.width, Layout.maximumTrailingWidth)
        trailing.layer.bounds.size.width = trailingWidth
        trailing.layer.spring(position: CGPoint(x: compact.maxX - Layout.slotPadding - trailingWidth / 2, y: middle), motion.shape)
        ring.layer.spring(position: CGPoint(x: compact.maxX - cap, y: middle), motion.shape)
        for layer in [trailing.layer, ring.layer] {
            layer.spring(opacity: minimal ? 0 : 1, minimal ? motion.conceal : motion.fade)
        }
    }
}

/// The expanded presentation, laid out like an iOS Live Activity: the leading icon and the
/// trailing value sit beside the camera, the title and subtitle below it, and the progress bar
/// along the bottom, all inside an even margin concentric with the island's corners.
@MainActor
final class ExpandedContent {
    private static let barHeight: CGFloat = 6
    private static let barSpacing: CGFloat = 14
    private static let belowCamera: CGFloat = 4
    private static let titleFont = NSFont.systemFont(ofSize: 15, weight: .semibold)
    private static let subtitleFont = NSFont.systemFont(ofSize: 13, weight: .medium)
    private static let trailingFont = NSFont.monospacedDigitSystemFont(ofSize: 26, weight: .semibold)

    let group = CALayer()
    private let icon = Icon()
    private let title = Label()
    private let subtitle = Label()
    private let trailing = Label(alignment: .right)
    private let track = CALayer()
    private let fill = CALayer()
    private var progress: Double?

    var trailingWidth: CGFloat { trailing.isVisible ? trailing.width : 0 }

    init() {
        group.anchorPoint = CGPoint(x: 0.5, y: 0)
        track.cornerRadius = Self.barHeight / 2
        fill.cornerRadius = Self.barHeight / 2
        fill.anchorPoint = .zero
        track.addSublayer(fill)
        for layer in [icon.layer, title.layer, subtitle.layer, trailing.layer, track] {
            group.addSublayer(layer)
        }
    }

    func update(_ activity: Activity?, scale: CGFloat) {
        let tint = NSColor.tint(activity?.tint)
        let side = Layout.expandedIconSide
        icon.show(activity?.icon, tint: tint, box: CGSize(width: side, height: side), scale: scale)
        title.show(activity?.title, font: Self.titleFont, color: .white, scale: scale)
        subtitle.show(activity?.subtitle, font: Self.subtitleFont, color: NSColor(white: 1, alpha: 0.6), scale: scale)
        trailing.show(activity?.trailing, font: Self.trailingFont, color: tint, scale: scale)
        progress = activity?.progress.map { min(max($0, 0), 1) }
        track.backgroundColor = tint.withAlphaComponent(0.22).cgColor
        fill.backgroundColor = tint.cgColor
    }

    /// Lays the content out for an island `width` wide and returns the height it needs.
    /// `spring` animates elements to their new places while the presentation is on screen;
    /// without it they are placed directly, ready for the next reveal.
    func layout(width: CGFloat, layout: Layout, spring: Spring?, motion: Motion) -> CGFloat {
        let margin = Layout.expandedMargin
        let side = Layout.expandedIconSide
        let gap = Layout.expandedGap
        let left = -width / 2
        let right = width / 2
        let top = layout.expandedTop
        let middle = top + side / 2
        move(icon.layer, to: CGPoint(x: left + margin + side / 2, y: middle), spring)

        let besideCamera = max(0, (width - layout.notch.width) / 2 - margin - gap)
        let trailingWidth = min(trailing.width, Layout.maximumExpandedTrailingWidth, besideCamera)
        trailing.layer.bounds.size.width = trailingWidth
        move(trailing.layer, to: CGPoint(x: right - margin - trailingWidth / 2, y: middle), spring)

        let textLeft = icon.isVisible ? left + margin + side + gap : left + margin
        let textRight = trailing.isVisible ? right - margin - trailingWidth - gap : right - margin
        let textWidth = max(0, textRight - textLeft)
        let titleHeight = title.isVisible ? title.height : 0
        let stackHeight = titleHeight + (subtitle.isVisible ? subtitle.height : 0)
        let iconBottom = icon.isVisible ? top + side : 0
        let textTop = max(layout.notch.height + Self.belowCamera, iconBottom - stackHeight)
        place(title, x: textLeft, y: textTop, width: textWidth, spring)
        place(subtitle, x: textLeft, y: textTop + titleHeight, width: textWidth, spring)

        let trailingBottom = trailing.isVisible ? middle + trailing.height / 2 : 0
        let contentBottom = max(iconBottom, textTop + stackHeight, trailingBottom)
        track.isHidden = progress == nil
        guard let progress else {
            return resize(left: left, width: width, height: contentBottom + margin)
        }
        track.frame = CGRect(
            x: left + margin,
            y: contentBottom + Self.barSpacing,
            width: width - 2 * margin,
            height: Self.barHeight
        )
        fill.position = .zero
        fill.spring(
            bounds: CGRect(x: 0, y: 0, width: track.bounds.width * progress, height: Self.barHeight),
            motion.fade
        )
        return resize(left: left, width: width, height: track.frame.maxY + margin)
    }

    private func place(_ label: Label, x: CGFloat, y: CGFloat, width: CGFloat, _ spring: Spring?) {
        let size = CGSize(width: min(label.width, width), height: label.height)
        label.layer.bounds.size = size
        move(label.layer, to: CGPoint(x: x + size.width / 2, y: y + size.height / 2), spring)
    }

    private func move(_ layer: CALayer, to point: CGPoint, _ spring: Spring?) {
        guard let spring else {
            layer.position = point
            return
        }
        layer.spring(position: point, spring)
    }

    private func resize(left: CGFloat, width: CGFloat, height: CGFloat) -> CGFloat {
        let height = max(height, Layout.expandedMinimumHeight)
        group.bounds = CGRect(x: left, y: 0, width: width, height: height)
        return height
    }
}
