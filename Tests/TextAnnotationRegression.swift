import AppKit
import PDFKit

@main
struct TextAnnotationRegression {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 900, height: 800),
                              styleMask: [.titled], backing: .buffered, defer: false)
        let view = TrackingPDFView(frame: CGRect(x: 0, y: 0, width: 900, height: 800))
        window.contentView = view
        let document = PDFDocument()
        let image = NSImage(size: CGSize(width: 612, height: 792), flipped: false) { rect in
            NSColor.white.setFill()
            rect.fill()
            return true
        }
        let page = PDFPage(image: image)!
        document.insert(page, at: 0)
        view.document = document
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.layoutDocumentView()
        view.layoutSubtreeIfNeeded()
        view.selectedAnnotationTool = .textBox
        view.textBoxStyle = .defaultStyle
        var modificationCount = 0
        view.onDocumentModified = { modificationCount += 1 }

        func mouse(_ point: CGPoint, clicks: Int = 2, flags: NSEvent.ModifierFlags = [], type: NSEvent.EventType = .leftMouseDown) -> NSEvent {
            let location = view.convert(view.convert(point, from: page), to: nil)
            return NSEvent.mouseEvent(with: type, location: location, modifierFlags: flags,
                                     timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                     context: nil, eventNumber: 1, clickCount: clicks, pressure: 1)!
        }
        func editor() -> NSTextView {
            guard let editor = window.firstResponder as? NSTextView else { fatalError("Missing editable text view") }
            return editor
        }
        func setText(_ text: String) {
            let current = editor()
            current.insertText(text, replacementRange: NSRange(location: 0, length: current.string.utf16.count))
        }
        func finish(at point: CGPoint = CGPoint(x: 500, y: 100)) { view.mouseDown(with: mouse(point)) }
        func undoAnnotation() {
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                                        timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                        characters: "z", charactersIgnoringModifiers: "z", isARepeat: false, keyCode: 6)!
            view.keyDown(with: event)
        }
        func annotate(_ point: CGPoint, text: String) -> PaperTextAnnotation {
            view.mouseDown(with: mouse(point))
            setText(text)
            finish()
            return page.annotations.last as! PaperTextAnnotation
        }
        func rgb(_ color: NSColor) -> NSColor { color.usingColorSpace(.deviceRGB)! }
        func close(_ first: CGFloat, _ second: CGFloat) -> Bool { abs(first - second) < 0.01 }
        func caretAnchor(in editor: NSTextView, view: PDFView, page: PDFPage) -> CGPoint {
            let font = editor.typingAttributes[.font] as! NSFont
            let lineHeight = editor.layoutManager!.defaultLineHeight(for: font)
            let inset = editor.textContainerOrigin
            let caret = CGPoint(x: inset.x, y: inset.y + lineHeight / 2)
            return view.convert(editor.convert(caret, to: view), to: page)
        }

        let click = CGPoint(x: 90, y: 650)
        view.mouseDown(with: mouse(CGPoint(x: 90, y: 650), clicks: 1))
        precondition(!(window.firstResponder is NSTextView), "Single click must not create text")
        view.mouseDown(with: mouse(click))
        let caret = caretAnchor(in: editor(), view: view, page: page)
        precondition(close(caret.x, click.x) && close(caret.y, click.y), "The new caret must be centered on the double click")
        let initialOrigin = view.convert(editor().convert(CGPoint.zero, to: view), to: page)
        setText("Alpha beta\nSecond line\n中文测试：换行与局部颜色。")
        let textEditor = editor()
        precondition(rgb(textEditor.textStorage!.attribute(.foregroundColor, at: 0, effectiveRange: nil) as! NSColor).redComponent == 0, "Default text must be black")
        let host = textEditor.superview!
        let beforeHostHeight = host.bounds.height
        let beforeSelection = NSRange(location: 6, length: 4)
        textEditor.setSelectedRange(beforeSelection)
        view.applyTextFormatting(.color(.systemRed))
        let storage = textEditor.textStorage!
        let firstColor = rgb(storage.attribute(.foregroundColor, at: 0, effectiveRange: nil) as! NSColor)
        let selectedColor = rgb(storage.attribute(.foregroundColor, at: 6, effectiveRange: nil) as! NSColor)
        precondition(firstColor.redComponent == 0 && selectedColor.redComponent > 0.9, "Color must apply only to selected characters")
        view.applyTextFormatting(.changeFontSize(1))
        storage.enumerateAttribute(.font, in: NSRange(location: 0, length: storage.length)) { value, _, _ in
            precondition((value as! NSFont).pointSize == 13, "Font step must apply to the entire paragraph")
        }
        precondition(host.bounds.height > beforeHostHeight, "Editor must expand after font size changes")
        let fontBeforeZoom = (storage.attribute(.font, at: 0, effectiveRange: nil) as! NSFont).pointSize
        view.scaleFactor *= 1.25
        view.layoutSubtreeIfNeeded()
        precondition((storage.attribute(.font, at: 0, effectiveRange: nil) as! NSFont).pointSize == fontBeforeZoom, "Zoom must not change stored font size")
        let actualAnchor = view.convert(textEditor.convert(CGPoint.zero, to: view), to: page)
        precondition(close(actualAnchor.x, initialOrigin.x) && close(actualAnchor.y, initialOrigin.y), "The editor must stay on the same PDF point after zoom")
        // Zooming moved part of the editor out of the reader, where it must not take clicks from other controls.
        let editorFrame = textEditor.convert(textEditor.bounds, to: view)
        let visibleFrame = editorFrame.intersection(view.bounds)
        precondition(!visibleFrame.isEmpty && editorFrame.maxY > view.bounds.maxY)
        let hiddenPoint = CGPoint(x: editorFrame.midX, y: editorFrame.maxY - 1)
        precondition(view.hitTest(view.convert(hiddenPoint, to: view.superview)) == nil, "Text outside the reader must not take clicks")
        let hitPoint = CGPoint(x: visibleFrame.midX, y: visibleFrame.midY)
        precondition(view.hitTest(view.convert(hitPoint, to: view.superview)) === textEditor, "Mouse clicks inside active text must reach the editor")
        finish()
        let annotation = page.annotations.last as! PaperTextAnnotation
        precondition(annotation.contents == "Alpha beta\nSecond line\n中文测试：换行与局部颜色。")
        precondition(close(annotation.bounds.minX, initialOrigin.x) && close(annotation.bounds.maxY, initialOrigin.y), "Finalizing must preserve the editor origin")
        precondition(annotation.bounds.width < 350, "Text bounds must not occupy the full page width")
        precondition(modificationCount > 0, "Typing must mark the PDF modified")

        let data = document.dataRepresentation()!
        let reopened = PDFDocument(data: data)!
        let saved = reopened.page(at: 0)!.annotations.first!
        let payload = PaperTextAnnotation.readPayload(from: saved)!
        let savedFirst = rgb(payload.text.attribute(.foregroundColor, at: 0, effectiveRange: nil) as! NSColor)
        let savedRed = rgb(payload.text.attribute(.foregroundColor, at: 6, effectiveRange: nil) as! NSColor)
        precondition(savedFirst.redComponent < 0.01 && savedRed.redComponent > 0.9, "Partial colors must survive save/reopen")
        precondition(payload.text.string == annotation.contents && payload.fontSize == 13)
        precondition(saved.hasAppearanceStream, "Saved text must have a portable PDF appearance")
        let thumbnail = reopened.page(at: 0)!.thumbnail(of: CGSize(width: 612, height: 792), for: .cropBox)
        let bitmap = NSBitmapImageRep(data: thumbnail.tiffRepresentation!)!
        try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "/tmp/Paper-text-regression.png"))
        PaperTextAnnotation.restoreAnnotations(in: reopened)
        precondition(reopened.page(at: 0)!.annotations.first is PaperTextAnnotation, "Saved rich text must remain editable")
        try data.write(to: URL(fileURLWithPath: "/tmp/Paper-text-regression.pdf"))

        let nearby = CGPoint(x: annotation.bounds.minX, y: annotation.bounds.minY - 2)
        let second = annotate(nearby, text: "A neighboring paragraph")
        precondition(page.annotations.count == 2, "New text immediately below a paragraph must be allowed")
        undoAnnotation()
        precondition(page.annotations.count == 1, "Undo must remove the newly created paragraph")
        precondition(!page.annotations.contains(where: { $0 === second }))

        let midpoint = CGPoint(x: annotation.bounds.midX, y: annotation.bounds.midY)
        view.mouseDown(with: mouse(midpoint))
        let edit = editor()
        precondition(edit.string == annotation.contents)
        setText("Changed content")
        finish()
        precondition(annotation.contents == "Changed content")
        undoAnnotation()
        precondition(annotation.contents == payload.text.string, "Undo after editing must restore the previous paragraph")

        view.mouseDown(with: mouse(midpoint))
        let allEditor = editor()
        allEditor.setSelectedRange(NSRange(location: 0, length: 0))
        view.applyTextFormatting(.color(.systemBlue))
        allEditor.textStorage!.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: allEditor.string.utf16.count)) { value, _, _ in
            precondition(rgb(value as! NSColor).blueComponent > 0.9, "Without a selection color must apply to the whole paragraph")
        }
        finish()
        undoAnnotation()
        let restoredRed = rgb(annotation.attributedText.attribute(.foregroundColor, at: 6, effectiveRange: nil) as! NSColor)
        precondition(restoredRed.redComponent > 0.9, "Undo must restore previous partial formatting")

        let oldBounds = annotation.bounds
        view.mouseDown(with: mouse(midpoint, clicks: 1, flags: .command))
        view.mouseDragged(with: mouse(CGPoint(x: midpoint.x + 30, y: midpoint.y - 20), clicks: 1, flags: .command, type: .leftMouseDragged))
        view.mouseUp(with: mouse(CGPoint(x: midpoint.x + 30, y: midpoint.y - 20), clicks: 1, type: .leftMouseUp))
        precondition(close(annotation.bounds.minX, oldBounds.minX + 30) && close(annotation.bounds.minY, oldBounds.minY - 20), "Command drag must move the entire paragraph")
        precondition(!(window.firstResponder is NSTextView), "Command drag must not enter editing")
        precondition(annotation.contents == payload.text.string)
        undoAnnotation()
        precondition(annotation.bounds == oldBounds, "Undo must restore the previous position")

        view.mouseDown(with: mouse(midpoint))
        setText("")
        finish()
        precondition(page.annotations.isEmpty, "Deleting all characters must remove the paragraph")
        undoAnnotation()
        precondition(page.annotations.first === annotation, "Deleted text must be recoverable by undo")

        view.mouseDown(with: mouse(midpoint))
        setText("Saved during editing")
        NotificationCenter.default.post(name: .paperFinishTextEditing, object: document)
        precondition(annotation.contents == "Saved during editing", "Saving must finalize active text")
        precondition(!(window.firstResponder is NSTextView))
        undoAnnotation()
        precondition(annotation.contents == payload.text.string)

        view.selectedAnnotationTool = .eraser
        view.eraserStyle = EraserStyle(diameter: 6, mode: .partial)
        view.mouseDown(with: mouse(midpoint, clicks: 1))
        view.mouseUp(with: mouse(midpoint, clicks: 1, type: .leftMouseUp))
        precondition(page.annotations.isEmpty, "The eraser must remove the entire text paragraph")
        undoAnnotation()
        precondition(page.annotations.count == 1)

        let wrapped = TextAnnotationLayout(
            text: LiteralTextAnnotationRenderer().render(String(repeating: "Text wrapping 中文换行 ", count: 10), style: .defaultStyle),
            maximumWidth: 120, fontSize: 12
        )
        precondition(wrapped.size.width <= 120 && wrapped.size.height > 50, "Long text must wrap within the available page width")
        view.selectedAnnotationTool = .textBox
        view.mouseDown(with: mouse(CGPoint(x: 350, y: 550)))
        setText("Literal \\[K_{i=1}\\] stays unchanged")
        let literalEditor = editor()
        let controlEvent = NSEvent.keyEvent(with: .flagsChanged, location: .zero, modifierFlags: .control,
                                          timestamp: 1, windowNumber: window.windowNumber, context: nil,
                                          characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 59)!
        literalEditor.flagsChanged(with: controlEvent)
        literalEditor.flagsChanged(with: controlEvent)
        precondition(literalEditor.string == "Literal \\[K_{i=1}\\] stays unchanged", "Control must no longer convert TeX")
        view.selectedAnnotationTool = .browse
        precondition(page.annotations.count == 2, "Changing tools must finalize pending text")

        for rotation in [90, 180, 270] {
            let rotatedView = TrackingPDFView(frame: view.frame)
            window.contentView = rotatedView
            let rotatedDocument = PDFDocument()
            let rotatedPage = PDFPage(image: image)!
            rotatedPage.rotation = rotation
            rotatedDocument.insert(rotatedPage, at: 0)
            rotatedView.document = rotatedDocument
            rotatedView.autoScales = true
            rotatedView.layoutDocumentView()
            rotatedView.layoutSubtreeIfNeeded()
            rotatedView.selectedAnnotationTool = .textBox
            let anchor = CGPoint(x: 100, y: 600)
            let eventPoint = rotatedView.convert(rotatedView.convert(anchor, from: rotatedPage), to: nil)
            let event = NSEvent.mouseEvent(with: .leftMouseDown, location: eventPoint, modifierFlags: [],
                                          timestamp: 1, windowNumber: window.windowNumber, context: nil,
                                          eventNumber: 1, clickCount: 2, pressure: 1)!
            rotatedView.mouseDown(with: event)
            let rotatedEditor = editor()
            let actual = caretAnchor(in: rotatedEditor, view: rotatedView, page: rotatedPage)
            precondition(close(actual.x, anchor.x) && close(actual.y, anchor.y), "The caret must align with the click on rotated pages")
            rotatedEditor.insertText("Rotated page", replacementRange: NSRange(location: 0, length: 0))
            rotatedView.finishTextAnnotationEditing()
            precondition(rotatedPage.annotations.count == 1)
        }
        print("PASS: creation, multiline/CJK, partial/all colors, font stepping, zoom, PDF persistence, adjacent paragraphs, editing, movement, empty deletion, save during editing, undo and erasing")
    }
}
