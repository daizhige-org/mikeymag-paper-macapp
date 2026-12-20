import PDFKit

/// An annotation class with its own content, which the standard PDF properties do not cover.
protocol RebuildableAnnotation: PDFAnnotation {
    func rebuilt() -> PDFAnnotation?
}

/// Repeats what the reader did in one version of a book in another version with the same pages.
/// Links belong to the book and exist in both versions.
///
/// PDFKit ties an annotation to the first document it is added to. In any other document it is drawn,
/// but silently left out when that document is saved. So every annotation is made anew.
final class PDFDocumentHandover {
    let next: PDFDocument
    private var pages: [ObjectIdentifier: PDFPage] = [:]
    /// Keeps the old annotations too, so that their identifiers stay valid.
    private var annotations: [ObjectIdentifier: (old: PDFAnnotation, new: PDFAnnotation)] = [:]

    init(from document: PDFDocument, to next: PDFDocument) {
        self.next = next
        for index in 0..<min(document.pageCount, next.pageCount) {
            guard let old = document.page(at: index), let new = next.page(at: index) else { continue }
            pages[ObjectIdentifier(old)] = new
            for annotation in old.annotations where annotation.type != "Link" {
                new.addAnnotation(self.annotation(for: annotation))
            }
        }
    }

    func page(for old: PDFPage) -> PDFPage { pages[ObjectIdentifier(old)] ?? old }

    /// Also works for annotations that are on no page now but can come back with undo.
    func annotation<T: PDFAnnotation>(for old: T) -> T {
        if let known = annotations[ObjectIdentifier(old)]?.new as? T { return known }
        guard let new = ((old as? RebuildableAnnotation)?.rebuilt() ?? Self.rebuilt(old)) as? T else { return old }
        annotations[ObjectIdentifier(old)] = (old, new)
        return new
    }

    func selection(for old: PDFSelection) -> PDFSelection {
        let selection = PDFSelection(document: next)
        for page in old.pages {
            for index in 0..<old.numberOfTextRanges(on: page) {
                if let part = self.page(for: page).selection(for: old.range(at: index, on: page)) { selection.add(part) }
            }
        }
        return selection
    }

    private static func rebuilt(_ old: PDFAnnotation) -> PDFAnnotation {
        var values = old.annotationKeyValues
        // These refer to objects of the old document.
        for key in ["/P", "/Popup", "/Parent"] { values[key] = nil }
        let new = PDFAnnotation(bounds: old.bounds, forType: PDFAnnotationSubtype(rawValue: "/" + (old.type ?? "")),
                                withProperties: values)
        new.shouldDisplay = old.shouldDisplay
        new.shouldPrint = old.shouldPrint
        return new
    }
}
