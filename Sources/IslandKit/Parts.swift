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

/// A Now Playing time, counting up (elapsed) or down (remaining). Its digits are layers showing
/// one glyph each of a pre-drawn strip; while the item plays every digit runs a discrete keyframe
/// animation of its `contentsRect` (see `ClockFace`), so the time keeps running in the render
/// server while this process sleeps. The elapsed time is left-aligned and the remaining time
/// right-aligned, and a blank leading digit is kept out of sight by shifting the glyphs, or the
/// minus sign, by one digit when it comes or goes.
@MainActor
final class Clock {
    let layer = CALayer()
    private let glyphs = CALayer()
    private let sign = CALayer()
    private let colon = CALayer()
    private var digits: [CALayer] = []
    private let countsDown: Bool
    private var face: ClockFace?
    private var style = ""
    private var cell = CGSize.zero
    private var signWidth: CGFloat = 0
    private var colonWidth: CGFloat = 0

    var isVisible: Bool { !layer.isHidden }

    /// The widest the time gets for its duration: the room to leave it beside the scrubber.
    var width: CGFloat {
        guard let face else { return 0 }
        return (countsDown ? signWidth : 0) + CGFloat(face.slots + 2) * cell.width + colonWidth
    }

    var height: CGFloat { cell.height }

    init(countsDown: Bool) {
        self.countsDown = countsDown
        layer.addSublayer(glyphs)
        for part in [sign, colon] {
            glyphs.addSublayer(part)
        }
    }

    /// `elapsed` is the position now; nil hides the time.
    func show(elapsed: Double?, duration: Double?, playing: Bool, font: NSFont, color: NSColor, scale: CGFloat) {
        guard let elapsed, let duration, let face = ClockFace(duration: duration, countsDown: countsDown) else {
            layer.isHidden = true
            face = nil
            return
        }
        layer.isHidden = false
        draw(font: font, color: color, scale: scale)
        if face != self.face {
            self.face = face
            arrange()
        }
        let position = min(max(elapsed, 0), duration)
        let value = countsDown ? duration - position : position
        for (index, digit) in digits.prefix(face.places.count).enumerated() {
            digit.removeAnimation(forKey: "count")
            digit.contentsRect = Self.rect(face.glyph(index, value: value))
            guard playing else { continue }
            let cycle = face.cycle(index, value: value)
            let count = CAKeyframeAnimation(keyPath: "contentsRect")
            count.calculationMode = .discrete
            count.values = cycle.glyphs.map { NSValue(rect: Self.rect($0)) }
            count.keyTimes = (0...cycle.glyphs.count).map { NSNumber(value: Double($0) / Double(cycle.glyphs.count)) }
            count.duration = cycle.period
            count.timeOffset = cycle.offset
            count.repeatCount = .infinity
            digit.add(count, forKey: "count")
        }
        shiftBlanks(face, value: value, end: duration, playing: playing)
    }

    private func shiftBlanks(_ face: ClockFace, value: Double, end: Double, playing: Bool) {
        let moving = countsDown ? sign : glyphs
        let home = countsDown ? signWidth / 2 : layer.bounds.width / 2
        let direction: CGFloat = countsDown ? 1 : -1
        func place(_ blanks: Int) -> CGFloat { home + direction * CGFloat(blanks) * cell.width }
        moving.removeAnimation(forKey: "blanks")
        moving.position.x = place(face.blanks(value: value))
        guard playing, let change = face.blanksChange(value: value, end: end) else { return }
        let after = countsDown ? value - change : value + change
        let shift = CAKeyframeAnimation(keyPath: "position.x")
        shift.calculationMode = .discrete
        shift.values = [place(face.blanks(value: value)), place(face.blanks(value: after))]
        shift.keyTimes = [0, NSNumber(value: change / (change + 1)), 1]
        shift.duration = change + 1
        shift.fillMode = .forwards
        shift.isRemovedOnCompletion = false
        moving.add(shift, forKey: "blanks")
    }

