//
//  BookmarkStore.swift
//  YMtranslate iOS
//
//  Persists Start Page favorites and recent visits in UserDefaults so users can pin any manga site
//  or chapter page directly to the Start Page.
//

import Foundation
import SwiftUI

// MARK: - StartPageBookmark

struct StartPageBookmark: Codable, Identifiable, Equatable {
    // MARK: Lifecycle

    init(id: UUID = UUID(), title: String, urlString: String, createdAt: Date = Date()) {
        self.id = id
        self.title = title
        self.urlString = urlString
        self.createdAt = createdAt
    }

    // MARK: Internal

    let id: UUID
    var title: String
    var urlString: String
    var createdAt: Date

    var host: String {
        guard let url = URL(string: urlString), let host = url.host else { return urlString }
        return host.replacingOccurrences(of: "www.", with: "")
    }

    var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? host : trimmed
    }

    /// First readable character for the editorial monogram tile.
    var monogram: String {
        let source = displayTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = source.first else { return "M" }
        return String(first).uppercased()
    }

    var toneColor: Color {
        AppPalette.monogramTone(for: host.lowercased())
    }

    var normalizedKey: String {
        BookmarkStore.normalizedURLKey(urlString)
    }
}

// MARK: - RecentVisit

struct RecentVisit: Codable, Identifiable, Equatable {
    // MARK: Lifecycle

    init(id: UUID = UUID(), title: String, urlString: String, visitedAt: Date = Date()) {
        self.id = id
        self.title = title
        self.urlString = urlString
        self.visitedAt = visitedAt
    }

    // MARK: Internal

    let id: UUID
    var title: String
    var urlString: String
    var visitedAt: Date

    var host: String {
        guard let url = URL(string: urlString), let host = url.host else { return urlString }
        return host.replacingOccurrences(of: "www.", with: "")
    }

    var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? host : trimmed
    }

    var monogram: String {
        let source = displayTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = source.first else { return "W" }
        return String(first).uppercased()
    }

    var toneColor: Color {
        AppPalette.monogramTone(for: host.lowercased())
    }
}

// MARK: - BookmarkStore

@MainActor
final class BookmarkStore: ObservableObject {
    // MARK: Lifecycle

    private init() {
        self.bookmarks = Self.loadBookmarks()
        self.recentVisits = Self.loadRecentVisits()
    }

    // MARK: Internal

    static let shared = BookmarkStore()

    @Published private(set) var bookmarks: [StartPageBookmark]
    @Published private(set) var recentVisits: [RecentVisit]

