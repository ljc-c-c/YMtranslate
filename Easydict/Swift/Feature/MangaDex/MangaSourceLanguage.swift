//
//  MangaSourceLanguage.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import Defaults
import Foundation

extension Defaults.Keys {
    /// The language the reader's manga is written in: `.auto` detects it bubble by bubble, anything
    /// else is handed to OCR and to the translator as the source language.
    static let mangaSourceLanguage = Key<Language>("YMMangaSourceLanguage", default: .auto)
}

// MARK: - MangaSourceLanguage

enum MangaSourceLanguage {
    /// Choices in the reader's OCR menu, after "detect automatically": the usual manga languages first,
    /// then every other language the app knows (the reader lists them in a scrolling, searchable box).
    static let options: [Language] = {
        let common: [Language] = [
            .japanese, .english, .korean, .simplifiedChinese, .traditionalChinese, .french, .spanish, .russian,
        ]
        return common + Language.allAvailableOptions.filter { !common.contains($0) }
    }()

    /// The reader's language search field: its placeholder, and the line shown when nothing matches.
    static var searchLabels: [String: String] {
        [
            "placeholder": String(localized: "mangadex.translation.source_search"),
            "empty": String(localized: "mangadex.translation.source_search_empty"),
        ]
    }

    /// The user's choice, or nil when the reader detects the language.
    static var chosen: Language? {
        let language = Defaults[.mangaSourceLanguage]
        return language == .auto ? nil : language
    }

    /// Source language for a translation run: the reader's choice, else the app's query setting.
    static var effective: Language {
        chosen ?? Defaults[.queryFromLanguage]
    }

    /// What the reader's language search matches besides the title: English, native and Chinese names, code.
    static func searchTerms(_ language: Language) -> String {
        [language.englishName, language.nativeName, language.chineseName, language.code].joined(separator: " ")
    }
}

// MARK: - LanguageTally

/// The languages the bubbles of one translation were read as, each weighted by its letters: a few words
/// are easily taken for another language ("HUH?" as Finnish, "NO." as Spanish), a sentence rarely.
final class LanguageTally: @unchecked Sendable {
    // MARK: Internal

    var top: Language? {
        top(atLeast: 0)
    }

    /// Letters that count for language detection.
    static func letters(in text: String) -> Int {
        text.unicodeScalars.filter { CharacterSet.letters.contains($0) }.count
    }

    /// The page's language once its bubbles have shown at least `letters` letters of it.
    func top(atLeast letters: Int) -> Language? {
        lock.withLock {
            guard let best = counts.max(by: { $0.value < $1.value }), best.value >= letters else { return nil }
            return best.key
        }
    }

    func add(_ language: Language, letters: Int = 1) {
        guard language != .auto else { return }
        lock.withLock { counts[language, default: 0] += max(1, letters) }
    }

    // MARK: Private

    private let lock = NSLock()
    private var counts: [Language: Int] = [:]
}
