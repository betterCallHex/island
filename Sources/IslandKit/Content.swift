import AppKit

/// The compact presentation: the front activity's icon in the leading cap, concentric with its
/// rounded end, and its live state right-aligned in the trailing cap (text, a waveform or a
/// ring), with a count of the other activities beside it.
@MainActor
final class CompactContent {
    private static let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
    private static let badgeFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
    private static let badgeColor = NSColor(white: 1, alpha: 0.55)

    let group = CALayer()
    private let icon = Icon()
    private let text = Label(alignment: .right)
    private let badge = Label(alignment: .right)
    private let ring = Ring(diameter: Layout.ring, lineWidth: Layout.ringLine)
    private let wave = Wave(size: Layout.wave, bar: Layout.waveBar)
    private(set) var trailing = Trailing.none

    var badgeWidth: CGFloat { badge.isVisible ? badge.width : 0 }

    init() {
        group.anchorPoint = CGPoint(x: 0.5, y: 0)
        for layer in [icon.layer, text.layer, badge.layer, ring.layer, wave.layer] {
            group.addSublayer(layer)
        }
    }

    func update(_ activity: Activity?, others: Int, scale: CGFloat, motion: Motion) {
        let tint = NSColor.tint(activity?.tint)
        let side = Layout.compactIcon
        icon.show(activity?.icon, tint: tint, box: CGSize(width: side, height: side), scale: scale)
        text.show(activity?.trailing, font: Self.font, color: tint, scale: scale)
        badge.show(others > 0 ? "+\(others)" : nil, font: Self.badgeFont, color: Self.badgeColor, scale: scale)
        let textWidth = min(text.width, Layout.maximumCompactSide - Layout.compactTextPad - Layout.compactInner)
        trailing = Trailing(activity, textWidth: textWidth)
        wave.show(playing: trailing == .wave ? activity?.wave : nil, tint: tint)
        ring.show(
            progress: trailing == .ring ? activity?.progress : nil,
            busy: trailing == .ring && activity?.progress == nil,
            tint: tint,
            spring: motion.fade
        )
    }

    func layout(_ frame: CGRect, motion: Motion) {
        let middle = frame.height / 2
        let cap = frame.height / 2
        group.spring(bounds: CGRect(x: frame.minX, y: 0, width: frame.width, height: frame.height), motion.shape)
        icon.layer.spring(position: CGPoint(x: frame.minX + cap, y: middle), motion.shape)
        ring.layer.spring(position: CGPoint(x: frame.maxX - cap, y: middle), motion.shape)
        wave.layer.spring(position: CGPoint(x: frame.maxX - cap, y: middle), motion.shape)
        if case .text(let width) = trailing {
            text.fit(width)
            text.layer.spring(position: CGPoint(x: frame.maxX - Layout.compactTextPad, y: middle), motion.shape)
        }
        let badgeRight = trailingLeftEdge(in: frame) - Layout.compactBadgeGap
        badge.layer.spring(position: CGPoint(x: badgeRight, y: middle), motion.shape)
    }

    private func trailingLeftEdge(in frame: CGRect) -> CGFloat {
        let cap = frame.height / 2
        return switch trailing {
        case .text(let width): frame.maxX - Layout.compactTextPad - width
        case .wave: frame.maxX - cap - Layout.wave.width / 2
        case .ring: frame.maxX - cap - Layout.ring / 2
        case .none: frame.maxX - Layout.compactTextPad + Layout.compactBadgeGap
        }
    }
}

/// Transport controls the Now Playing row offers.
enum MediaControl: CaseIterable {
    case playPause, next
}

/// The expanded presentation: one line for each activity, front first, under the camera.
@MainActor
final class ExpandedContent {
    let group = CALayer()
    private var rows: [String: ActivityRow] = [:]
    private var order: [String] = []
    private var frames: [String: CGRect] = [:]

    init() {
        group.anchorPoint = CGPoint(x: 0.5, y: 0)
    }

