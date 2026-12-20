import AppKit
import PDFKit
import ImageIO
import UniformTypeIdentifiers

struct PDFRegionSnapshot: Codable {
    static let pasteboardType = NSPasteboard.PasteboardType("com.bodhipdf.region-image")
    let png: Data
    let pointSize: CGSize
    var dragAnchor: CGPoint? = nil
    var pageRotation: Int? = nil

    enum SizeSpace { case page, view }

    var cgImage: CGImage? {
        guard png.count <= 40_000_000,
              let source = CGImageSourceCreateWithData(png as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? NSNumber,
              let height = properties[kCGImagePropertyPixelHeight] as? NSNumber,
              width.doubleValue > 0, height.doubleValue > 0,
              width.doubleValue * height.doubleValue <= 20_000_000 else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    var isValid: Bool {
        pointSize.width.isFinite && pointSize.height.isFinite && pointSize.width > 0 && pointSize.height > 0 &&
        pointSize.width <= 50_000 && pointSize.height <= 50_000 && cgImage != nil
    }

    var image: NSImage? {
        cgImage.map { NSImage(cgImage: $0, size: pointSize) }
    }

    static func capture(_ selection: PDFRegionSelection, in view: PDFView) -> Self? {
        guard selection.page.document === view.document, let reference = selection.page.pageRef else { return nil }
        let rect = view.convert(selection.bounds, from: selection.page)
        guard rect.width.isFinite, rect.height.isFinite, rect.width > 0, rect.height > 0 else { return nil }
        let desiredResolution = max(view.window?.backingScaleFactor ?? 2, 2)
        let resolution = min(desiredResolution,
                             sqrt(8_000_000 / (rect.width * rect.height)),
                             8192 / max(rect.width, rect.height))
        let width = max(1, Int(ceil(rect.width * resolution)))
        let height = max(1, Int(ceil(rect.height * resolution)))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(NSColor.white.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: CGFloat(width) / rect.width, y: CGFloat(height) / rect.height)
        context.translateBy(x: -rect.minX, y: -rect.minY)
        let origin = view.convert(CGPoint.zero, from: selection.page)
        let right = view.convert(CGPoint(x: 1, y: 0), from: selection.page)
        let top = view.convert(CGPoint(x: 0, y: 1), from: selection.page)
        context.concatenate(CGAffineTransform(a: right.x - origin.x, b: right.y - origin.y,
            c: top.x - origin.x, d: top.y - origin.y, tx: origin.x, ty: origin.y))
        context.drawPDFPage(reference)
        // Render saved annotations directly, without the temporary lasso, handles or menus.
        for annotation in selection.page.annotations where annotation.shouldDisplay {
            annotation.draw(with: view.displayBox, in: context)
        }
        let swapped = selection.page.rotation % 180 != 0
        let pointSize = swapped ? CGSize(width: selection.bounds.height, height: selection.bounds.width)
                                : selection.bounds.size
        guard let image = context.makeImage(), let png = encodePNG(image, pointSize: pointSize) else { return nil }
        return Self(png: png, pointSize: pointSize)
    }

    static func encodePNG(_ image: CGImage, pointSize: CGSize) -> Data? {
        guard pointSize.width.isFinite, pointSize.height.isFinite, pointSize.width > 0, pointSize.height > 0 else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [
            kCGImagePropertyDPIWidth: CGFloat(image.width) / pointSize.width * 72,
            kCGImagePropertyDPIHeight: CGFloat(image.height) / pointSize.height * 72
        ] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    func pasteboardItem() -> NSPasteboardItem? {
        guard isValid, let data = try? JSONEncoder().encode(self) else { return nil }
        let item = NSPasteboardItem()
        item.setData(data, forType: Self.pasteboardType)
        item.setData(png, forType: .png)
        if let image, let tiff = image.tiffRepresentation { item.setData(tiff, forType: .tiff) }
        return item
    }

    @discardableResult func copy(to pasteboard: NSPasteboard = .general) -> Bool {
        var copy = self
        copy.dragAnchor = nil
        copy.pageRotation = nil
        guard let item = copy.pasteboardItem() else { return false }
        pasteboard.clearContents()
        return pasteboard.writeObjects([item])
    }

    static func read(from pasteboard: NSPasteboard) -> (snapshot: Self, sizeSpace: SizeSpace)? {
        if let data = pasteboard.data(forType: pasteboardType), data.count <= 60_000_000,
           let value = try? JSONDecoder().decode(Self.self, from: data), value.isValid { return (value, .page) }

        // A TIFF representation can preserve the logical size when the PNG on the same item has no scale metadata.
        let png = clipboardImageSource(on: pasteboard, type: .png)
        let tiff = png?.logicalSize == nil ? clipboardImageSource(on: pasteboard, type: .tiff) : nil
        for candidate in [png, tiff].compactMap({ $0 }) {
            let dimensions = candidate.pixels
            let size = candidate.logicalSize ?? (tiff?.pixels == dimensions ? tiff?.logicalSize : nil) ?? dimensions
            guard let image = CGImageSourceCreateImageAtIndex(candidate.source, 0, nil),
                  let pngData = encodePNG(image, pointSize: size) else { continue }
            let value = Self(png: pngData, pointSize: size)
            if value.isValid { return (value, .view) }
        }
        return nil
    }

    private static func clipboardImageSource(on pasteboard: NSPasteboard, type: NSPasteboard.PasteboardType)
        -> (source: CGImageSource, pixels: CGSize, logicalSize: CGSize?)? {
        guard let data = pasteboard.data(forType: type), data.count <= 40_000_000,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? NSNumber,
              let height = properties[kCGImagePropertyPixelHeight] as? NSNumber,
              width.doubleValue > 0, height.doubleValue > 0,
              width.doubleValue * height.doubleValue <= 20_000_000 else { return nil }
        let pixels = CGSize(width: width.doubleValue, height: height.doubleValue)
        func density(_ key: CFString) -> CGFloat? {
            guard let dpi = (properties[key] as? NSNumber)?.doubleValue, dpi.isFinite, dpi > 0 else { return nil }
            let scale = dpi / 72
            let integral = scale.rounded()
            return integral >= 1 && abs(scale - integral) < 0.001 ? integral : scale
        }
        let x = density(kCGImagePropertyDPIWidth)
        let y = density(kCGImagePropertyDPIHeight)
        let size = (x ?? y).map { CGSize(width: pixels.width / (x ?? $0), height: pixels.height / (y ?? $0)) }
        return (source, pixels, size)
    }
}

final class PaperImageAnnotation: PDFAnnotation, RebuildableAnnotation {
    private static let payloadKey = PDFAnnotationKey(rawValue: "/BodhiPDFImageV1")
    private var image: CGImage?
    private var imageRotation = 0

    init(snapshot: PDFRegionSnapshot, bounds: CGRect) {
        image = snapshot.cgImage
        imageRotation = ((snapshot.pageRotation ?? 0) % 360 + 360) % 360
        super.init(bounds: bounds, forType: .stamp, withProperties: nil)
        color = .clear
        let border = PDFBorder()
        border.lineWidth = 0
        self.border = border
        shouldDisplay = true
        shouldPrint = true
        setValue(UUID().uuidString, forAnnotationKey: .name)
        if let data = try? JSONEncoder().encode(snapshot) { setValue(data.base64EncodedString(), forAnnotationKey: Self.payloadKey) }
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        image = Self.readSnapshot(from: self)?.cgImage
        imageRotation = ((Self.readSnapshot(from: self)?.pageRotation ?? 0) % 360 + 360) % 360
    }

    func rebuilt() -> PDFAnnotation? {
        guard let snapshot = Self.readSnapshot(from: self) else { return nil }
        let new = PaperImageAnnotation(snapshot: snapshot, bounds: bounds)
        if let name = value(forAnnotationKey: .name) { new.setValue(name, forAnnotationKey: .name) }
        new.shouldDisplay = shouldDisplay
        new.shouldPrint = shouldPrint
        return new
    }

    override func draw(with box: PDFDisplayBox, in context: CGContext) {
        guard let image else { return }
        context.saveGState()
        context.interpolationQuality = .high
        context.translateBy(x: bounds.midX, y: bounds.midY)
        context.rotate(by: CGFloat(imageRotation) * .pi / 180)
        let swapped = abs(imageRotation % 180) == 90
        let size = swapped ? CGSize(width: bounds.height, height: bounds.width) : bounds.size
        context.draw(image, in: CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height))
        context.restoreGState()
    }

    static func readSnapshot(from annotation: PDFAnnotation) -> PDFRegionSnapshot? {
        guard let string = annotation.value(forAnnotationKey: payloadKey) as? String, string.utf8.count <= 60_000_000,
              let data = Data(base64Encoded: string), let snapshot = try? JSONDecoder().decode(PDFRegionSnapshot.self, from: data),
              snapshot.isValid else { return nil }
        return snapshot
    }

    static func restoreAnnotations(in document: PDFDocument) {
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            for annotation in page.annotations where !(annotation is PaperImageAnnotation) && annotation.type == "Stamp" {
                guard let snapshot = readSnapshot(from: annotation) else { continue }
                let replacement = PaperImageAnnotation(snapshot: snapshot, bounds: annotation.bounds)
                if let name = annotation.value(forAnnotationKey: .name) { replacement.setValue(name, forAnnotationKey: .name) }
                page.removeAnnotation(annotation)
                page.addAnnotation(replacement)
            }
        }
    }
}
