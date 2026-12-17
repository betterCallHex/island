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

/// The shape morphs on one spring while its content only crossfades: outgoing content leaves
/// on `conceal`, faster than incoming content arrives on `fade`, so the two never read as a
/// double exposure.
struct Motion {
    var shape: Spring
    var fade: Spring
    var conceal: Spring

    var settlingDuration: Double {
        max(shape.settlingDuration, fade.settlingDuration, conceal.settlingDuration)
    }

    static let reduced = Motion(
        shape: Spring(response: 0.25, damping: 1),
        fade: Spring(response: 0.25, damping: 1),
        conceal: Spring(response: 0.25, damping: 1)
    )

    static let yield = Motion(
        shape: Spring(response: 0.2, damping: 1),
        fade: Spring(response: 0.12, damping: 1),
        conceal: Spring(response: 0.12, damping: 1)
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
            conceal: Spring(response: 0.16, damping: 1)
        )
    }
}

extension CALayer {
    /// Each component springs on its own: as one rect, a growing shape's delta has a negative
    /// size, which Core Animation standardizes into a shape far larger than the one on screen.
    func spring(bounds target: CGRect, _ spring: Spring) {
        let current = bounds
        guard current != target else { return }
        bounds = target
        let deltas = [
            ("bounds.origin.x", current.minX - target.minX),
            ("bounds.origin.y", current.minY - target.minY),
            ("bounds.size.width", current.width - target.width),
            ("bounds.size.height", current.height - target.height),
        ]
        for (keyPath, delta) in deltas where delta != 0 {
            addAdditive(keyPath, from: delta, to: 0, spring)
        }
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
        add(animation, forKey: "\(keyPath) \(UUID().uuidString)")
    }
}
