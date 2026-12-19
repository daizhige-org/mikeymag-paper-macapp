import AppKit
import PDFKit

// Fixtures/sample.djvu: a black and white page with text and links, a page with coloured text,
// and a photo turned by 90 degrees.
@main
struct DjVuRegression {
    static func main() async throws {
        let sample = URL(fileURLWithPath: "Tests/Fixtures/sample.djvu")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Paper-djvu-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let seen = Percentages()
        let result = try await DjVuDocument.convert(sample) { seen.add($0) }
        precondition(result.pageCount == 3 && result.failedPageCount == 0)
        precondition(seen.values == seen.values.sorted() && seen.values.last == 100, "progress \(seen.values)")
        let document = PDFDocument(data: result.pdf)!
        precondition(document.pageCount == 3)

        // Text layer, search and links
        let first = document.page(at: 0)!
        precondition(first.string!.contains("Hello DjVu"), "text \(first.string!)")
        let hit = document.findString("漢字", withOptions: []).first!
        let box = hit.bounds(for: first), scale = 72.0 / 100
        precondition(box.midX > 60 * scale && box.midX < 180 * scale && box.midY > 400 * scale && box.midY < 480 * scale, "box \(box)")
        let links = first.annotations.filter { $0.type == "Link" }
        precondition(links.count == 2)
        precondition(links.contains { $0.url?.absoluteString == "https://example.com/" })
        precondition(links.contains { $0.destination?.page === document.page(at: 2) })

        // Outline
        let outline = document.outlineRoot!
        precondition(outline.numberOfChildren == 2 && outline.child(at: 0)!.label == "First")
        precondition(outline.child(at: 0)!.child(at: 0)!.destination?.page === document.page(at: 1))

        // Pixels: ink, palette colours, and the direction of the rotation
        precondition(colors(first).black > 500)
        let second = colors(document.page(at: 1)!)
        precondition(second.red > 500 && second.blue > 500 && second.black < 50, "\(second)")
        let photo = document.page(at: 2)!
        precondition(photo.rotation == 270, "rotation \(photo.rotation)")
        let image = render(photo)
        precondition(image.pixelsHigh > image.pixelsWide)
        let top = image.colorAt(x: image.pixelsWide / 2, y: image.pixelsHigh / 5)!
        let bottom = image.colorAt(x: image.pixelsWide / 2, y: image.pixelsHigh * 4 / 5)!
        precondition(top.redComponent > 0.9 && bottom.redComponent < 0.3 && bottom.greenComponent > 0.4, "\(top) \(bottom)")

        // Annotations survive saving as a PDF, and the DjVu file does not change
        let before = try Data(contentsOf: sample)
        let note = PDFAnnotation(bounds: CGRect(x: 20, y: 20, width: 50, height: 20), forType: .square, withProperties: nil)
        first.addAnnotation(note)
        let saved = root.appendingPathComponent("saved.pdf")
        try PDFDocumentStore.write(document, to: saved)
        let reopened = PDFDocument(url: saved)!
        precondition(reopened.pageCount == 3 && reopened.page(at: 0)!.annotations.contains { $0.type == "Square" })
        precondition(reopened.page(at: 0)!.string!.contains("Hello DjVu"))
        let after = try Data(contentsOf: sample)
        precondition(after == before)

        // A cut file keeps its page count and says how many pages are bad
        let cut = root.appendingPathComponent("cut.djvu")
        let pages = offsets(of: "FORM", in: before)
        try before.prefix(pages[2] + 2).write(to: cut)
        let partial = try await DjVuDocument.convert(cut) { _ in }
        precondition(partial.pageCount == 3 && partial.failedPageCount >= 2, "\(partial.failedPageCount)")
        precondition(PDFDocument(data: partial.pdf)!.pageCount == 3)

        // Files that cannot be opened
        let junk = root.appendingPathComponent("junk.djvu")
        try Data("not a book, just some text".utf8).write(to: junk)
        await expect(.unreadable, junk)
        await expect(.unreadable, root.appendingPathComponent("missing.djvu"))
        var directory = before
        let flag = offsets(of: "DIRM", in: before)[0] + 8
        directory[flag] &= 0x7f // "split into several files"
        let indirect = root.appendingPathComponent("indirect.djvu")
        try directory.write(to: indirect)
        await expect(.needsOtherFiles, indirect)

        // Cancelling
        let task = Task { try await DjVuDocument.convert(sample) { _ in } }
        task.cancel()
        do { _ = try await task.value; preconditionFailure("cancelled conversion returned a document") } catch is CancellationError {}

        precondition(DjVuDocument.matches(URL(fileURLWithPath: "/a/B.DJV")) && !DjVuDocument.matches(saved))
        print("PASS DjVu conversion, text, links, outline, colours, rotation, saving, damaged files and cancelling")
    }

    static func expect(_ expected: DjVuDocument.ConversionError, _ url: URL) async {
        do { _ = try await DjVuDocument.convert(url) { _ in }; preconditionFailure("opened \(url.lastPathComponent)") } catch {
            precondition(error as? DjVuDocument.ConversionError == expected, "\(url.lastPathComponent): \(error)")
        }
    }

    static func offsets(of tag: String, in data: Data) -> [Int] {
        var found: [Int] = [], start = data.startIndex
        while let range = data.range(of: Data(tag.utf8), in: start..<data.endIndex) { found.append(range.lowerBound); start = range.upperBound }
        return found
    }

    static func render(_ page: PDFPage) -> NSBitmapImageRep {
        let box = page.bounds(for: .mediaBox), turned = page.rotation % 180 != 0
        let size = turned ? CGSize(width: box.height, height: box.width) : box.size
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width.rounded()), pixelsHigh: Int(size.height.rounded()),
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let context = NSGraphicsContext(bitmapImageRep: image)!.cgContext
        context.setFillColor(.white)
        context.fill(CGRect(x: 0, y: 0, width: image.pixelsWide, height: image.pixelsHigh))
        page.draw(with: .mediaBox, to: context)
        return image
    }

    static func colors(_ page: PDFPage) -> (black: Int, red: Int, blue: Int) {
        let image = render(page)
        var black = 0, red = 0, blue = 0
        for y in 0..<image.pixelsHigh { for x in 0..<image.pixelsWide {
            let c = image.colorAt(x: x, y: y)!
            switch (c.redComponent > 0.6, c.greenComponent < 0.4, c.blueComponent > 0.6) {
            case (true, true, false): red += 1
            case (false, true, true): blue += 1
            case (false, true, false): black += 1
            default: break
            }
        } }
        return (black, red, blue)
    }
}

nonisolated final class Percentages: @unchecked Sendable {
    private let lock = NSLock()
    private var list: [Int] = []
    var values: [Int] { lock.withLock { list } }
    func add(_ value: Int) { lock.withLock { list.append(value) } }
}
