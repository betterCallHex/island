import AppKit

/// The island's presentations, in the order iOS grows through them: the bare notch, a minimal
/// presentation attached to the leading side of the camera (when a second activity sits in a
/// detached bubble), the compact presentation on both sides of the camera, and the expanded one.
enum Presentation: Int, Comparable {
    case idle, minimal, compact, expanded

    static func < (left: Presentation, right: Presentation) -> Bool {
        left.rawValue < right.rawValue
    }
}

enum HoverZone {
    case handle, menuBar, body
}

/// What sits on the trailing side of an activity: its text, a Now Playing waveform, or a ring
/// for progress or work in flight.
enum Trailing: Equatable {
    case none
    case text(width: CGFloat)
    case wave
    case ring

    init(_ activity: Activity?, textWidth: CGFloat) {
        guard let activity else {
            self = .none
            return
        }
        if activity.trailing?.nonEmpty != nil {
            self = .text(width: textWidth)
        } else if activity.wave != nil {
            self = .wave
        } else if activity.progress != nil || activity.busy == true {
            self = .ring
        } else {
            self = .none
        }
    }
}

struct Notch: Equatable {
    var width: CGFloat
    var height: CGFloat
    var isHardware: Bool
    var menuBarHeight: CGFloat = 0
}

extension Notch {
    @MainActor
    init(screen: NSScreen, config: Config) {
        guard let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea else {
            self.init(
                width: config.pillWidth,
                height: config.pillHeight,
                isHardware: false,
                menuBarHeight: NSStatusBar.system.thickness
            )
            return
        }
        self.init(
            width: screen.frame.width - left.width - right.width,
            height: screen.safeAreaInsets.top,
            isHardware: true,
            menuBarHeight: screen.safeAreaInsets.top
        )
    }
}

/// Geometry measured from the iOS Dynamic Island and scaled from its 37 pt camera to the notch:
/// compact content is concentric with the capsule's ends and snug against the camera, both sides
/// are as wide as the wider one needs, and the expanded presentation lines its content up in rows
/// under the camera inside an even margin concentric with its corners.
struct Layout: Equatable {
    static let compactIcon: CGFloat = 20
    static let compactTextPad: CGFloat = 8
    static let compactInner: CGFloat = 3
    static let maximumCompactSide: CGFloat = 120
    static let ring: CGFloat = 18
    static let ringLine: CGFloat = 2.5
    static let wave = CGSize(width: 19.5, height: 13)
    static let waveBar: CGFloat = 2
    static let bubbleGap: CGFloat = 6
    static let keyline: CGFloat = 1

    // Expanded, measured from the iOS 26 Now Playing island (371 pt wide) point for point: a Mac
    // point is a little larger than an iPhone's, but the screen is about twice as far away.
    static let margin: CGFloat = 22
    static let art: CGFloat = 64
    static let artRadius: CGFloat = 0.17
    static let glyph: CGFloat = 40
    static let textGap: CGFloat = 20
    static let belowNotch: CGFloat = 2
    static let expandedRing: CGFloat = 24
    static let expandedRingLine: CGFloat = 3
    static let expandedWave = CGSize(width: 25, height: 21)
    static let expandedWaveBar: CGFloat = 2.8
    static let rowGap: CGFloat = 14
    static let barHeight: CGFloat = 7
    /// From the bottom of the art to the middle of the scrubber.
    static let scrubberGap: CGFloat = 24
    static let timeGap: CGFloat = 9
    /// From the middle of the scrubber to the middle of the transport controls, and from there
    /// to the bottom edge.
    static let controlsGap: CGFloat = 43
    static let controlsHeight: CGFloat = 44
    static let controlSpacing: CGFloat = 70
    static let expandedMinimumHeight: CGFloat = 84
    static let maximumExpandedTrailingWidth: CGFloat = 120

    var notch: Notch
    var config: Config

    var topInset: CGFloat { notch.isHardware ? 0 : config.pillTopInset }

    /// Insets the leading icon so it is concentric with the capsule's rounded end.
    var compactPad: CGFloat { (notch.height - Self.compactIcon) / 2 }

    /// The leading side: icon plus its concentric padding, and the attached minimal presentation.
    var minimalWidth: CGFloat { compactPad + Self.compactIcon + Self.compactInner }

    /// One side of the compact presentation. Both sides take this width so the island stays
    /// balanced around the camera.
    func compactSide(_ trailing: Trailing) -> CGFloat {
        let needed: CGFloat = switch trailing {
        case .none: 0
        case .text(let width): Self.compactTextPad + width + Self.compactInner
        case .wave: (notch.height - Self.wave.width) / 2 + Self.wave.width + Self.compactInner
        case .ring: (notch.height - Self.ring) / 2 + Self.ring + Self.compactInner
        }
        return max(minimalWidth, min(needed, Self.maximumCompactSide))
    }

    /// The detached minimal presentation: a circle, or an oval when a waveform needs the room.
    func bubbleWidth(_ trailing: Trailing) -> CGFloat {
        guard trailing == .wave else { return notch.height }
        return max(notch.height, Self.wave.width + 2 * compactPad + 2)
    }

    /// Wide enough for the leading art and the trailing value beside the text.
    func expandedWidth(trailingWidth: CGFloat) -> CGFloat {
        let side = max(Self.art, min(trailingWidth, Self.maximumExpandedTrailingWidth))
        return max(config.expandedWidth, notch.width + 2 * (Self.margin + Self.textGap + side))
    }

    /// The island's outline, horizontally relative to the center of the notch.
    func frame(for presentation: Presentation, side: CGFloat = 0, expanded: CGSize = .zero) -> CGRect {
        let half = notch.width / 2
        switch presentation {
        case .idle where notch.isHardware:
            return CGRect(x: -half, y: 0, width: notch.width, height: notch.height)
        case .idle:
            return CGRect(x: -notch.height / 2, y: 0, width: notch.height, height: notch.height)
        case .minimal:
            return CGRect(x: -half - minimalWidth, y: 0, width: notch.width + minimalWidth, height: notch.height)
        case .compact:
            return CGRect(x: -half - side, y: 0, width: notch.width + 2 * side, height: notch.height)
        case .expanded:
            return CGRect(x: -expanded.width / 2, y: 0, width: expanded.width, height: expanded.height)
        }
    }

    func hoverZone(at point: CGPoint, centerX: CGFloat) -> HoverZone {
        guard point.y < notch.menuBarHeight else { return .body }
        return abs(point.x - centerX) <= notch.width / 2 ? .handle : .menuBar
    }

    func cornerRadius(for presentation: Presentation, height: CGFloat) -> CGFloat {
        switch presentation {
        case .expanded: min(config.expandedRadius, height / 2)
        case .idle where notch.isHardware: config.notchRadius
        default: min(config.compactRadius ?? .infinity, height / 2)
        }
    }

    static func screenIndex(holding window: CGRect, in screens: [CGRect]) -> Int? {
        let overlaps = screens.map { screen in
            let shared = screen.intersection(window)
            return shared.isNull ? 0 : shared.width * shared.height
        }
        guard let largest = overlaps.max(), largest > 0 else { return nil }
        return overlaps.firstIndex(of: largest)
    }

    var windowSize: CGSize {
        let widest = max(
            expandedWidth(trailingWidth: .infinity),
            notch.width + 2 * Self.maximumCompactSide
        )
        let bubble = bubbleWidth(.wave) + Self.bubbleGap
        return CGSize(width: widest + 2 * bubble + 40, height: 260)
    }
}
