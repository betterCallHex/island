import AppKit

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

    func layout(size: CGSize, motion: Motion) {
        let left = -size.width / 2
        let right = size.width / 2
        let middle = size.height / 2
        group.spring(bounds: CGRect(x: left, y: 0, width: size.width, height: size.height), motion.shape)
        let inset = Layout.slotPadding
        icon.layer.spring(position: CGPoint(x: left + inset + Self.iconBox.width / 2, y: middle), motion.shape)
        let trailingWidth = min(trailing.width, Layout.maximumTrailingWidth)
        trailing.layer.bounds.size.width = trailingWidth
        trailing.layer.spring(position: CGPoint(x: right - inset - trailingWidth / 2, y: middle), motion.shape)
        ring.layer.spring(position: CGPoint(x: right - inset - ring.layer.bounds.width / 2, y: middle), motion.shape)
    }
}

@MainActor
final class ExpandedContent {
    private static let padding: CGFloat = 18
    private static let iconSide: CGFloat = 40
    private static let gap: CGFloat = 12
    private static let barHeight: CGFloat = 6
    private static let barSpacing: CGFloat = 14
    private static let maximumTrailingWidth: CGFloat = 120
    private static let titleFont = NSFont.systemFont(ofSize: 15, weight: .semibold)
    private static let subtitleFont = NSFont.systemFont(ofSize: 13, weight: .regular)
    private static let trailingFont = NSFont.monospacedDigitSystemFont(ofSize: 22, weight: .semibold)

    let group = CALayer()
    private let icon = Icon()
    private let title = Label()
    private let subtitle = Label()
    private let trailing = Label(alignment: .right)
    private let track = CALayer()
    private let fill = CALayer()
    private var progress: Double?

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
        icon.show(activity?.icon, tint: tint, box: CGSize(width: Self.iconSide, height: Self.iconSide), scale: scale)
        title.show(activity?.title, font: Self.titleFont, color: .white, scale: scale)
        subtitle.show(activity?.subtitle, font: Self.subtitleFont, color: NSColor(white: 1, alpha: 0.6), scale: scale)
        trailing.show(activity?.trailing, font: Self.trailingFont, color: tint, scale: scale)
        progress = activity?.progress.map { min(max($0, 0), 1) }
        track.backgroundColor = tint.withAlphaComponent(0.22).cgColor
        fill.backgroundColor = tint.cgColor
    }

    func layout(width: CGFloat, notch: Notch, motion: Motion) -> CGFloat {
        let left = -width / 2
        let right = width / 2
        let top = notch.height + 4
        let middle = top + Self.iconSide / 2
        icon.layer.position = CGPoint(x: left + Self.padding + Self.iconSide / 2, y: middle)

        let trailingWidth = min(trailing.width, Self.maximumTrailingWidth)
        trailing.layer.bounds.size.width = trailingWidth
        trailing.layer.position = CGPoint(x: right - Self.padding - trailingWidth / 2, y: middle)

        let textLeft = icon.isVisible ? left + Self.padding + Self.iconSide + Self.gap : left + Self.padding
        let textRight = trailing.isVisible ? right - Self.padding - trailingWidth - Self.gap : right - Self.padding
        let textWidth = max(0, textRight - textLeft)
        let stackHeight = title.height + (subtitle.isVisible ? subtitle.height : 0)
        place(title, x: textLeft, y: middle - stackHeight / 2, width: textWidth)
        place(subtitle, x: textLeft, y: middle - stackHeight / 2 + title.height, width: textWidth)

        let contentBottom = top + Self.iconSide
        track.isHidden = progress == nil
        guard let progress else {
            return resize(left: left, width: width, height: contentBottom + Self.padding)
        }
        track.frame = CGRect(
            x: left + Self.padding,
            y: contentBottom + Self.barSpacing,
            width: width - 2 * Self.padding,
            height: Self.barHeight
        )
        fill.position = .zero
        fill.spring(
            bounds: CGRect(x: 0, y: 0, width: track.bounds.width * progress, height: Self.barHeight),
            motion.fade
        )
        return resize(left: left, width: width, height: track.frame.maxY + Self.padding)
    }

    private func place(_ label: Label, x: CGFloat, y: CGFloat, width: CGFloat) {
        label.layer.frame = CGRect(x: x, y: y, width: min(label.width, width), height: label.height)
    }

    private func resize(left: CGFloat, width: CGFloat, height: CGFloat) -> CGFloat {
        group.bounds = CGRect(x: left, y: 0, width: width, height: height)
        return height
    }
}