    func update(_ activities: [Activity], controlsFor controlled: String?, scale: CGFloat, motion: Motion) {
        let shown = Layout.rows(activities, keeping: controlled)
        let ids = Set(shown.map(\.id))
        for (id, row) in rows where !ids.contains(id) {
            row.group.removeFromSuperlayer()
            rows[id] = nil
            frames[id] = nil
        }
        for activity in shown {
            let row = rows[activity.id] ?? addRow(activity.id)
            row.update(activity, controls: activity.id == controlled, scale: scale, motion: motion)
        }
        order = shown.map(\.id)
    }

    /// Lays the rows out for an island `width` wide and returns the height it needs. `spring`
    /// moves rows already on screen; without it they are placed directly, ready for the reveal.
    func layout(width: CGFloat, layout: Layout, spring: Spring?, motion: Motion) -> CGFloat {
        let left = -width / 2 + Layout.margin
        let inner = width - 2 * Layout.margin
        var top = layout.notch.height + Layout.belowNotch
        for id in order {
            guard let row = rows[id] else { continue }
            row.layout(width: inner)
            place(row, id: id, at: CGPoint(x: left, y: top), spring: spring, motion: motion)
            frames[id] = CGRect(x: left, y: top, width: inner, height: Layout.rowHeight)
            top += Layout.rowHeight + Layout.rowGap
        }
        let height = top - Layout.rowGap + Layout.margin
        group.bounds = CGRect(x: -width / 2, y: 0, width: width, height: height)
        return height
    }

    func hit(at point: CGPoint) -> (id: String, control: MediaControl?)? {
        guard let (id, frame) = frames.first(where: { $0.value.contains(point) }), let row = rows[id] else { return nil }
        return (id, row.control(at: CGPoint(x: point.x - frame.minX, y: point.y - frame.minY)))
    }

    func press(_ control: MediaControl?, in id: String?) {
        for (rowID, row) in rows {
            row.press(rowID == id ? control : nil)
        }
    }

    private func addRow(_ id: String) -> ActivityRow {
        let row = ActivityRow()
        group.addSublayer(row.group)
        rows[id] = row
        return row
    }

    private func place(_ row: ActivityRow, id: String, at point: CGPoint, spring: Spring?, motion: Motion) {
        let isNew = frames[id] == nil
        guard let spring else {
            row.group.position = point
            row.group.opacity = 1
            return
        }
        guard isNew else {
            row.group.spring(position: point, spring)
            return
        }
        row.group.position = point
        row.group.spring(opacity: 1, motion.fade)
    }
}

/// One activity on one line: art or icon, the title with its subtitle dimmed after it, and on
/// the trailing side the value, waveform or ring, or for Now Playing, play/pause and next.
@MainActor
final class ActivityRow {
    private static let titleFont = NSFont.systemFont(ofSize: 13, weight: .semibold)
    private static let subtitleFont = NSFont.systemFont(ofSize: 13, weight: .regular)
    private static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
    private static let secondary = NSColor(white: 1, alpha: 0.5)
    private static let pressed: Float = 0.35
    private static let symbols: [MediaControl: CGSize] = [
        .playPause: CGSize(width: 14, height: 16),
        .next: CGSize(width: 20, height: 13),
    ]

    let group = CALayer()
    private let icon = Icon()
    private let title = Label()
    private let subtitle = Label()
    private let value = Label(alignment: .right)
    private let ring = Ring(diameter: Layout.expandedRing, lineWidth: Layout.expandedRingLine)
    private let wave = Wave(size: Layout.expandedWave, bar: Layout.expandedWaveBar)
    private let controls: [MediaControl: Icon]
    private var trailing = Trailing.none
    private var showsControls = false
    private var iconSide = Layout.glyph
    private var controlFrames: [MediaControl: CGRect] = [:]

    private var trailingWidth: CGFloat {
        if showsControls { return CGFloat(MediaControl.allCases.count) * Layout.controlWidth }
        return switch trailing {
        case .text(let width): width
        case .wave: Layout.expandedWave.width
        case .ring: Layout.expandedRing
        case .none: 0
        }
    }

