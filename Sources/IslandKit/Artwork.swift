import AppKit

@MainActor
enum Artwork {
    static func image(_ icon: String, tint: NSColor, box: CGSize, scale: CGFloat) -> CGImage? {
        guard let source = source(icon, tint: tint) else { return nil }
        return rasterize(source, box: box, scale: scale)
    }

    /// The color iOS tints a Now Playing waveform with: the most vivid color in the art, kept
    /// light enough to read on black, or a light gray for art without one.
    static func accent(ofFile path: String) -> String? {
        guard let image = picture(at: path),
              let small = rasterize(image, box: CGSize(width: 12, height: 12), scale: 1)
        else { return nil }
        let bitmap = NSBitmapImageRep(cgImage: small)
        var best: (score: CGFloat, hue: CGFloat, saturation: CGFloat) = (0, 0, 0)
        for x in 0..<bitmap.pixelsWide {
            for y in 0..<bitmap.pixelsHigh {
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), color.alphaComponent > 0.5 else { continue }
                let score = color.saturationComponent * color.brightnessComponent
                if score > best.score {
                    best = (score, color.hueComponent, color.saturationComponent)
                }
            }
        }
        let color = best.score > 0.2
            ? NSColor(colorSpace: .sRGB, hue: best.hue, saturation: min(best.saturation, 0.6), brightness: 0.95, alpha: 1)
            : NSColor(srgbRed: 0.85, green: 0.85, blue: 0.85, alpha: 1)
        return String(
            format: "#%02X%02X%02X",
            Int(round(color.redComponent * 255)),
            Int(round(color.greenComponent * 255)),
            Int(round(color.blueComponent * 255))
        )
    }

    static func isFile(_ icon: String) -> Bool {
        icon.hasPrefix("/") || icon.hasPrefix("~")
    }

    private static func source(_ icon: String, tint: NSColor) -> NSImage? {
        guard !isFile(icon) else {
            return picture(at: (icon as NSString).expandingTildeInPath)
        }
        let configuration = NSImage.SymbolConfiguration(pointSize: 64, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(hierarchicalColor: tint))
        return NSImage(systemSymbolName: icon, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
    }

    /// A picture by its extension, or by its contents when the extension says nothing, as for
    /// album art saved straight from the player.
    private static func picture(at path: String) -> NSImage? {
        NSImage(contentsOfFile: path) ?? (try? Data(contentsOf: URL(fileURLWithPath: path))).flatMap(NSImage.init(data:))
    }

    private static func rasterize(_ image: NSImage, box: CGSize, scale: CGFloat) -> CGImage? {
        guard image.size.width > 0, image.size.height > 0,
              let bitmap = NSBitmapImageRep(
                  bitmapDataPlanes: nil,
                  pixelsWide: Int(box.width * scale),
                  pixelsHigh: Int(box.height * scale),
                  bitsPerSample: 8,
                  samplesPerPixel: 4,
                  hasAlpha: true,
                  isPlanar: false,
                  colorSpaceName: .deviceRGB,
                  bytesPerRow: 0,
                  bitsPerPixel: 0
              )
        else { return nil }
        bitmap.size = box
        let fit = min(box.width / image.size.width, box.height / image.size.height)
        let drawn = CGSize(width: image.size.width * fit, height: image.size.height * fit)
        let origin = CGPoint(x: (box.width - drawn.width) / 2, y: (box.height - drawn.height) / 2)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        image.draw(in: CGRect(origin: origin, size: drawn))
        NSGraphicsContext.restoreGraphicsState()
        return bitmap.cgImage
    }
}

extension NSColor {
    private static let named: [String: NSColor] = [
        "red": .systemRed, "orange": .systemOrange, "yellow": .systemYellow,
        "green": .systemGreen, "mint": .systemMint, "teal": .systemTeal,
        "cyan": .systemCyan, "blue": .systemBlue, "indigo": .systemIndigo,
        "purple": .systemPurple, "pink": .systemPink, "brown": .systemBrown,
        "gray": .systemGray, "white": .white,
    ]

    static func tint(_ value: String?) -> NSColor {
        guard let value = value?.lowercased().nonEmpty else { return .white }
        return named[value] ?? hex(value) ?? .white
    }

    private static func hex(_ value: String) -> NSColor? {
        let digits = value.hasPrefix("#") ? String(value.dropFirst()) : value
        guard digits.count == 6 || digits.count == 8, let number = UInt32(digits, radix: 16) else { return nil }
        let rgba = digits.count == 6 ? number << 8 | 0xFF : number
        return NSColor(
            srgbRed: CGFloat(rgba >> 24 & 0xFF) / 255,
            green: CGFloat(rgba >> 16 & 0xFF) / 255,
            blue: CGFloat(rgba >> 8 & 0xFF) / 255,
            alpha: CGFloat(rgba & 0xFF) / 255
        )
    }
}
