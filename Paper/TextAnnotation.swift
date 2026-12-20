import AppKit
import CoreText
import PDFKit

protocol TextAnnotationRendering {
    func render(_ source: String, style: TextBoxStyle) -> NSAttributedString
}

struct LiteralTextAnnotationRenderer: TextAnnotationRendering {
    func render(_ source: String, style: TextBoxStyle) -> NSAttributedString {
        NSAttributedString(string: source, attributes: TextAnnotationLayout.attributes(for: style))
    }
}

final class TextAnnotationLayout {
    static let inset: CGFloat = 2
    private static let displayGutter: CGFloat = 6

    let storage: NSTextStorage
    let manager: NSLayoutManager
    let container: NSTextContainer
    let size: CGSize
    private struct DrawingLine {
        let text: CTLine
        let baseline: CGPoint
    }
    private let lines: [DrawingLine]
    private let formulas: [(rect: CGRect, value: MathTextAttachment)]

    init(text: NSAttributedString, maximumWidth: CGFloat, fontSize: CGFloat) {
        storage = NSTextStorage(attributedString: text)
        manager = NSLayoutManager()
        container = NSTextContainer(size: CGSize(
            width: max(maximumWidth - Self.inset * 2, 1),
            height: 1_000_000
        ))
        container.lineFragmentPadding = 0
        storage.addLayoutManager(manager)
        manager.addTextContainer(container)
        manager.ensureLayout(for: container)
        size = Self.measuredSize(manager: manager, container: container,
                                 maximumWidth: maximumWidth, fontSize: fontSize,
                                 usesFullWidth: Self.hasCenteredFormula(text))
        lines = Self.makeDrawingLines(storage: storage, manager: manager, container: container)
        formulas = Self.makeFormulaDrawings(storage: storage, manager: manager, container: container)
    }

