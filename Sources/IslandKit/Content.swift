import AppKit

/// Compact and minimal presentations. The leading icon sits in the capsule's leading cap,
/// concentric with its rounded end, so it slides rather than reappears when a second activity
/// turns the compact presentation into a minimal one. The trailing element is right-aligned
/// against the outer margin of the trailing cap: text, a waveform or a ring.
@MainActor
final class CompactContent {
    private static let font = NSFont.monospacedDigitSystemFont(ofSize: 14, weight: .semibold)

    let group = CALayer()
    private let icon = Icon()
    private let text = Label(alignment: .right)
    private let ring = Ring(diameter: Layout.ring, lineWidth: Layout.ringLine)
    private let wave = Wave(size: Layout.wave, bar: Layout.waveBar)
    private(set) var trailing = Trailing.none

    init() {
        group.anchorPoint = CGPoint(x: 0.5, y: 0)
        for layer in [icon.layer, text.layer, ring.layer, wave.layer] {
            group.addSublayer(layer)
        }
    }

    func update(_ activity: Activity?, scale: CGFloat, motion: Motion) {
        let tint = NSColor.tint(activity?.tint)
        let side = Layout.compactIcon
        icon.show(activity?.icon, tint: tint, box: CGSize(width: side, height: side), scale: scale)
        text.show(activity?.trailing, font: Self.font, color: tint, scale: scale)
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

    /// `leading` is the island's outline in this presentation and `compact` its compact outline,
    /// which always holds the trailing element; in the minimal presentation that element fades
    /// out where it stands instead of sliding under the camera.
    func layout(leading: CGRect, compact: CGRect, minimal: Bool, motion: Motion) {
        let middle = compact.height / 2
        let cap = compact.height / 2
        group.spring(bounds: CGRect(x: compact.minX, y: 0, width: compact.width, height: compact.height), motion.shape)
        icon.layer.spring(position: CGPoint(x: leading.minX + cap, y: middle), motion.shape)
        if case .text(let width) = trailing {
            text.layer.bounds.size.width = width
            text.layer.spring(position: CGPoint(x: compact.maxX - Layout.compactTextPad - width / 2, y: middle), motion.shape)
        }
        ring.layer.spring(position: CGPoint(x: compact.maxX - cap, y: middle), motion.shape)
        wave.layer.spring(position: CGPoint(x: compact.maxX - cap, y: middle), motion.shape)
        for layer in [text.layer, ring.layer, wave.layer] {
            layer.spring(opacity: minimal ? 0 : 1, minimal ? motion.conceal : motion.fade)
        }
    }
}

/// Transport controls the expanded Now Playing presentation offers.
enum MediaControl: CaseIterable {
    case previous, playPause, next
}

/// The expanded presentation, laid out like the iOS 26 Now Playing island: art or icon on the
/// leading side, vertically centered with the title and subtitle that start just under the
/// camera, the trailing value, waveform or spinner on the title's right, then a scrubber with the
/// elapsed and remaining times when the activity has a timeline, and the transport controls (or
/// a progress bar) in the last row.
@MainActor
final class ExpandedContent {
    private static let titleFont = NSFont.systemFont(ofSize: 17, weight: .semibold)
    private static let subtitleFont = NSFont.systemFont(ofSize: 17, weight: .regular)
    private static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 24, weight: .semibold)
    private static let timeFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
    private static let secondary = NSColor(white: 1, alpha: 0.6)
    private static let skipBox = CGSize(width: 34, height: 21)
    private static let playBox = CGSize(width: 26, height: 33)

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
    private(set) var controlFrames: [MediaControl: CGRect] = [:]

