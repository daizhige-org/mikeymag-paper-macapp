import Foundation

/// Opens DjVu files by converting them to PDF in memory, so that the PDF reader can show them.
enum DjVuDocument {
    enum ConversionError: LocalizedError {
        case unreadable
        case needsOtherFiles

        var errorDescription: String? {
            switch self {
            case .unreadable: return "文件已损坏，或不是有效的 DjVu 文件。"
            case .needsOtherFiles: return "这本书由多个 DjVu 文件组成，目前只支持单个文件的 DjVu。"
            }
        }
    }

    nonisolated static let fileExtensions = ["djvu", "djv"]

    nonisolated static func matches(_ url: URL) -> Bool {
        fileExtensions.contains(url.pathExtension.lowercased())
    }

    /// Converts the pages around `page` (from 1) and returns a PDF that can be shown right away.
    /// Goes on until `patience` is over, so that short books are usually complete at once.
    nonisolated static func open(_ url: URL, at page: Int, step: Int = DjVuConversion.allThreads,
                                 patience: Duration = .milliseconds(150)) async throws
        -> (conversion: DjVuConversion, version: DjVuConversion.Version) {
        let cancelled = CancelFlag()
        return try await withTaskCancellationHandler {
            try await DjVuConversion.offMain(.userInitiated) {
                try cancelled.check()
                let conversion = try DjVuConversion(url)
                conversion.setFocus(page)
                let start = ContinuousClock.now
                repeat {
                    conversion.convertNow(pages: step, urgently: true)
                    try cancelled.check()
                } while !conversion.isComplete && (!conversion.hasSoundPage || ContinuousClock.now - start < patience)
                guard conversion.hasSoundPage, let version = conversion.makeVersionNow() else {
                    throw ConversionError.unreadable
                }
                return (conversion, version)
            }
        } onCancel: {
            cancelled.set()
        }
    }

    private nonisolated final class CancelFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var isSet = false
        func set() { lock.withLock { isSet = true } }
        func check() throws { if lock.withLock({ isSet }) { throw CancellationError() } }
    }
}

/// A DjVu file whose pages are converted step by step. Page numbers start at 1.
/// Only one `convert` may run at a time; everything else can be called meanwhile.
nonisolated final class DjVuConversion: @unchecked Sendable {
    /// The PDF as far as the book is converted. It always has all pages with their real size, text and links.
    struct Version: Sendable {
        let pdf: Data
        /// All pages are in their final form. Only such a version may be saved.
        let isFinal: Bool
        /// Pages that are damaged or missing. They are blank or incomplete in `pdf`.
        let failedPageCount: Int
        fileprivate let ready: [Bool]

        func shows(_ page: Int) -> Bool { !ready.indices.contains(page - 1) || ready[page - 1] }
    }

    static let allThreads = min(8, max(1, ProcessInfo.processInfo.activeProcessorCount))
    private static let backgroundThreads = max(1, allThreads / 2)

    let pageCount: Int
    private let book: OpaquePointer

    fileprivate init(_ url: URL) throws {
        var needsOtherFiles: Int32 = 0
        let book = url.withUnsafeFileSystemRepresentation { path in
            path.flatMap { PaperDjVuOpen($0, Int32(Self.allThreads), &needsOtherFiles) }
        }
        guard let book else {
            throw needsOtherFiles != 0 ? DjVuDocument.ConversionError.needsOtherFiles : .unreadable
        }
        self.book = book
        pageCount = Int(PaperDjVuGetProgress(book).listed)
    }

    deinit { PaperDjVuClose(book) }

    private var progress: PaperDjVuProgress { PaperDjVuGetProgress(book) }
    var isComplete: Bool { progress.converted == progress.readable }
    var percent: Int { Int(progress.converted) * 100 / max(1, Int(progress.readable)) }
    fileprivate var hasSoundPage: Bool { progress.sound > 0 }

    /// Pages near the focus are converted first.
    func setFocus(_ page: Int) { PaperDjVuSetFocus(book, Int32(page - 1)) }
    func isConverted(_ page: Int) -> Bool { PaperDjVuIsConverted(book, Int32(page - 1)) }
    /// Stops for good, for example because the tab was closed.
    func stop() { PaperDjVuStop(book) }

    func convert(pages: Int, urgently: Bool) async {
        await Self.offMain(urgently ? .userInitiated : .utility) { self.convertNow(pages: pages, urgently: urgently) }
    }

    /// The final version can be made only once, because it takes over the converted pages.
    func makeVersion() async -> Version? {
        await Self.offMain(.userInitiated) { self.makeVersionNow() }
    }

    fileprivate func convertNow(pages: Int, urgently: Bool) {
        PaperDjVuConvert(book, Int32(clamping: pages), Int32(urgently ? Self.allThreads : Self.backgroundThreads), !urgently)
    }

    fileprivate func makeVersionNow() -> Version? {
        let final = isComplete
        var stats = DjVuPDFStats()
        var ready = [UInt8](repeating: 0, count: pageCount)
        guard let pdf = PaperDjVuCopyPDF(book, final, &ready, &stats)?.takeRetainedValue() else { return nil }
        return Version(pdf: pdf as Data, isFinal: final, failedPageCount: final ? Int(stats.failed) : 0,
                       ready: ready.map { $0 != 0 })
    }

    /// Decoding blocks for long, so keep it off the Swift concurrency threads.
    fileprivate static func offMain<T: Sendable, E: Error>(
        _ qos: DispatchQoS.QoSClass, _ work: @escaping @Sendable () throws(E) -> T
    ) async throws(E) -> T {
        let result: Result<T, E> = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: qos).async { continuation.resume(returning: Result(catching: work)) }
        }
        return try result.get()
    }
}
