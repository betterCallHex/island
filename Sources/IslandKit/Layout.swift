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

/// Geometry after Apple's Live Activity specifications: compact and minimal presentations are as
/// tall as the camera and fully rounded, the expanded presentation is 84–160 pt tall with corners
/// concentric to the display, and its content wraps tightly around the camera.
struct Layout: Equatable {
    static let slotPadding: CGFloat = 10
    static let maximumTrailingWidth: CGFloat = 110
    static let bubbleGap: CGFloat = 6
    static let expandedMargin: CGFloat = 20
    static let expandedIconSide: CGFloat = 44
    static let expandedGap: CGFloat = 12
    static let expandedMinimumHeight: CGFloat = 84
    static let maximumExpandedTrailingWidth: CGFloat = 120

    var notch: Notch
    var config: Config

    var topInset: CGFloat { notch.isHardware ? 0 : config.pillTopInset }
    var bubbleDiameter: CGFloat { notch.height }
    var minimalWidth: CGFloat { notch.height }

    /// Where expanded content starts below the island's top edge. A hardware island hangs from
    /// the bezel, so its content can sit close to it; a floating pill keeps an even inner margin.
    var expandedTop: CGFloat { notch.isHardware ? 10 : 14 }

    func slot(trailingWidth: CGFloat) -> CGFloat {
        max(notch.height + 6, min(trailingWidth, Self.maximumTrailingWidth) + 2 * Self.slotPadding)
    }

    /// Wide enough for the leading icon and the trailing value to sit beside the camera.
    func expandedWidth(trailingWidth: CGFloat) -> CGFloat {
        let side = max(Self.expandedIconSide, min(trailingWidth, Self.maximumExpandedTrailingWidth))
        return max(config.expandedWidth, notch.width + 2 * (Self.expandedMargin + Self.expandedGap + side))
    }

    /// The island's outline, horizontally relative to the center of the notch.
    func frame(for presentation: Presentation, slot: CGFloat = 0, expanded: CGSize = .zero) -> CGRect {
        let half = notch.width / 2
        switch presentation {
        case .idle where notch.isHardware:
            return CGRect(x: -half, y: 0, width: notch.width, height: notch.height)
        case .idle:
            return CGRect(x: -notch.height / 2, y: 0, width: notch.height, height: notch.height)
        case .minimal:
            return CGRect(x: -half - minimalWidth, y: 0, width: notch.width + minimalWidth, height: notch.height)
        case .compact:
            return CGRect(x: -half - slot, y: 0, width: notch.width + 2 * slot, height: notch.height)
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
            notch.width + 2 * slot(trailingWidth: .infinity)
        )
        return CGSize(width: widest + 2 * (bubbleDiameter + Self.bubbleGap) + 40, height: 260)
    }
}
