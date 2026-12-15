//
//  ReadingPositionStore.swift
//  Paper
//

import Foundation

struct PDFReadingPosition: Codable, Equatable {
    let pageNumber: Int
    let point: CGPoint
    let scale: CGFloat?
}

struct ReadingPositionStore {
    private let defaults: UserDefaults
    private let storageKey = "PDFReadingPositions"
    private let viewportKey = "PDFReadingViewports"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func identifier(for url: URL) -> String {
        url.standardizedFileURL.path
    }

    func pageNumber(for identifier: String, maxPageCount: Int) -> Int? {
        guard maxPageCount > 0,
              let positions = defaults.dictionary(forKey: storageKey) as? [String: Int],
              let savedPageNumber = positions[identifier] else {
            return nil
        }

        return min(max(savedPageNumber, 1), maxPageCount)
    }

    func viewport(for identifier: String, maxPageCount: Int) -> PDFReadingPosition? {
        guard let data = defaults.dictionary(forKey: viewportKey)?[identifier] as? Data,
              let value = try? JSONDecoder().decode(PDFReadingPosition.self, from: data),
              (1...max(1, maxPageCount)).contains(value.pageNumber), maxPageCount > 0,
              value.point.x.isFinite, value.point.y.isFinite,
              value.scale.map({ $0.isFinite && $0 > 0 }) ?? true else { return nil }
        return value
    }

    func save(viewport: PDFReadingPosition, for identifier: String) {
        guard let data = try? JSONEncoder().encode(viewport) else { return }
        var positions = defaults.dictionary(forKey: viewportKey) ?? [:]
        guard positions[identifier] as? Data != data else { return }
        positions[identifier] = data
        defaults.set(positions, forKey: viewportKey)
    }

    func save(pageNumber: Int, for identifier: String, maxPageCount: Int) {
        guard maxPageCount > 0 else {
            return
        }

        let clampedPageNumber = min(max(pageNumber, 1), maxPageCount)
        var positions = defaults.dictionary(forKey: storageKey) as? [String: Int] ?? [:]
        positions[identifier] = clampedPageNumber
        defaults.set(positions, forKey: storageKey)
    }
}
