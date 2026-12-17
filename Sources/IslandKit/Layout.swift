import AppKit

enum Presentation: Int, Comparable {
    case idle, compact, expanded

    static func < (left: Presentation, right: Presentation) -> Bool {
        left.rawValue < right.rawValue
    }
}

enum HoverZone {
    case island, menuBar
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

/// Compact geometry follows the iOS Dynamic Island, which the HIG gives as the Mac menu bar's
/// Live Activity spec, scaled from its 37 pt camera to the notch. The expanded rows are one line
/// each in the macOS 13 pt text style, inside a 14 pt margin concentric with the corners:
/// https://developer.apple.com/design/human-interface-guidelines/live-activities
struct Layout: Equatable {
    static let compactIcon: CGFloat = 20
    static let compactTextPad: CGFloat = 8
    static let compactInner: CGFloat = 3
    static let compactBadgeGap: CGFloat = 5
    static let maximumCompactSide: CGFloat = 120
    static let ring: CGFloat = 16
    static let ringLine: CGFloat = 2.5
    static let wave = CGSize(width: 18, height: 12)
    static let waveBar: CGFloat = 2
    static let keyline: CGFloat = 1

    static let margin: CGFloat = 14
    static let art: CGFloat = 26
    static let artRadius: CGFloat = 6 / 26
    static let glyph: CGFloat = 18
    static let leadingBox: CGFloat = 26
    static let textGap: CGFloat = 10
    static let subtitleGap: CGFloat = 6
    static let shortestSubtitle: CGFloat = 40
    static let belowNotch: CGFloat = 6
    static let rowHeight: CGFloat = 26
    static let rowGap: CGFloat = 8
    static let expandedRing: CGFloat = 16
    static let expandedRingLine: CGFloat = 2.2
    static let expandedWave = CGSize(width: 18, height: 12)
    static let expandedWaveBar: CGFloat = 2
    static let controlWidth: CGFloat = 32
    static let maximumExpandedTrailingWidth: CGFloat = 96
    static let maximumRows = 5

    var notch: Notch
    var config: Config

    var topInset: CGFloat { notch.isHardware ? 0 : config.pillTopInset }

    /// Insets the leading icon so it is concentric with the capsule's rounded end.
    var compactPad: CGFloat { (notch.height - Self.compactIcon) / 2 }

    var leadingWidth: CGFloat { compactPad + Self.compactIcon + Self.compactInner }

    /// One side of the compact presentation. Both sides take this width so the island stays
    /// balanced around the camera. `badge` is the width of the count of other activities.
    func compactSide(_ trailing: Trailing, badge: CGFloat = 0) -> CGFloat {
        let beside = badge > 0 ? badge + Self.compactBadgeGap : 0
        let needed: CGFloat = switch trailing {
        case .none: badge > 0 ? Self.compactTextPad + badge + Self.compactInner : 0
        case .text(let width): Self.compactTextPad + width + beside + Self.compactInner
        case .wave: roomCenteredInCap(Self.wave.width) + beside
        case .ring: roomCenteredInCap(Self.ring) + beside
        }
        return max(leadingWidth, min(needed, Self.maximumCompactSide))
    }

    private func roomCenteredInCap(_ element: CGFloat) -> CGFloat {
        (notch.height - element) / 2 + element + Self.compactInner
    }

    var expandedWidth: CGFloat {
        max(config.expandedWidth, notch.width + 2 * (Self.margin + Self.leadingBox + Self.textGap))
    }

    /// The island's outline, horizontally relative to the center of the notch.
    func frame(for presentation: Presentation, side: CGFloat = 0, expanded: CGSize = .zero) -> CGRect {
        let half = notch.width / 2
        switch presentation {
        case .idle where notch.isHardware:
            return CGRect(x: -half, y: 0, width: notch.width, height: notch.height)
        case .idle:
            return CGRect(x: -notch.height / 2, y: 0, width: notch.height, height: notch.height)
        case .compact:
            return CGRect(x: -half - side, y: 0, width: notch.width + 2 * side, height: notch.height)
        case .expanded:
            return CGRect(x: -expanded.width / 2, y: 0, width: expanded.width, height: expanded.height)
        }
    }

    /// The activities the expanded list has room for, front first. The one `kept` (Now Playing,
    /// last once paused) takes the last line rather than fall off a full list with its controls.
    static func rows(_ activities: [Activity], keeping kept: String?) -> [Activity] {
        let lines = folded(activities)
        var shown = Array(lines.prefix(maximumRows))
        guard let kept, shown.count == maximumRows, !shown.contains(where: { $0.id == kept }),
              let activity = lines.first(where: { $0.id == kept })
        else { return shown }
        shown[shown.count - 1] = activity
        return shown
    }

    /// Activities that only spin (busy, no progress) under the same icon, such as several
    /// Claude sessions at work, share one line where the first of them stood: how many are
    /// working, then their names, dimmed.
    private static func folded(_ activities: [Activity]) -> [Activity] {
        let spinning = { (activity: Activity) in activity.busy == true && activity.progress == nil }
        return activities.compactMap { activity in
            guard spinning(activity) else { return activity }
            let group = activities.filter { spinning($0) && $0.icon == activity.icon }
            guard group.count > 1 else { return activity }
            guard group[0].id == activity.id else { return nil }
            let names = group.compactMap(\.title).reduce(into: [String]()) { names, name in
                if !names.contains(name) { names.append(name) }
            }
            return Activity(
                id: "working \(activity.icon ?? "")",
                icon: activity.icon,
                tint: activity.tint,
                title: "\(group.count) working",
                subtitle: names.joined(separator: ", "),
                busy: true
            )
        }
    }

    /// `island` is the shape on screen now, in the same top-down coordinates as `point`. A
    /// pointer that reaches the island along the menu bar is after a menu it covers, so it stays
    /// in the menu bar; one that comes up from below is after the island.
    static func hoverZone(at point: CGPoint, island: CGRect, menuBarHeight: CGFloat, from previous: HoverZone?) -> HoverZone? {
        let inMenuBar = point.y < menuBarHeight
        guard island.contains(point) else { return inMenuBar ? .menuBar : nil }
        return previous == .menuBar && inMenuBar ? .menuBar : .island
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
        let widest = max(expandedWidth, notch.width + 2 * Self.maximumCompactSide)
        let rows = CGFloat(Self.maximumRows) * (Self.rowHeight + Self.rowGap) - Self.rowGap
        return CGSize(width: widest + 40, height: topInset + notch.height + Self.belowNotch + rows + Self.margin + 20)
    }
}
