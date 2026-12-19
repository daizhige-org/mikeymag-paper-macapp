import Foundation

/// The files in the Open Recent menu. Each entry keeps a bookmark, because a sandboxed app
/// otherwise loses access to the file when it quits.
struct RecentFileStore {
    struct Entry: Codable, Equatable {
        let path: String
        let bookmark: Data?
        var url: URL { URL(fileURLWithPath: path) }
    }

    private static let maximumCount = 10
    private let key = "paper.recentFiles.v1"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    func load() -> [Entry] {
        guard let data = defaults.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
    }

    func adding(_ url: URL, to entries: [Entry]) -> [Entry] {
        let path = url.standardizedFileURL.path
        let entry = Entry(path: path, bookmark: ReaderSession.Tab.bookmark(for: url))
        let updated = Array(([entry] + entries.filter { $0.path != path }).prefix(Self.maximumCount))
        save(updated)
        return updated
    }

    func save(_ entries: [Entry]) {
        if let data = try? JSONEncoder().encode(entries) { defaults.set(data, forKey: key) }
    }
}
