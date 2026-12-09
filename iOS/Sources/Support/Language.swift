//
//  Language.swift
//  YMtranslate iOS
//
//  Easydict's languages, with the same raw values and prompt names as the Mac app.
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
    case catalan = "Catalan"
    case brazilianPortuguese = "Brazilian-Portuguese"
    case arabic = "Arabic"
    case swedish = "Swedish"
    case romanian = "Romanian"
    case slovak = "Slovak"
    case dutch = "Dutch"
    case hungarian = "Hungarian"
    case greek = "Greek"
    case danish = "Danish"
    case finnish = "Finnish"
    case polish = "Polish"
    case czech = "Czech"
    case turkish = "Turkish"
    case lithuanian = "Lithuanian"
    case latvian = "Latvian"
    case ukrainian = "Ukrainian"
    case bulgarian = "Bulgarian"
    case malay = "Malay"
    case slovenian = "Slovenian"
    case estonian = "Estonian"
    case persian = "Persian"
    case hindi = "Hindi"
    case telugu = "Telugu"
    case tamil = "Tamil"
    case urdu = "Urdu"
    case filipino = "Filipino"
    case khmer = "Khmer"
    case lao = "Lao"
    case bengali = "Bengali"
    case burmese = "Burmese"
    case norwegian = "Norwegian"
    case serbian = "Serbian"
    case croatian = "Croatian"
    case mongolian = "Mongolian"
    case hebrew = "Hebrew"
    case georgian = "Georgian"
    case uyghur = "Uyghur"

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
        case .catalan: "Català"
        case .brazilianPortuguese: "Português (Brasil)"
        case .arabic: "العربية"
        case .swedish: "Svenska"
        case .romanian: "Română"
        case .slovak: "Slovenčina"
        case .dutch: "Nederlands"
        case .hungarian: "Magyar"
        case .greek: "Ελληνικά"
        case .danish: "Dansk"
        case .finnish: "Suomi"
        case .polish: "Polski"
        case .czech: "Čeština"
        case .turkish: "Türkçe"
        case .lithuanian: "Lietuvių"
        case .latvian: "Latviešu"
        case .ukrainian: "Українська"
        case .bulgarian: "Български"
        case .malay: "Bahasa Melayu"
        case .slovenian: "Slovenščina"
        case .estonian: "Eesti"
        case .persian: "فارسی"
        case .hindi: "हिन्दी"
        case .telugu: "తెలుగు"
        case .tamil: "தமிழ்"
        case .urdu: "اردو"
        case .filipino: "Filipino"
        case .khmer: "ភាសាខ្មែរ"
        case .lao: "ພາສາລາວ"
        case .bengali: "বাংলা"
        case .burmese: "ဗမာစာ"
        case .norwegian: "Norsk"
        case .serbian: "Српски"
        case .croatian: "Hrvatski"
        case .mongolian: "Монгол"
        case .hebrew: "עברית"
        case .georgian: "ქართული"
        case .uyghur: "ئۇيغۇرچە"
        }
    }

    /// The language's name in Chinese, as the Mac app lists it.
    var chineseName: String {
        switch self {
        case .auto: "自动检测"
        case .simplifiedChinese: "简体中文"
        case .traditionalChinese: "繁体中文"
        case .english: "英语"
        case .japanese: "日语"
        case .korean: "韩语"
        case .french: "法语"
        case .spanish: "西班牙语"
        case .portuguese: "葡萄牙语"
        case .german: "德语"
        case .italian: "意大利语"
        case .russian: "俄语"
        case .indonesian: "印尼语"
        case .vietnamese: "越南语"
        case .thai: "泰语"
        case .catalan: "加泰罗尼亚语"
        case .brazilianPortuguese: "葡萄牙语（巴西）"
        case .arabic: "阿拉伯语"
        case .swedish: "瑞典语"
        case .romanian: "罗马尼亚语"
        case .slovak: "斯洛伐克语"
        case .dutch: "荷兰语"
        case .hungarian: "匈牙利语"
        case .greek: "希腊语"
        case .danish: "丹麦语"
        case .finnish: "芬兰语"
        case .polish: "波兰语"
        case .czech: "捷克语"
        case .turkish: "土耳其语"
        case .lithuanian: "立陶宛语"
        case .latvian: "拉脱维亚语"
        case .ukrainian: "乌克兰语"
        case .bulgarian: "保加利亚语"
        case .malay: "马来语"
        case .slovenian: "斯洛文尼亚语"
        case .estonian: "爱沙尼亚语"
        case .persian: "波斯语"
        case .hindi: "印地语"
        case .telugu: "泰卢固语"
        case .tamil: "泰米尔语"
        case .urdu: "乌尔都语"
        case .filipino: "菲律宾语"
        case .khmer: "高棉语"
        case .lao: "老挝语"
        case .bengali: "孟加拉语"
        case .burmese: "缅甸语"
        case .norwegian: "挪威语"
        case .serbian: "塞尔维亚语"
        case .croatian: "克罗地亚语"
        case .mongolian: "蒙古语"
        case .hebrew: "希伯来语"
        case .georgian: "格鲁吉亚语"
        case .uyghur: "维吾尔语"
        }
    }

    /// BCP-47 code (as the Mac app's `Language.code`).
    var code: String {
        switch self {
        case .auto: "und"
        case .simplifiedChinese: "zh-Hans"
        case .traditionalChinese: "zh-Hant"
        case .english: "en"
        case .japanese: "ja"
        case .korean: "ko"
        case .french: "fr"
        case .spanish: "es"
        case .portuguese: "pt"
        case .german: "de"
        case .italian: "it"
        case .russian: "ru"
        case .indonesian: "id"
        case .vietnamese: "vi"
        case .thai: "th"
        case .catalan: "ca"
        case .brazilianPortuguese: "pt-BR"
        case .arabic: "ar"
        case .swedish: "sv"
        case .romanian: "ro"
        case .slovak: "sk"
        case .dutch: "nl"
        case .hungarian: "hu"
        case .greek: "el"
        case .danish: "da"
        case .finnish: "fi"
        case .polish: "pl"
        case .czech: "cs"
        case .turkish: "tr"
        case .lithuanian: "lt"
        case .latvian: "lv"
        case .ukrainian: "uk"
        case .bulgarian: "bg"
        case .malay: "ms"
        case .slovenian: "sl"
        case .estonian: "et"
        case .persian: "fa"
        case .hindi: "hi"
        case .telugu: "te"
        case .tamil: "ta"
        case .urdu: "ur"
        case .filipino: "fil"
        case .khmer: "km"
        case .lao: "lo"
        case .bengali: "bn"
        case .burmese: "my"
        case .norwegian: "nb"
        case .serbian: "sr-Cyrl"
        case .croatian: "hr"
        case .mongolian: "mn-Mong"
        case .hebrew: "he"
        case .georgian: "ka"
        case .uyghur: "ug"
        }
    }

    /// What the reader's language search matches besides the title.
    var searchTerms: String {
        [rawValue, displayName, chineseName, code].joined(separator: " ")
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