    /// Glyphs are drawn once per font, color and scale: ten digits and a blank in one strip,
    /// plus the colon and the minus sign.
    private func draw(font: NSFont, color: NSColor, scale: CGFloat) {
        let style = "\(font)|\(color)|\(scale)"
        guard style != self.style else { return }
        self.style = style
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let measure = { (text: String) in NSAttributedString(string: text, attributes: attributes).size() }
        let digit = (0...9).map { measure(String($0)).width }.max() ?? 0
        cell = CGSize(width: ceil(digit), height: ceil(font.ascender - font.descender + font.leading))
        signWidth = ceil(measure("−").width + 1)
        colonWidth = ceil(measure(":").width)
        let strip = Self.render((0...9).map(String.init) + [""], cell: cell, attributes: attributes, scale: scale)
        for digit in digits {
            digit.contents = strip
        }
        sign.contents = Self.render(["−"], cell: CGSize(width: signWidth, height: cell.height), attributes: attributes, scale: scale)
        colon.contents = Self.render([":"], cell: CGSize(width: colonWidth, height: cell.height), attributes: attributes, scale: scale)
        self.strip = strip
        for part in [sign, colon] + digits {
            part.contentsScale = scale
        }
        face = nil
    }

    private var strip: CGImage?

    private func arrange() {
        guard let face else { return }
        let count = face.places.count
        while digits.count < count {
            let digit = CALayer()
            digit.contents = strip
            digit.contentsScale = colon.contentsScale
            glyphs.addSublayer(digit)
            digits.append(digit)
        }
        for (index, digit) in digits.enumerated() {
            digit.isHidden = index >= count
        }
        layer.bounds = CGRect(x: 0, y: 0, width: width, height: cell.height)
        glyphs.bounds = layer.bounds
        glyphs.position = CGPoint(x: layer.bounds.midX, y: layer.bounds.midY)
        var x: CGFloat = 0
        sign.isHidden = !countsDown
        if countsDown {
            sign.bounds = CGRect(x: 0, y: 0, width: signWidth, height: cell.height)
            sign.position = CGPoint(x: signWidth / 2, y: cell.height / 2)
            x += signWidth
        }
        for index in 0..<count {
            if index == face.slots {
                colon.bounds = CGRect(x: 0, y: 0, width: colonWidth, height: cell.height)
                colon.position = CGPoint(x: x + colonWidth / 2, y: cell.height / 2)
                x += colonWidth
            }
            digits[index].bounds = CGRect(origin: .zero, size: cell)
            digits[index].position = CGPoint(x: x + cell.width / 2, y: cell.height / 2)
            x += cell.width
        }
    }

    private static func rect(_ glyph: Int) -> CGRect {
        CGRect(x: CGFloat(glyph) / 11, y: 0, width: 1.0 / 11, height: 1)
    }

    private static func render(_ texts: [String], cell: CGSize, attributes: [NSAttributedString.Key: Any], scale: CGFloat) -> CGImage? {
        guard cell.width > 0, cell.height > 0,
              let bitmap = NSBitmapImageRep(
                  bitmapDataPlanes: nil,
                  pixelsWide: Int(ceil(cell.width * CGFloat(texts.count) * scale)),
                  pixelsHigh: Int(ceil(cell.height * scale)),
                  bitsPerSample: 8,
                  samplesPerPixel: 4,
                  hasAlpha: true,
                  isPlanar: false,
                  colorSpaceName: .deviceRGB,
                  bytesPerRow: 0,
                  bitsPerPixel: 0
              )
        else { return nil }
        bitmap.size = CGSize(width: cell.width * CGFloat(texts.count), height: cell.height)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        for (index, text) in texts.enumerated() {
            let string = NSAttributedString(string: text, attributes: attributes)
            let x = CGFloat(index) * cell.width + (cell.width - string.size().width) / 2
            string.draw(at: CGPoint(x: x, y: 0))
        }
        NSGraphicsContext.restoreGraphicsState()
        return bitmap.cgImage
    }
}
