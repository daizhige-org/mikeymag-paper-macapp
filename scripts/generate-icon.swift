// Draws the app icon: an open book with a red seal, on the cover of a thread-bound one.
// Usage: swift scripts/generate-icon.swift Paper/Assets.xcassets/AppIcon.appiconset
import AppKit
import ImageIO
import UniformTypeIdentifiers

let space = CGColorSpace(name: CGColorSpace.sRGB)!
func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

/// Reads an SVG path that only has absolute M, L, C, Q and Z commands.
func path(_ svg: String) -> CGPath {
    let path = CGMutablePath()
    let scanner = Scanner(string: svg)
    func next() -> CGPoint { CGPoint(x: scanner.scanDouble()!, y: scanner.scanDouble()!) }
    while let command = scanner.scanCharacter() {
        switch command {
        case "M": path.move(to: next())
        case "L": path.addLine(to: next())
        case "C": let first = next(), second = next(); path.addCurve(to: next(), control1: first, control2: second)
        case "Q": let control = next(); path.addQuadCurve(to: next(), control: control)
        case "Z": path.closeSubpath()
        default: fatalError("unsupported path command \(command)")
        }
    }
    return path
}

func icon(_ size: Int) -> CGImage {
    let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    // Coordinates are on a 1024 grid with the origin at the top left.
    let scale = CGFloat(size) / 1024
    context.translateBy(x: 0, y: CGFloat(size))
    context.scaleBy(x: scale, y: -scale)
    let isSmall = size <= 32 // fewer and thicker details

    let cover = CGRect(x: 100, y: 100, width: 824, height: 824)
    let coverPath = CGPath(roundedRect: cover, cornerWidth: 185, cornerHeight: 185, transform: nil)
    context.saveGState()
    if !isSmall { context.setShadow(offset: CGSize(width: 0, height: -10 * scale), blur: 22 * scale, color: color(0x000000, 0.3)) }
    context.setFillColor(color(0x24476B))
    context.addPath(coverPath)
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(coverPath)
    context.clip()
    let gradient = CGGradient(colorsSpace: space, colors: [color(0x3A78B8), color(0x17365C)] as CFArray, locations: nil)!
    context.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 924), options: [])

    // The thread runs down beside the spine and around it at each hole.
    context.setStrokeColor(color(0xF3EAD3))
    context.setLineWidth(15)
    if !isSmall {
        let threadX: CGFloat = 838
        context.move(to: CGPoint(x: threadX, y: 100))
        context.addLine(to: CGPoint(x: threadX, y: 924))
        for y in [226, 417, 607, 798] as [CGFloat] {
            context.move(to: CGPoint(x: threadX, y: y))
            context.addLine(to: CGPoint(x: 924, y: y))
        }
        context.strokePath()
    }
    context.restoreGState()

    // The open book has its own coordinates: x from 163 to 1087, y from 197 to 985.
    let bookScale: CGFloat = isSmall ? 0.80 : 0.69
    context.translateBy(x: (isSmall ? 512 : 478) - 625 * bookScale, y: 512 - 590 * bookScale)
    context.scaleBy(x: bookScale, y: bookScale)

    func shape(_ svg: String, _ top: Int, _ bottom: Int, from: CGPoint, to: CGPoint, shadow: CGFloat = 0) {
        let outline = path(svg)
        if shadow > 0, !isSmall {
            context.saveGState()
            context.setShadow(offset: CGSize(width: 0, height: -shadow / 3 * scale), blur: shadow * scale, color: color(0x0A1B30, 0.45))
            context.setFillColor(color(bottom))
            context.addPath(outline)
            context.fillPath()
            context.restoreGState()
        }
        context.saveGState()
        context.addPath(outline)
        context.clip()
        let gradient = CGGradient(colorsSpace: space, colors: [color(top), color(bottom)] as CFArray, locations: nil)!
        context.drawLinearGradient(gradient, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        context.restoreGState()
    }
    func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

    // Boards, then the pages from back to front.
    shape("M165 935 L168 955 Q172 974 192 971 C310 935 430 938 482 966 Q505 978 530 966 C680 925 880 935 1055 984 Q1080 988 1083 965 L1085 930 C900 860 650 850 500 900 C420 860 290 860 165 935 Z",
          0x14304F, 0x0C2038, from: point(0, 930), to: point(0, 985), shadow: 40)
    shape("M502 333 C640 300 850 330 1043 300 Q1064 297 1065 318 L1087 938 Q1087 960 1066 955 C900 895 650 880 503 945 Z",
          0xF1E8D2, 0xB9AF9B, from: point(1060, 300), to: point(620, 930), shadow: 14)
    shape("M502 333 C620 280 800 290 973 249 Q994 245 996 266 L1025 858 Q1026 880 1004 878 C850 868 640 862 503 945 Z",
          0xF8F0DD, 0xA9A08F, from: point(1000, 300), to: point(600, 900), shadow: 14)
    shape("M502 333 C570 250 700 240 893 200 Q913 197 915 218 L960 803 Q961 825 940 826 L820 831 C720 828 640 720 505 682 Z",
          0xE6DCC5, 0xFFFBF0, from: point(502, 500), to: point(660, 520), shadow: 14)
    shape("M225 318 C320 285 430 295 502 333 L497 945 C420 900 290 890 163 948 L205 340 Q206 324 225 318 Z",
          0xFFFBF0, 0xE2D7BF, from: point(330, 400), to: point(505, 640))
    // The turned corner of the front page.
    shape("M505 682 C640 720 720 828 820 831 C740 815 690 779 635 779 C560 779 500 860 497 942 Z",
          0xFFFDF6, 0xD9CEB8, from: point(540, 700), to: point(640, 800), shadow: 14)

    shape("M220 430 L400 418 C540 405 612 450 612 535 C612 630 545 680 440 675 L390 676 L390 656 C460 655 497 610 497 545 " +
          "C497 480 470 457 410 458 C385 459 381 465 380 490 L357 800 C355 840 365 852 425 855 L424 872 L188 880 L188 863 " +
          "C235 860 248 848 251 810 L277 500 C279 460 265 450 221 447 Z",
          0x24476B, 0x122843, from: point(0, 420), to: point(0, 880))

    // Lettering and seal follow the slope of the front page.
    context.concatenate(CGAffineTransform(a: 1, b: -0.13, c: 0.07, d: 1, tx: 0, ty: 0))
    if size >= 128 {
        for (text, y) in [("PDF", 497), ("DjVu", 618)] as [(String, CGFloat)] {
            let font = CTFontCreateWithName("HelveticaNeue-Bold" as CFString, 100, nil)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                .font: font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): color(0x2C4C6E)]))
            context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
            context.textPosition = CGPoint(x: 632, y: y)
            CTLineDraw(line, context)
        }
    }
    let seal = size >= 128 ? CGRect(x: 712, y: 680, width: 100, height: 100)
        : isSmall ? CGRect(x: 655, y: 440, width: 200, height: 200) : CGRect(x: 680, y: 480, width: 150, height: 150)
    context.setFillColor(color(0xC8372D))
    context.addPath(CGPath(roundedRect: seal, cornerWidth: 14, cornerHeight: 14, transform: nil))
    context.fillPath()
    return context.makeImage()!
}

guard CommandLine.arguments.count == 2 else { fatalError("usage: generate-icon.swift OUTPUT_FOLDER") }
let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
for size in [16, 32, 64, 128, 256, 512, 1024] {
    let file = folder.appendingPathComponent("Paper-\(size).png")
    let writer = CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(writer, icon(size), nil)
    guard CGImageDestinationFinalize(writer) else { fatalError("cannot write \(file.path)") }
}
