//
//  PDFLinkPreviewView.swift
//  Paper
//

import AppKit
import PDFKit

final class PDFLinkPreviewView: NSView {
    private let imageView = NSImageView()
    private let contentInsets = NSEdgeInsets(top: 7, left: 7, bottom: 7, right: 7)
    private let imageSize = NSSize(width: 648, height: 238)

    var image: NSImage? {
        didSet {
            imageView.image = image
        }
    }

    override var fittingSize: NSSize {
        NSSize(
            width: imageSize.width + contentInsets.left + contentInsets.right,
            height: imageSize.height + contentInsets.top + contentInsets.bottom
        )
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setUpView()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setUpView()
    }

    private func setUpView() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.98).cgColor
        layer?.borderColor = NSColor(white: 0.66, alpha: 1).cgColor
        layer?.borderWidth = 2.5
        layer?.cornerRadius = 7
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.18
        layer?.shadowRadius = 8
        layer?.shadowOffset = NSSize(width: 0, height: -2)

        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.wantsLayer = true
        imageView.layer?.backgroundColor = NSColor.white.cgColor
        addSubview(imageView)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func layout() {
        super.layout()
        imageView.frame = NSRect(
            x: bounds.minX + contentInsets.left,
            y: bounds.minY + contentInsets.bottom,
            width: max(0, bounds.width - contentInsets.left - contentInsets.right),
            height: max(0, bounds.height - contentInsets.top - contentInsets.bottom)
        )
    }
}

struct InternalLinkPreviewTarget {
    let key: String
    let destination: PDFDestination
    let destinationPage: PDFPage
    let destinationPoint: CGPoint
    let viewPoint: CGPoint
}
