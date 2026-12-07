//
//  Language.swift
//  YMtranslate iOS
//
//  The subset of Easydict's languages that manga translation uses, with the same raw values and
//  prompt names as the Mac app.
//

import Foundation
import NaturalLanguage

enum Language: String, CaseIterable, Codable, Identifiable {
    case auto
    case simplifiedChinese = "Simplified-Chinese"
    case traditionalChinese = "Traditional-Chinese"
    case english = "English"
    case japanese = "Japanese"
    case korean = "Korean"
    case french = "French"
    case spanish = "Spanish"
    case portuguese = "Portuguese"
    case german = "German"
    case italian = "Italian"
    case russian = "Russian"
    case indonesian = "Indonesian"
    case vietnamese = "Vietnamese"
    case thai = "Thai"

    // MARK: Internal

    /// The user's first and second languages, as on a Chinese-language Mac.
    static let firstLanguage: Language = .simplifiedChinese
    static let secondLanguage: Language = .english

    var id: String { rawValue }

    /// Name used inside LLM prompts (same as `Language.queryLanguageName` on the Mac).
    var queryLanguageName: String {
        switch self {
        case .simplifiedChinese: "简体中文白话文"
        case .traditionalChinese: "繁体中文白话文"
        default: rawValue
        }
    }

    var displayName: String {
        switch self {
        case .auto: String(localized: "language.auto")
        case .simplifiedChinese: "简体中文"
        case .traditionalChinese: "繁體中文"
        case .english: "English"
        case .japanese: "日本語"
        case .korean: "한국어"
        case .french: "Français"
        case .spanish: "Español"
        case .portuguese: "Português"
        case .german: "Deutsch"
        case .italian: "Italiano"
        case .russian: "Русский"
        case .indonesian: "Bahasa Indonesia"
        case .vietnamese: "Tiếng Việt"
        case .thai: "ไทย"
        }
    }

    /// `EZLanguageManager.userTargetLanguageWithSourceLanguage:` from the Mac app.
    static func userTargetLanguage(withSourceLanguage source: Language) -> Language {
        var target = firstLanguage
        if source == firstLanguage { target = secondLanguage }
        if target == source { target = source == .english ? .simplifiedChinese : .english }
        return target
    }

    /// Detects the language of recognized text, like `AppleLanguageDetector` on the Mac.
    static func detect(_ text: String) -> Language {
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = [
            .simplifiedChinese, .traditionalChinese, .english, .japanese, .korean, .french, .spanish,
            .portuguese, .german, .italian, .russian, .indonesian, .vietnamese, .thai,
        ]
        // Kana is decisive: kanji-only Japanese is often guessed as Chinese.
        if text.unicodeScalars.contains(where: { (0x3040 ... 0x30FF).contains($0.value) }) { return .japanese }
        if text.unicodeScalars.contains(where: { (0xAC00 ... 0xD7AF).contains($0.value) }) { return .korean }
        recognizer.processString(text)
        switch recognizer.dominantLanguage {
        case .simplifiedChinese?: return .simplifiedChinese
        case .traditionalChinese?: return .traditionalChinese
        case .japanese?: return .japanese
        case .korean?: return .korean
        case .french?: return .french
        case .spanish?: return .spanish
        case .portuguese?: return .portuguese
        case .german?: return .german
        case .italian?: return .italian
        case .russian?: return .russian
        case .indonesian?: return .indonesian
        case .vietnamese?: return .vietnamese
        case .thai?: return .thai
        default: return .english
        }
    }
}
