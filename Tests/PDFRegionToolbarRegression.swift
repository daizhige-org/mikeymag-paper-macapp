import AppKit
import SwiftUI

@main struct PDFRegionToolbarRegression {
    @MainActor static func main() {
        _ = NSApplication.shared
        for width in [800.0, 1100.0, 1500.0] {
            let toolbar = ReaderToolbarView(selectedAnnotationTool: .constant(.browse), searchText: .constant(""), searchMode: .constant(.exact),
                dismissSignal: 0, dismissSearch: {}, showsSearchField: true,
                isSidebarVisible: false, toggleSidebar: {}, zoomOut: {}, zoomIn: {}, fitWidth: {})
            let host = NSHostingView(rootView: toolbar.background(Color.white).preferredColorScheme(.light))
            let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: width, height: 48),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
            window.setFrameOrigin(CGPoint(x: -3000, y: 0))
            window.contentView = host
            window.orderFront(nil)
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))
            let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let spacing = ReaderToolbarLayout.toolSpacing(for: width)
            let toolsCenter = ReaderToolbarLayout.toolCenter(for: width)
            let iconCenter = toolsCenter + 2 * (ReaderToolbarLayout.toolWidth + spacing)
            let scale = CGFloat(bitmap.pixelsWide) / width
            let middle = bitmap.colorAt(x: Int(iconCenter * scale), y: Int(24 * scale))!.usingColorSpace(.deviceRGB)!
            let background = bitmap.colorAt(x: Int((iconCenter + 18) * scale), y: Int(24 * scale))!.usingColorSpace(.deviceRGB)!
            precondition(abs(middle.redComponent - background.redComponent) < 0.01 &&
                         abs(middle.greenComponent - background.greenComponent) < 0.01 &&
                         abs(middle.blueComponent - background.blueComponent) < 0.01,
                         "Lasso interior must match the toolbar background exactly")
            var darkestBorder: CGFloat = 1
            for x in Int((iconCenter - 15) * scale)...Int((iconCenter + 15) * scale) {
                for y in Int(12 * scale)...Int(36 * scale) {
                    let color = bitmap.colorAt(x: x, y: y)!.usingColorSpace(.deviceRGB)!
                    darkestBorder = min(darkestBorder, color.redComponent)
                }
            }
            precondition(darkestBorder > 0.2 && darkestBorder < 0.45, "Inactive lasso border must be dark gray")
            try! bitmap.representation(using: .png, properties: [:])!.write(to:
                URL(fileURLWithPath: "/tmp/Paper-region-toolbar-\(Int(width)).png"))
            precondition(bitmap.pixelsWide >= Int(width) && bitmap.pixelsHigh >= 47)
            window.orderOut(nil)
        }
        print("PASS: toolbar renders at minimum, standard and wide window sizes; lasso has a gray border and matching toolbar interior; screenshots available for visual inspection")
    }
}
