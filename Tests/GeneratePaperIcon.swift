import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// Original letter outlines, drawn as paths without loading a font.
@main struct GeneratePaperIcon {
    static func main() throws {
        let destination = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        for size in [16, 32, 64, 128, 256, 512, 1024] {
            let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                                    bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            let side = CGFloat(size)
            let margin = side * 0.045
            let tile = CGRect(x: margin, y: margin, width: side - 2 * margin, height: side - 2 * margin)
            context.setFillColor(gray: 1, alpha: 1)
            context.addPath(CGPath(roundedRect: tile, cornerWidth: side * 0.18, cornerHeight: side * 0.18, transform: nil))
            context.fillPath()

            context.saveGState()
            context.addPath(CGPath(roundedRect: tile, cornerWidth: side * 0.18, cornerHeight: side * 0.18, transform: nil))
            context.clip()
            let stripes: [(top: CGFloat, thickness: CGFloat)] = [
                (0.153, 0.023), (0.311, 0.025), (0.472, 0.025), (0.632, 0.024), (0.789, 0.022)
            ]
            for (top, thickness) in stripes {
                let y = side * (1 - top)
                let blue = side * thickness * 0.9
                let yellow = side * thickness * 3 * 0.85
                context.setFillColor(red: 0.820, green: 0.9025, blue: 0.96625, alpha: 1)
                context.fill(CGRect(x: 0, y: y - blue, width: side, height: blue))
                context.setFillColor(red: 1.0, green: 0.963, blue: 0.816, alpha: 1)
                context.fill(CGRect(x: 0, y: y - blue - yellow, width: side, height: yellow))
            }
            context.restoreGState()

            let scale = side * (size <= 32 ? 0.76 : 0.72) / 359
            context.translateBy(x: side / 2 - 179.5 * scale, y: side / 2 + 48 * scale)
            context.scaleBy(x: scale, y: -1.2 * scale)
            context.setStrokeColor(gray: 0, alpha: 1)
            context.setLineWidth(size <= 32 ? max(14, 0.85 / scale) : 14)
            context.setLineCap(.round)
            context.setLineJoin(.round)

            let letters = CGMutablePath()
            func move(_ x: CGFloat, _ y: CGFloat) { letters.move(to: CGPoint(x: x, y: y)) }
            func line(_ x: CGFloat, _ y: CGFloat) { letters.addLine(to: CGPoint(x: x, y: y)) }
            func curve(_ x: CGFloat, _ y: CGFloat, _ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat) {
                letters.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: x1, y: y1),
                                 control2: CGPoint(x: x2, y: y2))
            }
            // P
            move(0, 72); line(0, -10); line(32, -10)
            curve(32, 35, 61, -10, 61, 35); line(0, 35)
            // a
            move(123, 36)
            curve(105, 24, 120, 27, 114, 24)
            curve(81, 52, 90, 24, 82, 38)
            curve(98, 72, 79, 64, 85, 72)
            curve(120, 54, 109, 72, 117, 64)
            curve(123, 36, 123, 47, 125, 40)
            letters.closeSubpath()
            move(125, 28); line(120, 72)
            curve(130, 70, 123, 73, 127, 73)
            // p
            move(158, 24); line(158, 108)
            move(158, 36); curve(206, 47, 176, 11, 206, 21)
            curve(158, 61, 206, 74, 175, 82)
            // e
            move(231, 48); line(280, 48)
            curve(256, 23, 280, 33, 271, 23)
            curve(231, 48, 241, 23, 230, 34)
            curve(257, 73, 231, 63, 241, 73)
            curve(279, 65, 266, 73, 273, 70)
            // r
            move(310, 72); line(310, 24)
            move(310, 42); curve(359, 24, 319, 20, 342, 19)

            context.addPath(letters)
            context.strokePath()
            let output = destination.appendingPathComponent("Paper-\(size).png")
            let writer = CGImageDestinationCreateWithURL(output as CFURL, UTType.png.identifier as CFString, 1, nil)!
            CGImageDestinationAddImage(writer, context.makeImage()!, nil)
            guard CGImageDestinationFinalize(writer) else { throw CocoaError(.fileWriteUnknown) }
        }
    }
}
