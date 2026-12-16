import AppKit

@MainActor
final class Icon {
    let layer = CALayer()
    private var key = ""

    var isVisible: Bool { !layer.isHidden }

    init() {
        layer.contentsGravity = .resizeAspect
        layer.cornerCurve = .continuous
    }

    func show(_ icon: String?, tint: NSColor, box: CGSize, scale: CGFloat) {
        layer.bounds.size = box
        let key = "\(icon ?? "")|\(tint)|\(box)|\(scale)"
        guard key != self.key else { return }
        self.key = key
        let image = icon?.nonEmpty.flatMap { Artwork.image($0, tint: tint, box: box, scale: scale) }
        let isPicture = icon.map(Artwork.isFile) ?? false
        layer.contents = image
        layer.contentsScale = scale
        layer.isHidden = image == nil
        layer.cornerRadius = isPicture ? box.width * 0.225 : 0
        layer.masksToBounds = isPicture
    }
}

@MainActor
final class Label {
    let layer = CATextLayer()
    private(set) var width: CGFloat = 0

    var height: CGFloat { layer.bounds.height }
    var isVisible: Bool { !layer.isHidden }

    init(alignment: CATextLayerAlignmentMode = .left) {
        layer.alignmentMode = alignment
        layer.truncationMode = .end
        layer.isWrapped = false
    }

    private var shown: NSAttributedString?

    /// Unchanged text is never laid out or rasterized again, so a stream of updates that only
    /// touch other fields costs nothing here.
    func show(_ text: String?, font: NSFont, color: NSColor, scale: CGFloat) {
        guard let text = text?.nonEmpty else {
            layer.isHidden = true
            width = 0
            shown = nil
            return
        }
        let attributed = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
        layer.isHidden = false
        guard attributed != shown || layer.contentsScale != scale else { return }
        shown = attributed
        layer.string = attributed
        layer.contentsScale = scale
        width = ceil(attributed.size().width)
        layer.bounds.size = CGSize(width: width, height: ceil(font.ascender - font.descender + font.leading))
    }
}

@MainActor
final class Ring {
    let layer = CALayer()
    private let track = CAShapeLayer()
    private let fill = CAShapeLayer()

    var isVisible: Bool { !layer.isHidden }

    init(diameter: CGFloat, lineWidth: CGFloat) {
        layer.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
        let path = CGMutablePath()
        path.addArc(
            center: CGPoint(x: diameter / 2, y: diameter / 2),
            radius: (diameter - lineWidth) / 2,
            startAngle: -.pi / 2,
            endAngle: 1.5 * .pi,
            clockwise: false
        )
        for shape in [track, fill] {
            shape.frame = layer.bounds
            shape.path = path
            shape.fillColor = nil
            shape.lineWidth = lineWidth
            shape.lineCap = .round
            layer.addSublayer(shape)
        }
    }

    func show(progress: Double?, busy: Bool, tint: NSColor, spring: Spring) {
        layer.isHidden = progress == nil && !busy
        track.strokeColor = tint.withAlphaComponent(0.25).cgColor
        fill.strokeColor = tint.cgColor
        guard busy, !layer.isHidden else {
            layer.removeAnimation(forKey: "spin")
            fill.spring("strokeEnd", to: CGFloat(min(max(progress ?? 0, 0), 1)), spring)
            return
        }
        fill.strokeEnd = 0.3
        guard layer.animation(forKey: "spin") == nil else { return }
        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        spin.byValue = 2 * Double.pi
        spin.duration = 0.9
        spin.repeatCount = .infinity
        layer.add(spin, forKey: "spin")
    }
}

/// The Now Playing waveform: rounded bars that rise and fall while music plays and rest low
/// when it pauses. Each bar loops one autoreversing animation in the render server, so a
/// playing waveform costs this process nothing per frame.
@MainActor
final class Wave {
    private static let heights: [CGFloat] = [0.45, 0.8, 1, 0.62, 0.9, 0.5]
    private static let periods: [Double] = [0.47, 0.39, 0.53, 0.43, 0.36, 0.5]
    private static let resting: CGFloat = 0.25

    let layer = CALayer()
    private var bars: [CALayer] = []
    private var isPlaying: Bool?

    var isVisible: Bool { !layer.isHidden }

    init(size: CGSize, bar: CGFloat) {
        layer.bounds = CGRect(origin: .zero, size: size)
        let count = Self.heights.count
        let gap = (size.width - CGFloat(count) * bar) / CGFloat(count - 1)
        bars = (0..<count).map { index in
            let shape = CALayer()
            shape.bounds = CGRect(x: 0, y: 0, width: bar, height: size.height)
            shape.position = CGPoint(x: CGFloat(index) * (bar + gap) + bar / 2, y: size.height / 2)
            shape.cornerRadius = bar / 2
            layer.addSublayer(shape)
            return shape
        }
    }

    /// `playing` nil hides the waveform.
    func show(playing: Bool?, tint: NSColor) {
        layer.isHidden = playing == nil
        for bar in bars {
            bar.backgroundColor = tint.cgColor
        }
        guard let playing, playing != isPlaying else { return }
        isPlaying = playing
        for (index, bar) in bars.enumerated() {
            let peak = Self.heights[index]
            bar.removeAnimation(forKey: "level")
            bar.setValue(playing ? peak : max(Self.resting, bar.bounds.width / bar.bounds.height), forKeyPath: "transform.scale.y")
            guard playing else { continue }
            let level = CABasicAnimation(keyPath: "transform.scale.y")
            level.fromValue = max(0.2, peak * 0.35)
            level.toValue = peak
            level.duration = Self.periods[index]
            level.autoreverses = true
            level.repeatCount = .infinity
            level.timeOffset = Self.periods[index] * Double(index) * 0.37
            level.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            bar.add(level, forKey: "level")
        }
    }

    func hide() {
        show(playing: nil, tint: .clear)
    }
}
