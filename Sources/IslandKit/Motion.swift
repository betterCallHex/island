import AppKit

struct Spring {
    var response: Double
    var damping: Double

    func animation(_ keyPath: String) -> CASpringAnimation {
        let animation = CASpringAnimation(keyPath: keyPath)
        animation.mass = 1
        animation.stiffness = pow(2 * .pi / response, 2)
        animation.damping = 4 * .pi * damping / response
        animation.duration = animation.settlingDuration
        return animation
    }

    var settlingDuration: Double { animation("opacity").settlingDuration }
}

struct Motion {
    var shape: Spring
    var fade: Spring
    var effects: Bool

    /// Outgoing content leaves faster than incoming content arrives, so the two never read as
    /// a double exposure while the shape morphs.
    var conceal: Spring { effects ? Spring(response: 0.16, damping: 1) : fade }

    var settlingDuration: Double {
        max(shape.settlingDuration, fade.settlingDuration, conceal.settlingDuration)
    }

    static let reduced = Motion(
        shape: Spring(response: 0.25, damping: 1),
        fade: Spring(response: 0.25, damping: 1),
        effects: false
    )

    static let yield = Motion(
        shape: Spring(response: 0.2, damping: 1),
        fade: Spring(response: 0.12, damping: 1),
        effects: false
    )

    @MainActor
    static func between(_ from: Presentation, _ to: Presentation, config: Config) -> Motion {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return .reduced }
        let grows = to >= from
        return Motion(
            shape: grows
                ? Spring(response: config.expandResponse, damping: config.expandDamping)
                : Spring(response: config.collapseResponse, damping: config.collapseDamping),
            fade: Spring(response: 0.3, damping: 1),
            effects: true
        )
    }
}

extension CALayer {
    func spring(bounds target: CGRect, _ spring: Spring) {
        let current = bounds
        guard current != target else { return }
        bounds = target
        let delta = CGRect(
            x: current.minX - target.minX,
            y: current.minY - target.minY,
            width: current.width - target.width,
            height: current.height - target.height
        )
        addAdditive("bounds", from: NSValue(rect: delta), to: NSValue(rect: .zero), spring)
    }

    func spring(position target: CGPoint, _ spring: Spring) {
        let current = position
        guard current != target else { return }
        position = target
        let delta = CGPoint(x: current.x - target.x, y: current.y - target.y)
        addAdditive("position", from: NSValue(point: delta), to: NSValue(point: .zero), spring)
    }

    func spring(cornerRadius target: CGFloat, _ spring: Spring) {
        let current = cornerRadius
        guard current != target else { return }
        cornerRadius = target
        addAdditive("cornerRadius", from: current - target, to: 0, spring)
    }

    func spring(opacity target: Float, _ spring: Spring) {
        let current = opacity
        guard current != target else { return }
        opacity = target
        addAdditive("opacity", from: current - target, to: 0, spring)
    }

    func spring(_ keyPath: String, to target: CGFloat, _ spring: Spring) {
        let model = (value(forKeyPath: keyPath) as? NSNumber)?.doubleValue
        guard model != Double(target) else { return }
        let onScreen = (presentation()?.value(forKeyPath: keyPath) as? NSNumber)?.doubleValue ?? model ?? target
        setValue(target, forKeyPath: keyPath)
        let animation = spring.animation(keyPath)
        animation.fromValue = onScreen
        animation.toValue = target
        add(animation, forKey: keyPath)
    }

    private func addAdditive(_ keyPath: String, from: Any, to: Any, _ spring: Spring) {
        let animation = spring.animation(keyPath)
        animation.isAdditive = true
        animation.fromValue = from
        animation.toValue = to
        add(animation, forKey: nil)
    }
}
