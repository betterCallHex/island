import AppKit

@MainActor
enum Artwork {
    static func image(_ icon: String, tint: NSColor, box: CGSize, scale: CGFloat) -> CGImage? {
        guard let source = source(icon, tint: tint) else { return nil }
        return rasterize(source, box: box, scale: scale)
    }

    static func isFile(_ icon: String) -> Bool {
        icon.hasPrefix("/") || icon.hasPrefix("~")
    }

    private static func source(_ icon: String, tint: NSColor) -> NSImage? {
        guard !isFile(icon) else {
            return NSImage(contentsOfFile: (icon as NSString).expandingTildeInPath)
        }
        let configuration = NSImage.SymbolConfiguration(pointSize: 64, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(hierarchicalColor: tint))
        return NSImage(systemSymbolName: icon, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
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