    private static func makeFormulaDrawings(storage: NSTextStorage, manager: NSLayoutManager,
                                            container: NSTextContainer) -> [(rect: CGRect, value: MathTextAttachment)] {
        var formulaDrawings: [(rect: CGRect, value: MathTextAttachment)] = []
        storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            guard let formula = value as? MathTextAttachment else { return }
            for index in range.location..<NSMaxRange(range) {
                let glyphs = manager.glyphRange(forCharacterRange: NSRange(location: index, length: 1), actualCharacterRange: nil)
                let rect = manager.boundingRect(forGlyphRange: glyphs, in: container)
                formulaDrawings.append((rect, formula))
            }
        }
        return formulaDrawings
    }

    private static func makeDrawingLines(storage: NSTextStorage, manager: NSLayoutManager,
                                         container: NSTextContainer) -> [DrawingLine] {
        var lines: [DrawingLine] = []
        let glyphRange = manager.glyphRange(for: container)
        manager.enumerateLineFragments(forGlyphRange: glyphRange) { rect, _, _, range, _ in
            guard range.length > 0 else { return }
            let characters = manager.characterRange(forGlyphRange: range, actualGlyphRange: nil)
            let text = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: characters))
            let wholeLine = NSRange(location: 0, length: text.length)
            // CoreText consumes CGColor; keep NSColor in the editable/persisted text.
            text.enumerateAttribute(.foregroundColor, in: wholeLine) { color, range, _ in
                if let color = color as? NSColor { text.addAttribute(.foregroundColor, value: color.cgColor, range: range) }
            }
            text.enumerateAttribute(.attachment, in: wholeLine) { value, range, _ in
                guard let formula = value as? MathTextAttachment else { return }
                text.addAttribute(NSAttributedString.Key(kCTRunDelegateAttributeName as String),
                                  value: formula.coreTextDelegate(), range: range)
                text.addAttribute(.foregroundColor, value: NSColor.clear.cgColor, range: range)
            }
            let location = manager.location(forGlyphAt: range.location)
            let line = CTLineCreateWithAttributedString(text)
            lines.append(DrawingLine(text: line, baseline: CGPoint(
                x: inset + rect.minX + location.x, y: inset + rect.minY + location.y
            )))
        }
        return lines
    }

    func draw(in context: CGContext, topLeft: CGPoint) {
        context.textMatrix = .identity
        for line in lines {
            context.textPosition = CGPoint(x: topLeft.x + line.baseline.x, y: topLeft.y - line.baseline.y)
            CTLineDraw(line.text, context)
        }
        for item in formulas {
            item.value.drawForExport(in: context, rect: CGRect(
                x: topLeft.x + Self.inset + item.rect.minX,
                y: topLeft.y - Self.inset - item.rect.maxY,
                width: item.rect.width, height: item.rect.height
            ))
        }
    }

    static func measuredSize(manager: NSLayoutManager, container: NSTextContainer,
                             maximumWidth: CGFloat, fontSize: CGFloat, usesFullWidth: Bool = false) -> CGSize {
        let usedRect = manager.usedRect(for: container)
        let extraRect = manager.extraLineFragmentRect
        let font = NSFont.systemFont(ofSize: fontSize)
        let minimumHeight = ceil(manager.defaultLineHeight(for: font))
        return CGSize(
            width: usesFullWidth ? maximumWidth : min(maximumWidth, usedRect.maxX + Self.inset * 2),
            height: ceil(max(usedRect.maxY, extraRect.maxY, minimumHeight)) + Self.inset * 2 + 1
        )
    }

    private static func hasCenteredFormula(_ text: NSAttributedString) -> Bool {
        var centered = false
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, _, stop in
            if (attributes[.attachment] as? MathTextAttachment)?.display == true,
               (attributes[.paragraphStyle] as? NSParagraphStyle)?.alignment == .center {
                centered = true
                stop.pointee = true
            }
        }
        return centered
    }

    static func centerDisplayFormulas(in text: NSMutableAttributedString, fontSize: CGFloat,
                                      textWidth: CGFloat, availableWidth: CGFloat) -> CGFloat {
        let whole = NSRange(location: 0, length: text.length)
        var displays: [NSRange] = []
        var widest: CGFloat = 0
        text.enumerateAttribute(.attachment, in: whole) { value, range, _ in
            guard let formula = value as? MathTextAttachment, formula.display else { return }
            displays.append((text.string as NSString).paragraphRange(for: range))
            widest = max(widest, formula.size.width)
        }
        guard !displays.isEmpty else { return textWidth }
        let minimum = min(availableWidth, ceil(widest) + 2 * (inset + displayGutter))
        let trialWidth = max(minimum, textWidth)
        let measured = TextAnnotationLayout(text: text, maximumWidth: trialWidth, fontSize: fontSize).size.width
        let width = min(availableWidth, ceil(max(minimum, measured)))
        TextMarkup.restyleFormulas(in: text, maximumWidth: width - 2 * (inset + displayGutter),
                                   displayOnly: true)
        for range in displays {
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            text.addAttribute(.paragraphStyle, value: paragraph, range: range)
        }
        return width
    }

    static func attributes(for style: TextBoxStyle) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping
        return [
            .font: NSFont.systemFont(ofSize: style.fontSize),
            .foregroundColor: style.color,
            .paragraphStyle: paragraph
        ]
    }
}

struct TextAnnotationSnapshot {
    let text: NSAttributedString
    let bounds: CGRect
    let fontSize: CGFloat
    let layoutWidth: CGFloat
    let fill: TextAnnotationFill
    let sourceText: NSAttributedString?

    init(annotation: PDFAnnotation) {
        if let annotation = annotation as? PaperTextAnnotation {
            text = NSAttributedString(attributedString: annotation.attributedText)
            fontSize = annotation.textFontSize
            layoutWidth = annotation.layoutWidth
            fill = annotation.fill
            sourceText = annotation.sourceText
        } else if let payload = PaperTextAnnotation.readPayload(from: annotation) {
            text = payload.text
            fontSize = payload.fontSize
            layoutWidth = payload.layoutWidth
            fill = payload.fill
            sourceText = payload.source
        } else {
            fill = .transparent
            sourceText = nil
            fontSize = annotation.font?.pointSize ?? TextBoxStyle.defaultStyle.fontSize
            layoutWidth = max(annotation.bounds.width, 24)
            text = LiteralTextAnnotationRenderer().render(
                annotation.contents ?? "",
                style: TextBoxStyle(color: annotation.fontColor ?? .black, fontSize: fontSize)
            )
        }
        bounds = annotation.bounds
    }
}