    var trailingWidth: CGFloat {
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
        group.anchorPoint = CGPoint(x: 0.5, y: 0)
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

    func update(_ activity: Activity?, controls showsControls: Bool, scale: CGFloat, motion: Motion) {
        let tint = NSColor.tint(activity?.tint)
        let isPicture = activity?.icon.map(Artwork.isFile) ?? false
        iconSide = isPicture ? Layout.art : Layout.glyph
        icon.show(activity?.icon, tint: tint, box: CGSize(width: iconSide, height: iconSide), scale: scale)
        title.show(activity?.title, font: Self.titleFont, color: .white, scale: scale)
        subtitle.show(activity?.subtitle, font: Self.subtitleFont, color: Self.secondary, scale: scale)
        value.show(activity?.trailing, font: Self.valueFont, color: tint, scale: scale)
        trailing = Trailing(activity, textWidth: min(value.width, Layout.maximumExpandedTrailingWidth))
        progress = activity?.progress.map { min(max($0, 0), 1) }
        wave.show(playing: trailing == .wave ? activity?.wave : nil, tint: tint)
        ring.show(progress: nil, busy: trailing == .ring && progress == nil, tint: tint, spring: motion.fade)

        let playing = activity?.wave == true
        let now = ProcessInfo.processInfo.systemUptime
        if let activity, let duration = activity.duration, duration > 0, let position = activity.position(at: now) {
            timeline = (position, duration, playing)
        } else {
            timeline = nil
        }
        elapsed.show(elapsed: timeline?.position, duration: timeline?.duration, playing: playing, font: Self.timeFont, color: Self.secondary, scale: scale)
        remaining.show(elapsed: timeline?.position, duration: timeline?.duration, playing: playing, font: Self.timeFont, color: Self.secondary, scale: scale)
        // A scrubber is neutral, as on iOS; a progress bar takes the activity's color.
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

    /// Lays the content out for an island `width` wide and returns the height it needs.
    /// `spring` animates elements to their new places while the presentation is on screen;
    /// without it they are placed directly, ready for the next reveal.
    func layout(width: CGFloat, layout: Layout, spring: Spring?, motion: Motion) -> CGFloat {
        let margin = Layout.margin
        let left = -width / 2
        let right = width / 2
        let textTop = layout.notch.height + Layout.belowNotch
        let titleHeight = title.isVisible ? title.height : 0
        let stack = titleHeight + (subtitle.isVisible ? subtitle.height : 0)
        let middle = textTop + max(stack, titleHeight) / 2
        let leadSide = icon.isVisible ? iconSide : 0
        move(icon.layer, to: CGPoint(x: left + margin + iconSide / 2, y: middle), spring)

        let trailingWidth = self.trailingWidth
        let textLeft = icon.isVisible ? left + margin + leadSide + Layout.textGap : left + margin
        let textRight = trailingWidth > 0 ? right - margin - trailingWidth - Layout.textGap : right - margin
        let textWidth = max(0, textRight - textLeft)
        place(title, x: textLeft, y: textTop, width: textWidth, spring)
        place(subtitle, x: textLeft, y: textTop + titleHeight, width: textWidth, spring)

        let trailingX = right - margin - trailingWidth / 2
        value.layer.bounds.size.width = trailingWidth
        move(value.layer, to: CGPoint(x: trailingX, y: middle), spring)
        move(ring.layer, to: CGPoint(x: trailingX, y: middle), spring)
        move(wave.layer, to: CGPoint(x: trailingX, y: textTop + max(titleHeight, Layout.expandedWave.height) / 2), spring)

        var bottom = max(icon.isVisible ? middle + leadSide / 2 : 0, textTop + stack)
        var rowMiddle: CGFloat?
        track.isHidden = true
        if let timeline {
            let center = bottom + Layout.scrubberGap
            move(elapsed.layer, to: CGPoint(x: left + margin + elapsed.width / 2, y: center), spring)
            move(remaining.layer, to: CGPoint(x: right - margin - remaining.width / 2, y: center), spring)
            let barLeft = left + margin + elapsed.width + Layout.timeGap
            let barRight = right - margin - remaining.width - Layout.timeGap
            scrub(CGRect(x: barLeft, y: center - Layout.barHeight / 2, width: max(0, barRight - barLeft), height: Layout.barHeight), timeline)
            rowMiddle = center
            bottom = center + Layout.barHeight / 2
        } else if !showsControls, let progress {
            let top = bottom + Layout.rowGap
            track.isHidden = false
            fill.removeAnimation(forKey: "timeline")
            track.frame = CGRect(x: left + margin, y: top, width: width - 2 * margin, height: Layout.barHeight)
            fill.position = .zero
            fill.spring(
                bounds: CGRect(x: 0, y: 0, width: track.bounds.width * progress, height: Layout.barHeight),
                motion.fade
            )
            bottom = top + Layout.barHeight
        }

        controlFrames = [:]
        if showsControls {
            let center = rowMiddle.map { $0 + Layout.controlsGap } ?? bottom + Layout.rowGap + Layout.controlsHeight / 2
            let offsets: [MediaControl: CGFloat] = [.previous: -Layout.controlSpacing, .playPause: 0, .next: Layout.controlSpacing]
            for (control, offset) in offsets {
                let point = CGPoint(x: offset, y: center)
                move(controls[control]!.layer, to: point, spring)
                controlFrames[control] = CGRect(
                    x: point.x - Layout.controlSpacing / 2,
                    y: center - Layout.controlsHeight / 2,
                    width: Layout.controlSpacing,
                    height: Layout.controlsHeight
                )
            }
            let height = max(center + Layout.controlsGap, Layout.expandedMinimumHeight)
            group.bounds = CGRect(x: left, y: 0, width: width, height: height)
            return height
        }
        let height = max(bottom + margin, Layout.expandedMinimumHeight)
        group.bounds = CGRect(x: left, y: 0, width: width, height: height)
        return height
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
}
