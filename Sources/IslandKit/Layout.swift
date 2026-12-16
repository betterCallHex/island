import AppKit

enum Presentation: Int, Comparable {
    case idle, compact, expanded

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

struct Layout: Equatable {
    static let slotPadding: CGFloat = 10
    static let maximumTrailingWidth: CGFloat = 110
    static let bubbleGap: CGFloat = 6

    var notch: Notch
    var config: Config

    var topInset: CGFloat { notch.isHardware ? 0 : config.pillTopInset }
    var bubbleDiameter: CGFloat { notch.height }

    func slot(trailingWidth: CGFloat) -> CGFloat {
        max(notch.height + 6, min(trailingWidth, Self.maximumTrailingWidth) + 2 * Self.slotPadding)
    }

    func size(for presentation: Presentation, slot: CGFloat, expandedHeight: CGFloat) -> CGSize {
        switch presentation {
        case .idle where notch.isHardware:
            CGSize(width: notch.width, height: notch.height)
        case .idle:
            CGSize(width: notch.height, height: notch.height)
        case .compact:
            CGSize(width: notch.width + 2 * slot, height: notch.height)
        case .expanded:
            CGSize(width: max(config.expandedWidth, notch.width + 2 * slot), height: expandedHeight)
        }
    }

    func hoverZone(at point: CGPoint, centerX: CGFloat) -> HoverZone {
        guard point.y < notch.menuBarHeight else { return .body }
        return abs(point.x - centerX) <= notch.width / 2 ? .handle : .menuBar
    }

    func cornerRadius(for presentation: Presentation) -> CGFloat {
        switch presentation {
        case .expanded: config.expandedRadius
        case _ where !notch.isHardware: notch.height / 2
        case .idle: config.notchRadius
        case .compact: config.compactRadius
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
        let widest = max(config.expandedWidth, notch.width + 2 * slot(trailingWidth: .infinity))
        return CGSize(width: widest + 2 * (bubbleDiameter + Self.bubbleGap) + 40, height: 260)
    }
}