final class PaperTextAnnotation: PDFAnnotation, RebuildableAnnotation {
    private static let payloadKey = PDFAnnotationKey(rawValue: "/BodhiPDFTextV1")
    private(set) var attributedText = NSAttributedString(string: "")
    private(set) var textFontSize: CGFloat = 12
    private(set) var layoutWidth: CGFloat = 24
    private(set) var fill: TextAnnotationFill = .transparent
    private(set) var sourceText: NSAttributedString?
    private(set) var contentRevision = UUID()
    private var textLayout: TextAnnotationLayout?

    init(text: NSAttributedString, topLeft: CGPoint, maximumWidth: CGFloat, fontSize: CGFloat,
         fill: TextAnnotationFill = .transparent, source: NSAttributedString? = nil) {
        super.init(bounds: .zero, forType: .freeText, withProperties: nil)
        color = .clear
        let border = PDFBorder()
        border.lineWidth = 0
        self.border = border
        alignment = .left
        setValue(UUID().uuidString, forAnnotationKey: .name)
        update(text: text, topLeft: topLeft, maximumWidth: maximumWidth, fontSize: fontSize, fill: fill, source: source)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        if let payload = Self.readPayload(from: self) {
            attributedText = payload.text
            textFontSize = payload.fontSize
            layoutWidth = payload.layoutWidth
            fill = payload.fill
            sourceText = payload.source
        }
    }

    func update(text: NSAttributedString, topLeft: CGPoint, maximumWidth: CGFloat, fontSize: CGFloat,
                fill: TextAnnotationFill? = nil, source: NSAttributedString? = nil) {
        if let fill { self.fill = fill }
        sourceText = source.map { NSAttributedString(attributedString: $0) }
        contentRevision = UUID()
        attributedText = NSAttributedString(attributedString: text)
        textFontSize = fontSize
        layoutWidth = max(maximumWidth, 12)
        let layout = TextAnnotationLayout(text: text, maximumWidth: layoutWidth, fontSize: fontSize)
        textLayout = layout
        bounds = CGRect(x: topLeft.x, y: topLeft.y - layout.size.height,
                        width: layout.size.width, height: layout.size.height)
        contents = sourceText?.string ?? TextMarkup.restoreSource(text).string
        font = NSFont.systemFont(ofSize: fontSize)
        fontColor = text.length > 0 ? text.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor ?? .black : .black
        shouldDisplay = true
        shouldPrint = true
        persistContent()
    }

    func restore(_ snapshot: TextAnnotationSnapshot) {
        update(text: snapshot.text,
               topLeft: CGPoint(x: snapshot.bounds.minX, y: snapshot.bounds.maxY),
               maximumWidth: snapshot.layoutWidth, fontSize: snapshot.fontSize, fill: snapshot.fill, source: snapshot.sourceText)
        bounds = snapshot.bounds
    }

    func rebuilt() -> PDFAnnotation? {
        let snapshot = TextAnnotationSnapshot(annotation: self)
        let new = PaperTextAnnotation(text: snapshot.text, topLeft: .zero, maximumWidth: snapshot.layoutWidth, fontSize: snapshot.fontSize)
        new.restore(snapshot)
        if let name = value(forAnnotationKey: .name) { new.setValue(name, forAnnotationKey: .name) }
        new.shouldDisplay = shouldDisplay
        new.shouldPrint = shouldPrint
        return new
    }

    override func draw(with box: PDFDisplayBox, in context: CGContext) {
        let layout = textLayout ?? TextAnnotationLayout(
            text: attributedText, maximumWidth: layoutWidth, fontSize: textFontSize
        )
        context.saveGState()
        if fill.clampedOpacity > 0 {
            context.setFillColor(fill.displayColor.cgColor)
            context.fill(bounds)
        }
        context.setShouldAntialias(true)
        context.setShouldSmoothFonts(true)
        context.setShouldSubpixelPositionFonts(true)
        context.setShouldSubpixelQuantizeFonts(false)
        layout.draw(in: context, topLeft: CGPoint(x: bounds.minX, y: bounds.maxY))
        context.restoreGState()
    }

