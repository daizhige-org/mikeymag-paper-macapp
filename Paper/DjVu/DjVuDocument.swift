import Foundation

/// Opens DjVu files by converting them to PDF in memory, so that the PDF reader can show them.
enum DjVuDocument {
    struct Result: Sendable {
        let pdf: Data
        let pageCount: Int
        /// Pages that are damaged or missing. They are blank or incomplete in `pdf`.
        let failedPageCount: Int
    }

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

    /// `progress` receives whole percentages, on an arbitrary thread. Cancelling the task stops the conversion.
    nonisolated static func convert(_ url: URL, progress: @escaping @Sendable (Int) -> Void) async throws -> Result {
        let job = Job(progress: progress)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                // Decoding blocks for seconds, so keep it off the Swift concurrency threads.
                DispatchQueue.global(qos: .userInitiated).async {
                    continuation.resume(with: Swift.Result { try job.run(url) })
                }
            }
        } onCancel: {
            job.cancel()
        }
    }

    private nonisolated final class Job: @unchecked Sendable {
        private let lock = NSLock()
        private let progress: @Sendable (Int) -> Void
        private var isCancelled = false
        private var percent = -1

        init(progress: @escaping @Sendable (Int) -> Void) { self.progress = progress }

        func cancel() { lock.withLock { isCancelled = true } }

        func run(_ url: URL) throws -> Result {
            if lock.withLock({ isCancelled }) { throw CancellationError() }
            var stats = DjVuPDFStats()
            let threads = Int32(min(8, max(1, ProcessInfo.processInfo.activeProcessorCount)))
            let data = url.withUnsafeFileSystemRepresentation { path in
                path.flatMap {
                    DjVuCreatePDF($0, threads, { done, total, context in
                        Unmanaged<Job>.fromOpaque(context!).takeUnretainedValue().report(done, of: total)
                    }, Unmanaged.passUnretained(self).toOpaque(), &stats)?.takeRetainedValue()
                }
            }
            if lock.withLock({ isCancelled }) { throw CancellationError() }
            guard let data else {
                throw stats.needsOtherFiles != 0 ? ConversionError.needsOtherFiles : ConversionError.unreadable
            }
            return Result(pdf: data as Data, pageCount: Int(stats.pages), failedPageCount: Int(stats.failed))
        }

        /// Called from the decoding threads. Returns false to stop them.
        private func report(_ done: Int32, of total: Int32) -> Bool {
            let next = Int(done) * 100 / max(1, Int(total))
            let (stopped, changed) = lock.withLock {
                let changed = next > percent
                if changed { percent = next }
                return (isCancelled, changed)
            }
            if changed && !stopped { progress(next) }
            return !stopped
        }
    }
}
