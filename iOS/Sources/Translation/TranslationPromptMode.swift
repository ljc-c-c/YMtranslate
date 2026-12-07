//
//  TranslationPromptMode.swift
//  YMtranslate iOS
//
//  Prompt presets shared with the Mac app (same ids and built-in prompts).
//

import Foundation

// MARK: - TranslationPromptMode

struct TranslationPromptMode: Codable, Identifiable, Equatable, Hashable {
    // MARK: Lifecycle

    init(id: String = UUID().uuidString, name: String, systemPrompt: String, userPrompt: String = "") {
        self.id = id
        self.name = name
        self.systemPrompt = systemPrompt
        self.userPrompt = userPrompt
    }

    // MARK: Internal

    enum BuiltInID {
        static let `default` = "default"
        static let manga = "manga"
        static let academic = "academic"
    }

    static var builtInDefaults: [TranslationPromptMode] {
        [defaultMode, mangaMode, academicMode]
    }

    static var defaultMode: TranslationPromptMode {
        TranslationPromptMode(
            id: BuiltInID.default,
            name: "",
            systemPrompt: """
            You are a fluent translator. Translate the user's text into the requested target language. Match the original register and tone (natural and colloquial for comments or social posts, smooth and readable for articles), and handle idioms, slang, and proper nouns accurately. Output only the translation with no quotes or explanations.
            """
        )
    }

    static var mangaMode: TranslationPromptMode {
        TranslationPromptMode(
            id: BuiltInID.manga,
            name: "",
            systemPrompt: """
            You are a manga translator. Translate the comic dialogue into natural, colloquial speech suitable for speech bubbles in the requested target language. Infer and repair minor OCR line-break or recognition artifacts from context, localize SFX concisely, and preserve character tone and emotion. If the input contains only symbols, punctuation, ellipses, numbers, or unrecognizable/garbled text with nothing meaningful to translate, do not explain, apologize, or comment—reply with nothing (leave your response empty, or "-" if a placeholder is required). Output only the translation with no quotes or notes.
            """
        )
    }

    static var academicMode: TranslationPromptMode {
        TranslationPromptMode(
            id: BuiltInID.academic,
            name: "",
            systemPrompt: """
            You are an academic translator. Translate the text into formal, precise academic prose in the requested target language. Preserve technical terminology, mathematical notation, citations, and logical rigor without over-paraphrasing. Output only the translation with no quotes or commentary.
            """
        )
    }

    let id: String
    var name: String
    var systemPrompt: String
    var userPrompt: String

    var isBuiltIn: Bool {
        [BuiltInID.default, BuiltInID.manga, BuiltInID.academic].contains(id)
    }

    var displayName: String {
        if !name.isEmpty { return name }
        switch id {
        case BuiltInID.default: return String(localized: "prompt_mode.default.title")
        case BuiltInID.manga: return String(localized: "prompt_mode.manga.title")
        case BuiltInID.academic: return String(localized: "prompt_mode.academic.title")
        default: return id
        }
    }

    /// `StreamService.translationMessages` from the Mac app (system prompt enabled).
    func translationMessages(text: String, from source: Language, to target: Language) -> [ChatMessage] {
        let system = Self.replaceVariables(systemPrompt, text: text, from: source, to: target)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let customUser = Self.replaceVariables(userPrompt, text: text, from: source, to: target)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let user = customUser.isEmpty
            ? "Translate from \(source.queryLanguageName) to \(target.queryLanguageName):\n\n\(text)"
            : customUser
        var messages: [ChatMessage] = []
        if !system.isEmpty { messages.append(.init(role: "system", content: system)) }
        messages.append(.init(role: "user", content: user))
        return messages
    }

    // MARK: Private

    /// The custom prompt variables of the Mac app.
    private static func replaceVariables(_ prompt: String, text: String, from: Language, to: Language) -> String {
        prompt
            .replacingOccurrences(of: "${{queryFromLanguage}}", with: from.rawValue)
            .replacingOccurrences(of: "${{queryTargetLanguage}}", with: to.rawValue)
            .replacingOccurrences(of: "${{queryText}}", with: text)
            .replacingOccurrences(of: "${{firstLanguage}}", with: Language.firstLanguage.rawValue)
    }
}

// MARK: - ChatMessage

struct ChatMessage: Codable, Equatable {
    let role: String
    let content: String
}