    static func restoreAnnotations(in document: PDFDocument) {
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            for annotation in page.annotations {
                guard !(annotation is PaperTextAnnotation),
                      annotation.type == "FreeText",
                      let payload = readPayload(from: annotation) else { continue }
                let restored = PaperTextAnnotation(
                    text: payload.text,
                    topLeft: CGPoint(x: annotation.bounds.minX, y: annotation.bounds.maxY),
                    maximumWidth: payload.layoutWidth, fontSize: payload.fontSize, fill: payload.fill, source: payload.source
                )
                restored.bounds = annotation.bounds
                if let name = annotation.value(forAnnotationKey: .name) {
                    restored.setValue(name, forAnnotationKey: .name)
                }
                page.removeAnnotation(annotation)
                page.addAnnotation(restored)
            }
        }
    }

    private func persistContent() {
        guard let content = try? TextAnnotationContent(attributedText) else { return }
        let payload = Payload(version: 3, format: "richText", rtf: content.rtf,
                              fontSize: Double(textFontSize), layoutWidth: Double(layoutWidth),
                              formulas: content.formulas, styles: content.styles, fill: fill,
                              sourceRTF: sourceText.flatMap { try? TextAnnotationContent($0).rtf })
        if let data = try? JSONEncoder().encode(payload) {
            setValue(data.base64EncodedString(), forAnnotationKey: Self.payloadKey)
        }
    }

    static func readPayload(from annotation: PDFAnnotation) -> (text: NSAttributedString, fontSize: CGFloat, layoutWidth: CGFloat, fill: TextAnnotationFill, source: NSAttributedString?)? {
        guard let encoded = annotation.value(forAnnotationKey: payloadKey) as? String,
              encoded.utf8.count <= 64_000_000,
              let data = Data(base64Encoded: encoded),
              let payload = try? JSONDecoder().decode(Payload.self, from: data),
              (1...3).contains(payload.version),
              payload.fontSize.isFinite, payload.fontSize > 0, payload.fontSize <= 512,
              payload.layoutWidth.isFinite, payload.layoutWidth >= 12, payload.layoutWidth <= 100_000,
              let text = TextAnnotationContent.restore(rtf: payload.rtf, formulas: payload.formulas ?? [],
                                                      styles: payload.styles ?? [], fontSize: CGFloat(payload.fontSize),
                                                      maximumWidth: CGFloat(payload.layoutWidth) - TextAnnotationLayout.inset * 2)
        else { return nil }
        let source = payload.sourceRTF.flatMap { try? NSAttributedString(data: $0,
            options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil) }
        return (text, CGFloat(payload.fontSize), CGFloat(payload.layoutWidth), payload.fill ?? .transparent, source)
    }

    private struct Payload: Codable {
        let version: Int
        let format: String
        let rtf: Data
        let fontSize: Double
        let layoutWidth: Double
        let formulas: [TextAnnotationContent.FormulaRecord]?
        let styles: [TextAnnotationContent.StyleRecord]?
        let fill: TextAnnotationFill?
        let sourceRTF: Data?
    }
}

extension Notification.Name {
    static let paperFinishTextEditing = Notification.Name("Paper.FinishTextEditing")
    static let paperFormatTextAnnotation = Notification.Name("Paper.FormatTextAnnotation")
}

@MainActor
enum FinalTextRendering {
    private struct Pending {
        let document: ObjectIdentifier
        let revision: UUID
        let task: Task<Void, Never>
    }

    private static var work: [ObjectIdentifier: Pending] = [:]

    static func start(key: ObjectIdentifier, document: PDFDocument, operation: @escaping @MainActor () async -> Void) {
        work[key]?.task.cancel()
        let revision = UUID()
        let task = Task { @MainActor in
            await operation()
            if work[key]?.revision == revision { work[key] = nil }
        }
        work[key] = Pending(document: ObjectIdentifier(document), revision: revision, task: task)
    }

    static func isPending(for document: PDFDocument) -> Bool {
        work.values.contains { $0.document == ObjectIdentifier(document) }
    }

    static func wait(for document: PDFDocument) async {
        let key = ObjectIdentifier(document)
        while let next = work.values.first(where: { $0.document == key }) {
            await next.task.value
        }
    }
}
