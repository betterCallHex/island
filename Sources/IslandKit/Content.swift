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
    case previous, playPause, next
}

/// The expanded presentation: a row for each activity, front first, under the camera.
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
        let shown = Array(activities.prefix(Layout.maximumRows))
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
            let height = row.layout(width: inner, spring: spring, motion: motion)
            place(row, id: id, at: CGPoint(x: left, y: top), spring: spring, motion: motion)
            frames[id] = CGRect(x: left, y: top, width: inner, height: height)
            top += height + Layout.rowGap
        }
        let height = top - Layout.rowGap + Layout.margin
        group.bounds = CGRect(x: -width / 2, y: 0, width: width, height: height)
        return height
    }

    func hit(at point: CGPoint) -> (id: String, control: MediaControl?)? {
        guard let (id, frame) = frames.first(where: { $0.value.contains(point) }), let row = rows[id] else { return nil }
        return (id, row.control(at: CGPoint(x: point.x - frame.minX, y: point.y - frame.minY)))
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

/// One activity in the expanded stack: art or icon on the leading side, title and subtitle,
/// the trailing value, waveform or spinner, then a scrubber with times when it has a timeline,
/// a progress bar, or the Now Playing transport controls.
@MainActor
final class ActivityRow {
    private static let titleFont = NSFont.systemFont(ofSize: 13, weight: .semibold)
    private static let subtitleFont = NSFont.systemFont(ofSize: 12, weight: .medium)
    private static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
    private static let timeFont = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium)
    private static let secondary = NSColor(white: 1, alpha: 0.55)
    private static let skipBox = CGSize(width: 22, height: 14)
    private static let playBox = CGSize(width: 16, height: 19)

    let group = CALayer()
    private let icon = Icon()
    private let title = Label()
    private let subtitle = Label()
    private let value = Label(alignment: .right)
    private let ring = Ring(diameter: Layout.expandedRing, lineWidth: Layout.expandedRingLine)
    private let wave = Wave(size: Layout.expandedWave, bar: Layout.expandedWaveBar)
    private let track = CALayer()
    private let fill = CALayer()
    private let elapsed = Clock(countsDown: false)
    private let remaining = Clock(countsDown: true)
    private let controls: [MediaControl: Icon]
    private var trailing = Trailing.none
    private var progress: Double?
    private var timeline: (position: Double, duration: Double, playing: Bool)?
    private var showsControls = false
    private var iconSide = Layout.glyph
    private var controlFrames: [MediaControl: CGRect] = [:]

    private var trailingWidth: CGFloat {
        switch trailing {
        case .text(let width): width
        case .wave: Layout.expandedWave.width
        case .ring: progress == nil ? Layout.expandedRing : 0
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
        track.cornerRadius = Layout.barHeight / 2
        track.masksToBounds = true
        fill.anchorPoint = .zero
        track.addSublayer(fill)
        for layer in [icon.layer, title.layer, subtitle.layer, value.layer, ring.layer, wave.layer, track, elapsed.layer, remaining.layer] {
            group.addSublayer(layer)
        }
        for control in MediaControl.allCases {
            group.addSublayer(controls[control]!.layer)
        }
    }

    func update(_ activity: Activity, controls showsControls: Bool, scale: CGFloat, motion: Motion) {
        let tint = NSColor.tint(activity.tint)
        let isPicture = activity.icon.map(Artwork.isFile) ?? false
        iconSide = isPicture ? Layout.art : Layout.glyph
        icon.show(activity.icon, tint: tint, box: CGSize(width: iconSide, height: iconSide), scale: scale)
        title.show(activity.title, font: Self.titleFont, color: .white, scale: scale)
        subtitle.show(activity.subtitle, font: Self.subtitleFont, color: Self.secondary, scale: scale)
        value.show(activity.trailing, font: Self.valueFont, color: tint, scale: scale)
        trailing = Trailing(activity, textWidth: min(value.width, Layout.maximumExpandedTrailingWidth))
        progress = activity.progress.map { min(max($0, 0), 1) }
        wave.show(playing: trailing == .wave ? activity.wave : nil, tint: tint)
        ring.show(progress: nil, busy: trailing == .ring && progress == nil, tint: tint, spring: motion.fade)

        let playing = activity.wave == true
        let now = ProcessInfo.processInfo.systemUptime
        if let duration = activity.duration, duration > 0, let position = activity.position(at: now) {
            timeline = (position, duration, playing)
        } else {
            timeline = nil
        }
        elapsed.show(elapsed: timeline?.position, duration: timeline?.duration, playing: playing, font: Self.timeFont, color: Self.secondary, scale: scale)
        remaining.show(elapsed: timeline?.position, duration: timeline?.duration, playing: playing, font: Self.timeFont, color: Self.secondary, scale: scale)
        track.backgroundColor = timeline != nil ? NSColor(white: 1, alpha: 0.15).cgColor : tint.withAlphaComponent(0.25).cgColor
        fill.backgroundColor = timeline != nil ? Self.secondary.cgColor : tint.cgColor

        self.showsControls = showsControls
        let symbols: [MediaControl: (String, CGSize)] = [
            .previous: ("backward.fill", Self.skipBox),
            .playPause: (playing ? "pause.fill" : "play.fill", Self.playBox),
            .next: ("forward.fill", Self.skipBox),
        ]
        for (control, symbol) in symbols {
            controls[control]!.show(showsControls ? symbol.0 : nil, tint: .white, box: symbol.1, scale: scale)
        }
    }

    /// Lays the row out `width` wide from its own top-left corner and returns its height.
    func layout(width: CGFloat, spring: Spring?, motion: Motion) -> CGFloat {
        let middle = Layout.leadingBox / 2
        move(icon.layer, to: CGPoint(x: Layout.leadingBox / 2, y: middle), spring)

        let trailingWidth = self.trailingWidth
        let textLeft = Layout.leadingBox + Layout.textGap
        let textRight = trailingWidth > 0 ? width - trailingWidth - Layout.textGap : width
        let textWidth = max(0, textRight - textLeft)
        let titleHeight = title.isVisible ? title.height : 0
        let stack = titleHeight + (subtitle.isVisible ? subtitle.height : 0)
        place(title, x: textLeft, y: middle - stack / 2, width: textWidth, spring)
        place(subtitle, x: textLeft, y: middle - stack / 2 + titleHeight, width: textWidth, spring)

        let trailingX = width - trailingWidth / 2
        value.fit(trailingWidth)
        move(value.layer, to: CGPoint(x: width, y: middle), spring)
        for layer in [ring.layer, wave.layer] {
            move(layer, to: CGPoint(x: trailingX, y: middle), spring)
        }

        var bottom = Layout.leadingBox
        track.isHidden = true
        if let timeline {
            let center = bottom + Layout.barGap + elapsed.height / 2
            move(elapsed.layer, to: CGPoint(x: elapsed.width / 2, y: center), spring)
            move(remaining.layer, to: CGPoint(x: width - remaining.width / 2, y: center), spring)
            let barLeft = elapsed.width + Layout.timeGap
            let barRight = width - remaining.width - Layout.timeGap
            scrub(CGRect(x: barLeft, y: center - Layout.barHeight / 2, width: max(0, barRight - barLeft), height: Layout.barHeight), timeline)
            bottom = center + elapsed.height / 2
        } else if let progress {
            let top = bottom + Layout.barGap
            track.isHidden = false
            fill.removeAnimation(forKey: "timeline")
            track.frame = CGRect(x: textLeft, y: top, width: width - textLeft, height: Layout.barHeight)
            fill.position = .zero
            fill.spring(bounds: CGRect(x: 0, y: 0, width: track.bounds.width * progress, height: Layout.barHeight), motion.fade)
            bottom = top + Layout.barHeight
        }

        controlFrames = [:]
        if showsControls {
            let center = bottom + Layout.controlsGap + Layout.controlsHeight / 2
            let offsets: [MediaControl: CGFloat] = [.previous: -Layout.controlSpacing, .playPause: 0, .next: Layout.controlSpacing]
            for (control, offset) in offsets {
                let point = CGPoint(x: width / 2 + offset, y: center)
                move(controls[control]!.layer, to: point, spring)
                controlFrames[control] = CGRect(
                    x: point.x - Layout.controlSpacing / 2,
                    y: center - Layout.controlsHeight / 2,
                    width: Layout.controlSpacing,
                    height: Layout.controlsHeight
                )
            }
            bottom = center + Layout.controlsHeight / 2
        }
        group.bounds = CGRect(x: 0, y: 0, width: width, height: bottom)
        return bottom
    }

    func control(at point: CGPoint) -> MediaControl? {
        controlFrames.first { $0.value.contains(point) }?.key
    }

    /// The scrubber fills in the render server: while the item plays, one linear animation runs
    /// the fill from where it is to the end over the time that remains.
    private func scrub(_ frame: CGRect, _ timeline: (position: Double, duration: Double, playing: Bool)) {
        track.isHidden = false
        track.frame = frame
        fill.removeAllAnimations()
        fill.position = .zero
        let done = CGFloat(min(max(timeline.position / timeline.duration, 0), 1))
        fill.bounds = CGRect(x: 0, y: 0, width: frame.width * done, height: frame.height)
        let left = timeline.duration - timeline.position
        guard timeline.playing, left > 0 else { return }
        let run = CABasicAnimation(keyPath: "bounds.size.width")
        run.fromValue = frame.width * done
        run.toValue = frame.width
        run.duration = left
        run.fillMode = .forwards
        run.isRemovedOnCompletion = false
        fill.add(run, forKey: "timeline")
    }

    private func place(_ label: Label, x: CGFloat, y: CGFloat, width: CGFloat, _ spring: Spring?) {
        label.fit(min(label.width, width))
        move(label.layer, to: CGPoint(x: x, y: y + label.height / 2), spring)
    }

    private func move(_ layer: CALayer, to point: CGPoint, _ spring: Spring?) {
        guard let spring else {
            layer.position = point
            return
        }
        layer.spring(position: point, spring)
    }
}
