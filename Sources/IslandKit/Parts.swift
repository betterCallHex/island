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
