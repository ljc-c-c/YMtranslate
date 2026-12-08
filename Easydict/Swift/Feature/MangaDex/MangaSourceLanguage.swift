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
    /// Choices in the reader's OCR menu, after "detect automatically".
    static let options: [Language] = [
        .japanese, .english, .korean, .simplifiedChinese, .traditionalChinese, .french, .spanish, .russian,
    ]

    /// The user's choice, or nil when the reader detects the language.
    static var chosen: Language? {
        let language = Defaults[.mangaSourceLanguage]
        return language == .auto ? nil : language
    }

    /// Source language for a translation run: the reader's choice, else the app's query setting.
    static var effective: Language {
        chosen ?? Defaults[.queryFromLanguage]
    }
}

// MARK: - LanguageTally

/// The languages the bubbles of one translation were read as; the most frequent names the page.
final class LanguageTally: @unchecked Sendable {
    // MARK: Internal

    var top: Language? {
        lock.withLock { counts.max { $0.value < $1.value }?.key }
    }

    func add(_ language: Language) {
        guard language != .auto else { return }
        lock.withLock { counts[language, default: 0] += 1 }
    }

    // MARK: Private

    private let lock = NSLock()
    private var counts: [Language: Int] = [:]
}
