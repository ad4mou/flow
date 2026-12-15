import CoreGraphics
import Foundation

/// Picks a small palette of characteristic colours from an image.
///
/// The image is drawn into a 24×24 bitmap; pixels are grouped into 12 hue
/// buckets (plus one for greys), weighted toward saturated, bright pixels,
/// and the strongest buckets' average colours become the palette.
enum ColorExtractor {
    static func palette(from image: CGImage, count: Int = 4) -> [RGB] {
        let side = 24
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return [] }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))

        struct Bucket { var weight = 0.0; var r = 0.0; var g = 0.0; var b = 0.0; var n = 0.0 }
        var buckets = [Bucket](repeating: Bucket(), count: 13)

        for i in stride(from: 0, to: pixels.count, by: 4) {
            let c = RGB(Double(pixels[i]) / 255, Double(pixels[i + 1]) / 255, Double(pixels[i + 2]) / 255)
            let hsb = c.hsb
            let index = hsb.s < 0.18 || hsb.b < 0.12 ? 12 : min(11, Int(hsb.h * 12))
            // Vivid pixels count more, so a small red logo beats a big grey wall.
            let weight = index == 12 ? 0.25 : 0.3 + hsb.s * hsb.b * 2
            buckets[index].weight += weight
            buckets[index].r += c.r; buckets[index].g += c.g; buckets[index].b += c.b
            buckets[index].n += 1
        }

        var colors = buckets.enumerated()
            .filter { $0.element.n > 0 }
            .sorted { $0.element.weight > $1.element.weight }
            .prefix(count)
            .map { RGB($0.element.r / $0.element.n, $0.element.g / $0.element.n, $0.element.b / $0.element.n) }

        // Pad monochrome artwork with lighter/darker shades of what we found.
        let base = colors.first ?? RGB(0.3, 0.3, 0.35)
        var shade = 0
        while colors.count < count {
            let hsb = base.hsb
            let factor = [0.55, 1.35, 0.8, 1.15][shade % 4]
            colors.append(RGB(h: hsb.h, s: hsb.s, b: min(1, max(0.08, hsb.b * factor))))
            shade += 1
        }
        return colors
    }
}
