import AppKit
import SwiftUI

@main struct ReaderFileMenuRegression {
    static func main() {
        _ = NSApplication.shared
        var opens = 0
        var saves = 0
        let control = ReaderFileMenuButton.Control()
        control.items = [.action("文件") { opens += 1 }, .action("保存", enabled: false) { saves += 1 },
                         .separator, .action("退出") {}]
        let host = NSHostingView(rootView: PDFTabBarView(
            tabs: [], selectedTabID: nil, openPDF: {}, saveCurrentPDF: {}, saveCurrentPDFAs: {}, quitApp: {},
            openOCRSettings: {}, openTranslationSettings: {}, startPresentation: {},
            readerBackground: .constant(ReaderBackgroundSettings()), selectTab: { _ in }, closeTab: { _ in },
            renameTab: { _ in }, revealTabInFinder: { _ in }
        ).background(Color.white).preferredColorScheme(.light))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 740, height: 34),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.setFrameOrigin(CGPoint(x: -3000, y: 0))
        window.contentView = host
        window.orderFront(nil)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.15))

        let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let scale = CGFloat(bitmap.pixelsWide) / host.bounds.width
        var darkPixels = 0
        for x in Int(15 * scale)..<Int(39 * scale) {
            for y in Int(6 * scale)..<Int(28 * scale) {
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
                      color.redComponent < 0.55 else { continue }
                darkPixels += 1
            }
        }
        precondition(darkPixels >= Int(25 * scale * scale), "The original file icon must render even with no PDF open")
        let menu = control.makeMenu()
        precondition(opens == 0 && menu.items.first?.title == "文件")
        precondition(menu.items[1].isEnabled == false && menu.items[2].isSeparatorItem)
        menu.performActionForItem(at: 0)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        precondition(opens == 1 && saves == 0)
        window.orderOut(nil)
        print("PASS: visible file icon without open PDFs, File first, and import only on its selection")
    }
}