    init() {
        var controls: [MediaControl: Icon] = [:]
        for control in MediaControl.allCases {
            controls[control] = Icon()
        }
        self.controls = controls
        group.anchorPoint = .zero
        group.opacity = 0
        icon.pictureRadius = Layout.artRadius
        for layer in [icon.layer, title.layer, subtitle.layer, value.layer, ring.layer, wave.layer] {
            group.addSublayer(layer)
        }
        for control in MediaControl.allCases {
            group.addSublayer(controls[control]!.layer)
        }
    }

    func update(_ activity: Activity, controls showsControls: Bool, scale: CGFloat, motion: Motion) {
        self.showsControls = showsControls
        let tint = NSColor.tint(activity.tint)
        let isPicture = activity.icon.map(Artwork.isFile) ?? false
        iconSide = isPicture ? Layout.art : Layout.glyph
        icon.show(activity.icon, tint: tint, box: CGSize(width: iconSide, height: iconSide), scale: scale)
        title.show(activity.title, font: Self.titleFont, color: .white, scale: scale)
        subtitle.show(activity.subtitle, font: Self.subtitleFont, color: Self.secondary, scale: scale)
        trailing = showsControls ? .none : Trailing(activity, textWidth: 0)
        value.show(trailing == .none ? nil : activity.trailing, font: Self.valueFont, color: tint, scale: scale)
        if case .text = trailing {
            trailing = .text(width: min(value.width, Layout.maximumExpandedTrailingWidth))
        }
        wave.show(playing: trailing == .wave ? activity.wave : nil, tint: tint)
        ring.show(
            progress: trailing == .ring ? activity.progress : nil,
            busy: trailing == .ring && activity.progress == nil,
            tint: tint,
            spring: motion.fade
        )
        let playPause = activity.wave == true ? "pause.fill" : "play.fill"
        for (control, name) in [MediaControl.playPause: playPause, .next: "forward.fill"] {
            controls[control]!.show(showsControls ? name : nil, tint: .white, box: Self.symbols[control]!, scale: scale)
        }
    }

    /// Lays the row out `width` wide from its own top-left corner.
    func layout(width: CGFloat) {
        let middle = Layout.rowHeight / 2
        icon.layer.position = CGPoint(x: Layout.leadingBox / 2, y: middle)

        let trailingWidth = self.trailingWidth
        let textLeft = Layout.leadingBox + Layout.textGap
        let textRight = width - trailingWidth - (trailingWidth > 0 ? Layout.textGap : 0)
        title.fit(min(title.width, max(0, textRight - textLeft)))
        title.layer.position = CGPoint(x: textLeft, y: middle)
        let subtitleLeft = textLeft + (title.isVisible ? title.layer.bounds.width + Layout.subtitleGap : 0)
        let subtitleRoom = textRight - subtitleLeft
        subtitle.fit(subtitleRoom < Layout.shortestSubtitle ? 0 : min(subtitle.width, subtitleRoom))
        subtitle.layer.position = CGPoint(x: subtitleLeft, y: middle)

        value.fit(trailingWidth)
        value.layer.position = CGPoint(x: width, y: middle)
        for layer in [ring.layer, wave.layer] {
            layer.position = CGPoint(x: width - trailingWidth / 2, y: middle)
        }

        controlFrames = [:]
        for (index, control) in MediaControl.allCases.reversed().enumerated() where showsControls {
            let frame = CGRect(
                x: width - CGFloat(index + 1) * Layout.controlWidth,
                y: 0,
                width: Layout.controlWidth,
                height: Layout.rowHeight
            )
            controls[control]!.layer.position = CGPoint(x: frame.midX, y: frame.midY)
            controlFrames[control] = frame
        }
        group.bounds = CGRect(x: 0, y: 0, width: width, height: Layout.rowHeight)
    }

    func control(at point: CGPoint) -> MediaControl? {
        controlFrames.first { $0.value.contains(point) }?.key
    }

    func press(_ pressed: MediaControl?) {
        for (control, icon) in controls {
            icon.layer.opacity = control == pressed ? Self.pressed : 1
        }
    }
}