    nonisolated static func normalizedURLKey(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: trimmed) else {
            return trimmed.lowercased()
        }
        components.scheme = components.scheme?.lowercased()
        components.host = components.host?.lowercased().replacingOccurrences(of: "www.", with: "")
        components.fragment = nil
        if components.path == "/" {
            components.path = ""
        } else if components.path.hasSuffix("/") {
            components.path.removeLast()
        }
        return components.string ?? trimmed.lowercased()
    }

    nonisolated static func sanitizedURLString(from input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let candidate = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let url = URL(string: candidate),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else { return nil }
        return url.absoluteString
    }

    func isBookmarked(_ urlString: String) -> Bool {
        let key = Self.normalizedURLKey(urlString)
        guard !key.isEmpty else { return false }
        return bookmarks.contains { $0.normalizedKey == key }
    }

    /// Toggles bookmark state for a loaded page. Returns `true` if added, `false` if removed.
    @discardableResult
    func toggleBookmark(title: String, urlString: String) -> Bool {
        guard let cleanURL = Self.sanitizedURLString(from: urlString) else { return false }
        let key = Self.normalizedURLKey(cleanURL)
        if let index = bookmarks.firstIndex(where: { $0.normalizedKey == key }) {
            bookmarks.remove(at: index)
            saveBookmarks()
            return false
        }
        let host = URL(string: cleanURL)?.host?.replacingOccurrences(of: "www.", with: "") ?? cleanURL
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let bookmark = StartPageBookmark(
            title: cleanTitle.isEmpty ? host : cleanTitle,
            urlString: cleanURL
        )
        bookmarks.append(bookmark)
        saveBookmarks()
        return true
    }

    @discardableResult
    func addBookmark(title: String, urlString: String) -> Bool {
        guard let cleanURL = Self.sanitizedURLString(from: urlString) else { return false }
        let key = Self.normalizedURLKey(cleanURL)
        let host = URL(string: cleanURL)?.host?.replacingOccurrences(of: "www.", with: "") ?? cleanURL
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalTitle = cleanTitle.isEmpty ? host : cleanTitle

        if let index = bookmarks.firstIndex(where: { $0.normalizedKey == key }) {
            bookmarks[index].title = finalTitle
            bookmarks[index].urlString = cleanURL
        } else {
            bookmarks.append(StartPageBookmark(title: finalTitle, urlString: cleanURL))
        }
        saveBookmarks()
        return true
    }

    func updateBookmark(_ bookmark: StartPageBookmark, title: String, urlString: String) {
        guard let index = bookmarks.firstIndex(where: { $0.id == bookmark.id }),
              let cleanURL = Self.sanitizedURLString(from: urlString) else { return }
        let host = URL(string: cleanURL)?.host?.replacingOccurrences(of: "www.", with: "") ?? cleanURL
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        bookmarks[index].title = cleanTitle.isEmpty ? host : cleanTitle
        bookmarks[index].urlString = cleanURL
        saveBookmarks()
    }

    func removeBookmark(_ bookmark: StartPageBookmark) {
        bookmarks.removeAll { $0.id == bookmark.id }
        saveBookmarks()
    }

    func recordVisit(title: String, urlString: String) {
        guard let cleanURL = Self.sanitizedURLString(from: urlString) else { return }
        let key = Self.normalizedURLKey(cleanURL)
        let host = URL(string: cleanURL)?.host?.replacingOccurrences(of: "www.", with: "") ?? cleanURL
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalTitle = cleanTitle.isEmpty ? host : cleanTitle

        recentVisits.removeAll { Self.normalizedURLKey($0.urlString) == key }
        recentVisits.insert(RecentVisit(title: finalTitle, urlString: cleanURL), at: 0)
        if recentVisits.count > 6 {
            recentVisits = Array(recentVisits.prefix(6))
        }
        saveRecentVisits()
    }

    func clearRecentVisits() {
        recentVisits = []
        saveRecentVisits()
    }

    // MARK: Private

    private static let bookmarksKey = "YMStartPageBookmarks"
    private static let recentVisitsKey = "YMStartPageRecentVisits"

    private static var defaultBookmarks: [StartPageBookmark] {
        // No preset manga sites; only the home page, and users add their own bookmarks.
        var defaults: [StartPageBookmark] = []
        if let customHome = UserDefaults.standard.string(forKey: PreferenceKey.homePage),
           let clean = sanitizedURLString(from: customHome) {
            let key = normalizedURLKey(clean)
            if !defaults.contains(where: { $0.normalizedKey == key }) {
                let host = URL(string: clean)?.host?.replacingOccurrences(of: "www.", with: "") ?? clean
                defaults.insert(StartPageBookmark(title: host, urlString: clean), at: 0)
            }
        }
        return defaults
    }

    private static func loadBookmarks() -> [StartPageBookmark] {
        guard let data = UserDefaults.standard.data(forKey: bookmarksKey),
              let decoded = try? JSONDecoder().decode([StartPageBookmark].self, from: data)
        else {
            return defaultBookmarks
        }
        return decoded
    }

    private static func loadRecentVisits() -> [RecentVisit] {
        guard let data = UserDefaults.standard.data(forKey: recentVisitsKey),
              let decoded = try? JSONDecoder().decode([RecentVisit].self, from: data)
        else {
            return []
        }
        return decoded
    }

    private func saveBookmarks() {
        if let data = try? JSONEncoder().encode(bookmarks) {
            UserDefaults.standard.set(data, forKey: Self.bookmarksKey)
        }
    }

    private func saveRecentVisits() {
        if let data = try? JSONEncoder().encode(recentVisits) {
            UserDefaults.standard.set(data, forKey: Self.recentVisitsKey)
        }
    }
}
