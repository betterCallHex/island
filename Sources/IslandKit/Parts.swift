import AppKit

@MainActor
final class Icon {
    let layer = CALayer()
    private var key = ""
    /// Corner radius of a picture, as a fraction of its side.
    var pictureRadius: CGFloat = 0.225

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
        layer.cornerRadius = isPicture ? box.width * pictureRadius : 0
        layer.masksToBounds = isPicture
    }
}

/// One line of text, drawn by AppKit into the layer's contents. CATextLayer draws a truncated
/// line below its baseline and without an ellipsis (LabelTests), so the label truncates itself.
@MainActor
final class Label {
    let layer = CALayer()
    /// The width the whole text needs; `fit` may draw it narrower, ending in an ellipsis.
    private(set) var width: CGFloat = 0
    private let paragraph = NSMutableParagraphStyle()
    private var shown: NSAttributedString?
    private var drawn: (text: NSAttributedString, size: CGSize, scale: CGFloat)?

    var height: CGFloat { layer.bounds.height }
    var isVisible: Bool { !layer.isHidden }

    /// The layer's anchor is the aligned edge, so a position stays put when the text changes width.
    init(alignment: NSTextAlignment = .left) {
        paragraph.lineBreakMode = .byTruncatingTail
        paragraph.alignment = alignment
        layer.anchorPoint = CGPoint(x: alignment == .right ? 1 : 0, y: 0.5)
    }

    /// Unchanged text is never laid out or rasterized again, so a stream of updates that only
    /// touch other fields costs nothing here.
    func show(_ text: String?, font: NSFont, color: NSColor, scale: CGFloat) {
        guard let text = text?.nonEmpty else {
            layer.isHidden = true
            width = 0
            shown = nil
            return
        }
        layer.isHidden = false
        let attributed = NSAttributedString(
            string: text,
            attributes: [.font: font, .foregroundColor: color, .paragraphStyle: paragraph]
        )
        layer.contentsScale = scale
        if attributed != shown {
            shown = attributed
            width = ceil(attributed.size().width)
            layer.bounds.size = CGSize(width: width, height: ceil(font.ascender - font.descender + font.leading))
        }
        draw()
    }

    func fit(_ available: CGFloat) {
        layer.bounds.size.width = available
        draw()
    }

    private func draw() {
        guard let shown else { return }
        let size = layer.bounds.size
        let scale = layer.contentsScale
        if let drawn, drawn.text == shown, drawn.size == size, drawn.scale == scale { return }
        drawn = (shown, size, scale)
        layer.contents = Self.render(shown, size: size, scale: scale)
    }

    private static func render(_ text: NSAttributedString, size: CGSize, scale: CGFloat) -> CGImage? {
        guard size.width > 0, size.height > 0,
              let bitmap = NSBitmapImageRep(
                  bitmapDataPlanes: nil,
                  pixelsWide: Int(ceil(size.width * scale)),
                  pixelsHigh: Int(ceil(size.height * scale)),
                  bitsPerSample: 8,
                  samplesPerPixel: 4,
                  hasAlpha: true,
                  isPlanar: false,
                  colorSpaceName: .deviceRGB,
                  bytesPerRow: 0,
                  bitsPerPixel: 0
              )
        else { return nil }
        bitmap.size = size
        NSGraphicsContext.saveGraphicsState()
        let context = NSGraphicsContext(bitmapImageRep: bitmap)
        context?.cgContext.setShouldSmoothFonts(false)
        NSGraphicsContext.current = context
        text.draw(with: CGRect(origin: .zero, size: size), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        NSGraphicsContext.restoreGraphicsState()
        return bitmap.cgImage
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
}
