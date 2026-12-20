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

        let (book, result) = try await DjVuDocument.open(sample, at: 1)
        precondition(book.pageCount == 3 && result.isFinal && result.failedPageCount == 0)
        precondition(book.isComplete && book.percent == 100 && (1...3).allSatisfy(result.shows))
        let again = await book.makeVersion()
        precondition(again == nil, "the final version was made twice")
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

        try await openInSteps(sample)

        // A cut file keeps its page count and says how many pages are bad
        let cut = root.appendingPathComponent("cut.djvu")
        let pages = offsets(of: "FORM", in: before)
        try before.prefix(pages[2] + 2).write(to: cut)
        let (_, partial) = try await DjVuDocument.open(cut, at: 1)
        precondition(partial.isFinal && partial.failedPageCount >= 2, "\(partial.failedPageCount)")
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
        let task = Task { try await DjVuDocument.open(sample, at: 1) }
        task.cancel()
        do { _ = try await task.value; preconditionFailure("cancelled conversion returned a document") } catch is CancellationError {}

        precondition(DjVuDocument.matches(URL(fileURLWithPath: "/a/B.DJV")) && !DjVuDocument.matches(saved))
        print("PASS DjVu conversion, text, links, outline, colours, rotation, saving, damaged files, cancelling and opening in steps")
    }

    /// A long book opens with the page being read; the rest follows without losing what was done meanwhile.
    static func openInSteps(_ sample: URL) async throws {
        let (book, first) = try await DjVuDocument.open(sample, at: 2, step: 1, patience: .zero)
        precondition(book.pageCount == 3 && !first.isFinal && !book.isComplete)
        precondition(first.shows(2) && !first.shows(1) && !first.shows(3), "the page being read comes first")
        let early = PDFDocument(data: first.pdf)!
        precondition(early.pageCount == 3)

        // Everything but the pictures is there from the start
        precondition(early.page(at: 0)!.string!.contains("Hello DjVu") && early.page(at: 2)!.rotation == 270)
        precondition(early.outlineRoot?.numberOfChildren == 2)
        precondition(colors(early.page(at: 0)!).black == 0 && colors(early.page(at: 1)!).red > 500)

        // Jumping elsewhere
        book.setFocus(3)
        await book.convert(pages: 1, urgently: false)
        precondition(book.isConverted(3) && !book.isConverted(1) && !book.isComplete)

        // A version can be written while pages are being converted
        async let rest: Void = book.convert(pages: .max, urgently: true)
        let middle = await book.makeVersion()
        await rest
        precondition(middle?.shows(3) == true)
        var last = middle!
        if !last.isFinal { last = (await book.makeVersion())! }
        precondition(last.isFinal && last.failedPageCount == 0 && (1...3).allSatisfy(last.shows))
        let final = PDFDocument(data: last.pdf)!
        for index in 0..<3 {
            let a = early.page(at: index)!, b = final.page(at: index)!
            precondition(a.string == b.string && a.bounds(for: .mediaBox) == b.bounds(for: .mediaBox) && a.rotation == b.rotation)
            precondition(a.annotations.map(\.bounds) == b.annotations.map(\.bounds))
        }
        precondition(colors(final.page(at: 0)!).black > 500)

        // What the reader did is repeated and can be saved; links are not doubled
        let page = early.page(at: 0)!, links = page.annotations.count
        let note = PDFAnnotation(bounds: CGRect(x: 20, y: 20, width: 50, height: 20), forType: .square, withProperties: nil)
        page.addAnnotation(note)
        let selection = early.findString("漢字", withOptions: [])[0]
        let handover = PDFDocumentHandover(from: early, to: final)
        let moved = final.page(at: 0)!
        precondition(moved.annotations.count == links + 1 && handover.annotation(for: note).page === moved && handover.page(for: page) === moved)
        let saved = PDFDocument(data: final.dataRepresentation()!)!
        precondition(saved.page(at: 0)!.annotations.map(\.type).filter { $0 == "Square" }.count == 1, "the annotation was not saved")
        let found = handover.selection(for: selection)
        precondition(found.string == "漢字" && found.pages.first === moved)

        // Closing a tab
        let (closed, _) = try await DjVuDocument.open(sample, at: 1, step: 1, patience: .zero)
        closed.stop()
        await closed.convert(pages: .max, urgently: true)
        precondition(!closed.isComplete)
    }

    static func expect(_ expected: DjVuDocument.ConversionError, _ url: URL) async {
        do { _ = try await DjVuDocument.open(url, at: 1); preconditionFailure("opened \(url.lastPathComponent)") } catch {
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
