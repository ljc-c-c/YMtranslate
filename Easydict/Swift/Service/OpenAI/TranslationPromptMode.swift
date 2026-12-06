//
//  TranslationPromptMode.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import Defaults
import Foundation

// MARK: - Notification.Name

extension Notification.Name {
    /// Posted on the main thread when the active translation prompt mode or mode list changes.
    static let translationPromptModeDidChange = Notification.Name("YMTranslationPromptModeDidChange")
}

// MARK: - PromptModeScope

/// Isolates prompt presets per AI capability (translation, polishing, summary, explain).
enum PromptModeScope: String, CaseIterable, Equatable {
    case translation
    case polishing
    case summary
    case explain

    // MARK: Lifecycle

    init(serviceType: ServiceType) {
        switch serviceType {
        case .polishing:
            self = .polishing
        case .summary:
            self = .summary
        case .explain:
            self = .explain
        default:
            self = .translation
        }
    }

    init(serviceTypeRawValue: String) {
        self.init(serviceType: ServiceType(rawValue: serviceTypeRawValue))
    }

    // MARK: Internal

    var modesKey: Defaults.Key<[TranslationPromptMode]> {
        switch self {
        case .translation:
            .translationPromptModes
        case .polishing:
            .polishingPromptModes
        case .summary:
            .summaryPromptModes
        case .explain:
            .explainPromptModes
        }
    }

    var activeModeIDKey: Defaults.Key<String> {
        switch self {
        case .translation:
            .activeTranslationPromptModeID
        case .polishing:
            .activePolishingPromptModeID
        case .summary:
            .activeSummaryPromptModeID
        case .explain:
            .activeExplainPromptModeID
        }
    }

    var builtInDefaults: [TranslationPromptMode] {
        switch self {
        case .translation:
            TranslationPromptMode.builtInDefaults
        case .polishing:
            TranslationPromptMode.polishingBuiltInDefaults
        case .summary:
            TranslationPromptMode.summaryBuiltInDefaults
        case .explain:
            TranslationPromptMode.explainBuiltInDefaults
        }
    }

    var defaultMode: TranslationPromptMode {
        builtInDefaults[0]
    }

    var defaultModeID: String {
        defaultMode.id
    }

    var sectionTitleKey: String {
        switch self {
        case .translation:
            "prompt_mode.section.title"
        case .polishing:
            "prompt_mode.polishing.title"
        case .summary:
            "prompt_mode.summary.title"
        case .explain:
            "prompt_mode.explain.title"
        }
    }

    var sectionFootnoteKey: String {
        switch self {
        case .translation:
            "prompt_mode.section.footnote"
        case .polishing:
            "prompt_mode.polishing.footnote"
        case .summary:
            "prompt_mode.summary.footnote"
        case .explain:
            "prompt_mode.explain.footnote"
        }
    }

    var userPromptPlaceholderKey: String {
        switch self {
        case .translation:
            "prompt_mode.field.user_prompt.placeholder"
        case .polishing:
            "prompt_mode.polishing.user_prompt.placeholder"
        case .summary:
            "prompt_mode.summary.user_prompt.placeholder"
        case .explain:
            "prompt_mode.explain.user_prompt.placeholder"
        }
    }

    func builtInDefault(for id: String) -> TranslationPromptMode? {
        builtInDefaults.first(where: { $0.id == id })
    }
}

// MARK: - TranslationPromptMode

/// A reusable prompt preset for LLM translation and AI tools (e.g. default, manga, academic, daily, concise, detailed, or user-created).
struct TranslationPromptMode: Codable, Identifiable, Equatable, Defaults.Serializable {
    // MARK: Lifecycle

    init(
        id: String = UUID().uuidString,
        name: String,
        systemPrompt: String,
        userPrompt: String = ""
    ) {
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
        static let daily = "daily"
        static let concise = "concise"
        static let detailed = "detailed"
    }

    static var builtInDefaults: [TranslationPromptMode] {
        [defaultMode, mangaMode, academicMode]
    }

    static var polishingBuiltInDefaults: [TranslationPromptMode] {
        [polishingDailyMode, polishingAcademicMode]
    }

    static var summaryBuiltInDefaults: [TranslationPromptMode] {
        [summaryDefaultMode]
    }

    static var explainBuiltInDefaults: [TranslationPromptMode] {
        [explainConciseMode, explainDetailedMode]
    }

    static var defaultMode: TranslationPromptMode {
        TranslationPromptMode(
            id: BuiltInID.default,
            name: "",
            systemPrompt: """
            You are a fluent translator. Translate the user's text into the requested target language. Match the original register and tone (natural and colloquial for comments or social posts, smooth and readable for articles), and handle idioms, slang, and proper nouns accurately. Output only the translation with no quotes or explanations.
            """,
            userPrompt: ""
        )
    }

    static var mangaMode: TranslationPromptMode {
        TranslationPromptMode(
            id: BuiltInID.manga,
            name: "",
            systemPrompt: """
            You are a manga translator. Translate the comic dialogue into natural, colloquial speech suitable for speech bubbles in the requested target language. Infer and repair minor OCR line-break or recognition artifacts from context, localize SFX concisely, and preserve character tone and emotion. If the input contains only symbols, punctuation, ellipses, numbers, or unrecognizable/garbled text with nothing meaningful to translate, do not explain, apologize, or comment—reply with nothing (leave your response empty, or "-" if a placeholder is required). Output only the translation with no quotes or notes.
            """,
            userPrompt: ""
        )
    }

    static var academicMode: TranslationPromptMode {
        TranslationPromptMode(
            id: BuiltInID.academic,
            name: "",
            systemPrompt: """
            You are an academic translator. Translate the text into formal, precise academic prose in the requested target language. Preserve technical terminology, mathematical notation, citations, and logical rigor without over-paraphrasing. Output only the translation with no quotes or commentary.
            """,
            userPrompt: ""
        )
    }

    static var polishingDailyMode: TranslationPromptMode {
        TranslationPromptMode(
            id: BuiltInID.daily,
            name: "",
            systemPrompt: """
            You are a text polishing editor. Rewrite the user's text in its original language so it reads naturally, clearly, and smoothly for everyday communication. Fix grammar and awkward phrasing using plain, accessible wording while preserving the original meaning and tone. Output only the polished text with no quotes or notes.
            """,
            userPrompt: ""
        )
    }

    static var polishingAcademicMode: TranslationPromptMode {
        TranslationPromptMode(
            id: BuiltInID.academic,
            name: "",
            systemPrompt: """
            You are an academic writing editor. Polish the user's text in its original language into formal, precise, and coherent academic prose. Improve grammar, conciseness, and logical flow while preserving original meaning, technical terms, and citations. Output only the polished text with no quotes or notes.
            """,
            userPrompt: ""
        )
    }

    static var summaryDefaultMode: TranslationPromptMode {
        TranslationPromptMode(
            id: BuiltInID.default,
            name: "",
            systemPrompt: """
            You summarize the user's text in the requested language. Capture the main points and key details accurately using simple, everyday words—avoid obscure or overly difficult vocabulary. Keep it concise and direct, with no personal opinions, preamble, or quotes. Output only the summary.
            """,
            userPrompt: ""
        )
    }

    static var explainConciseMode: TranslationPromptMode {
        TranslationPromptMode(
            id: BuiltInID.concise,
            name: "",
            systemPrompt: """
            You explain what the given text, term, code, error, slang, or concept is in the requested language. Use simple, everyday words and avoid obscure or overly technical vocabulary. Give a direct, easy-to-understand explanation in 2–4 short sentences covering what it is and what it does. Output only the explanation with no preamble or quotes.
            """,
            userPrompt: ""
        )
    }

    static var explainDetailedMode: TranslationPromptMode {
        TranslationPromptMode(
            id: BuiltInID.detailed,
            name: "",
            systemPrompt: """
            You explain what the given text, term, code, error, slang, or concept is in the requested language. Use plain, everyday language and avoid overly advanced or obscure words (if a technical term is needed, explain it simply). Clearly cover what it is, key facts or how it works, common context, and a brief example or practical tip when helpful. Stay well-organized and direct. Output only the explanation with no preamble or quotes.
            """,
            userPrompt: ""
        )
    }

    let id: String
    /// Empty string for built-in modes means "use the localized built-in title".
    var name: String
    var systemPrompt: String
    /// When empty, uses the compact default user message for the scope.
    var userPrompt: String

    var isBuiltIn: Bool {
        isBuiltIn(in: .translation)
    }

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        switch id {
        case BuiltInID.default:
            return String(localized: "prompt_mode.default.title")
        case BuiltInID.manga:
            return String(localized: "prompt_mode.manga.title")
        case BuiltInID.academic:
            return String(localized: "prompt_mode.academic.title")
        case BuiltInID.daily:
            return String(localized: "prompt_mode.daily.title")
        case BuiltInID.concise:
            return String(localized: "prompt_mode.concise.title")
        case BuiltInID.detailed:
            return String(localized: "prompt_mode.detailed.title")
        default:
            return String(localized: "prompt_mode.custom.untitled")
        }
    }

    static func builtInDefault(for id: String, scope: PromptModeScope = .translation) -> TranslationPromptMode? {
        scope.builtInDefault(for: id)
    }

    func isBuiltIn(in scope: PromptModeScope) -> Bool {
        scope.builtInDefault(for: id) != nil
    }
}

// MARK: - Defaults.Keys

extension Defaults.Keys {
    /// Shared list of translation prompt modes across LLM services.
    static let translationPromptModes = Key<[TranslationPromptMode]>(
        "YMTranslationPromptModes",
        default: TranslationPromptMode.builtInDefaults
    )

    /// Currently active translation prompt mode id.
    static let activeTranslationPromptModeID = Key<String>(
        "YMActiveTranslationPromptModeID",
        default: TranslationPromptMode.BuiltInID.default
    )

    /// Prompt modes for PolishingService.
    static let polishingPromptModes = Key<[TranslationPromptMode]>(
        "YMPolishingPromptModes",
        default: TranslationPromptMode.polishingBuiltInDefaults
    )

    /// Currently active polishing prompt mode id.
    static let activePolishingPromptModeID = Key<String>(
        "YMActivePolishingPromptModeID",
        default: TranslationPromptMode.BuiltInID.daily
    )

    /// Prompt modes for SummaryService.
    static let summaryPromptModes = Key<[TranslationPromptMode]>(
        "YMSummaryPromptModes",
        default: TranslationPromptMode.summaryBuiltInDefaults
    )

    /// Currently active summary prompt mode id.
    static let activeSummaryPromptModeID = Key<String>(
        "YMActiveSummaryPromptModeID",
        default: TranslationPromptMode.BuiltInID.default
    )

    /// Prompt modes for ExplainService.
    static let explainPromptModes = Key<[TranslationPromptMode]>(
        "YMExplainPromptModes",
        default: TranslationPromptMode.explainBuiltInDefaults
    )

    /// Currently active explain prompt mode id.
    static let activeExplainPromptModeID = Key<String>(
        "YMActiveExplainPromptModeID",
        default: TranslationPromptMode.BuiltInID.concise
    )

    /// Remembers the mode active before OCR auto-switched to manga so leaving manga OCR restores it.
    static let previousPromptModeIDBeforeMangaOCR = Key<String>(
        "YMPreviousPromptModeIDBeforeMangaOCR",
        default: ""
    )
}

// MARK: - TranslationPromptModeStore

/// Shared store for prompt modes, OCR manga linkage, and Objective-C access from result cards.
@objc(EZTranslationPromptModeStore)
@objcMembers
final class TranslationPromptModeStore: NSObject {
    // MARK: Internal

    static let didChangeNotificationName = Notification.Name.translationPromptModeDidChange.rawValue

    /// Guaranteed non-empty translation mode list with all built-in modes preserved in order.
    static var modes: [TranslationPromptMode] {
        modes(for: .translation)
    }

    static var activeModeID: String {
        activeModeID(for: .translation)
    }

    static var activeMode: TranslationPromptMode {
        activeMode(for: .translation)
    }

    static var currentTitle: String {
        currentTitle(for: .translation)
    }

    static var optionTitles: [String] {
        optionTitles(for: .translation)
    }

    static var optionIDs: [String] {
        optionIDs(for: .translation)
    }

    static func modes(for scope: PromptModeScope) -> [TranslationPromptMode] {
        var stored = Defaults[scope.modesKey]
        var changed = false
        if scope == .translation,
           let index = stored.firstIndex(where: { $0.id == TranslationPromptMode.BuiltInID.manga }),
           stored[index].userPrompt.isEmpty,
           legacyMangaSystemPrompts.contains(stored[index].systemPrompt) {
            stored[index] = TranslationPromptMode.mangaMode
            changed = true
        }
        let existingIDs = Set(stored.map(\.id))
        var missingBuiltIns: [TranslationPromptMode] = []
        for builtIn in scope.builtInDefaults where !existingIDs.contains(builtIn.id) {
            missingBuiltIns.append(builtIn)
        }
        if !missingBuiltIns.isEmpty {
            stored = missingBuiltIns + stored
            changed = true
        }
        if changed {
            Defaults[scope.modesKey] = stored
        }
        return stored
    }

    static func activeModeID(for scope: PromptModeScope) -> String {
        let current = Defaults[scope.activeModeIDKey]
        if modes(for: scope).contains(where: { $0.id == current }) {
            return current
        }
        return scope.defaultModeID
    }

    static func activeMode(for scope: PromptModeScope) -> TranslationPromptMode {
        let id = activeModeID(for: scope)
        return modes(for: scope).first(where: { $0.id == id }) ?? scope.defaultMode
    }

    static func currentTitle(for scope: PromptModeScope) -> String {
        activeMode(for: scope).displayName
    }

    static func optionTitles(for scope: PromptModeScope) -> [String] {
        modes(for: scope).map(\.displayName)
    }

    static func optionIDs(for scope: PromptModeScope) -> [String] {
        modes(for: scope).map(\.id)
    }

    @objc(activeModeIDForServiceType:)
    static func activeModeID(forServiceType serviceType: String) -> String {
        activeModeID(for: PromptModeScope(serviceTypeRawValue: serviceType))
    }

    @objc(currentTitleForServiceType:)
    static func currentTitle(forServiceType serviceType: String) -> String {
        currentTitle(for: PromptModeScope(serviceTypeRawValue: serviceType))
    }

    @objc(optionTitlesForServiceType:)
    static func optionTitles(forServiceType serviceType: String) -> [String] {
        optionTitles(for: PromptModeScope(serviceTypeRawValue: serviceType))
    }

    @objc(optionIDsForServiceType:)
    static func optionIDs(forServiceType serviceType: String) -> [String] {
        optionIDs(for: PromptModeScope(serviceTypeRawValue: serviceType))
    }

    /// Selects a translation mode manually (e.g. from the result card chip or settings) and notifies listeners.
    @objc(selectModeWithID:)
    static func selectMode(id: String) {
        selectMode(id: id, for: .translation)
    }

    @objc(selectModeWithID:forServiceType:)
    static func selectMode(id: String, forServiceType serviceType: String) {
        selectMode(id: id, for: PromptModeScope(serviceTypeRawValue: serviceType))
    }

    static func selectMode(id: String, for scope: PromptModeScope) {
        guard modes(for: scope).contains(where: { $0.id == id }) else { return }
        if scope == .translation {
            // Manual selection overrides any pending OCR auto-restore.
            Defaults[.previousPromptModeIDBeforeMangaOCR] = ""
        }
        guard Defaults[scope.activeModeIDKey] != id else { return }
        Defaults[scope.activeModeIDKey] = id
        postDidChange(scope: scope)
    }

    /// Auto-links with OCR mode: entering manga OCR switches to manga prompt; leaving restores the previous mode.
    static func syncWithOCRServiceChange(to ocrServiceID: String) {
        let isMangaOCR = ocrServiceID == LocalOCRModel.manga.serviceID
        let currentID = activeModeID(for: .translation)

        if isMangaOCR {
            guard currentID != TranslationPromptMode.BuiltInID.manga else { return }
            Defaults[.previousPromptModeIDBeforeMangaOCR] = currentID
            Defaults[.activeTranslationPromptModeID] = TranslationPromptMode.BuiltInID.manga
            postDidChange(scope: .translation)
            return
        }

        let previousID = Defaults[.previousPromptModeIDBeforeMangaOCR]
        guard !previousID.isEmpty else { return }
        Defaults[.previousPromptModeIDBeforeMangaOCR] = ""
        guard currentID == TranslationPromptMode.BuiltInID.manga else { return }

        let targetID = modes(for: .translation).contains(where: { $0.id == previousID })
            ? previousID
            : TranslationPromptMode.BuiltInID.default
        if targetID != currentID {
            Defaults[.activeTranslationPromptModeID] = targetID
            postDidChange(scope: .translation)
        }
    }

    static func updateMode(_ mode: TranslationPromptMode, for scope: PromptModeScope = .translation) {
        var list = modes(for: scope)
        if let index = list.firstIndex(where: { $0.id == mode.id }) {
            list[index] = mode
        } else {
            list.append(mode)
        }
        Defaults[scope.modesKey] = list
        postDidChange(scope: scope)
    }

    @discardableResult
    static func addCustomMode(for scope: PromptModeScope = .translation) -> TranslationPromptMode {
        var list = modes(for: scope)
        let customCount = list.filter { !$0.isBuiltIn(in: scope) }.count + 1
        let newMode = TranslationPromptMode(
            name: String(
                format: String(localized: "prompt_mode.custom.new_name_format"),
                customCount
            ),
            systemPrompt: scope.defaultMode.systemPrompt,
            userPrompt: ""
        )
        list.append(newMode)
        Defaults[scope.modesKey] = list
        postDidChange(scope: scope)
        return newMode
    }

    static func deleteMode(id: String, for scope: PromptModeScope = .translation) {
        guard scope.builtInDefault(for: id) == nil else { return }
        var list = modes(for: scope)
        list.removeAll { $0.id == id }
        Defaults[scope.modesKey] = list
        if Defaults[scope.activeModeIDKey] == id {
            Defaults[scope.activeModeIDKey] = scope.defaultModeID
        }
        if scope == .translation, Defaults[.previousPromptModeIDBeforeMangaOCR] == id {
            Defaults[.previousPromptModeIDBeforeMangaOCR] = ""
        }
        postDidChange(scope: scope)
    }

    static func resetBuiltInMode(id: String, for scope: PromptModeScope = .translation) {
        guard let builtIn = scope.builtInDefault(for: id) else { return }
        updateMode(builtIn, for: scope)
    }

    // MARK: Private

    private static let legacyMangaSystemPrompts: Set<String> = [
        "You are a manga translator. Translate the comic dialogue into natural, colloquial speech suitable for speech bubbles in the requested target language. Infer and repair minor OCR line-break or recognition artifacts from context, localize SFX concisely, and preserve character tone and emotion. Output only the translation with no quotes or notes.",
    ]

    private static func postDidChange(scope: PromptModeScope) {
        DispatchQueue.main.async {
            NotificationCenter.default.post(
                name: .translationPromptModeDidChange,
                object: nil,
                userInfo: ["scope": scope.rawValue]
            )
        }
    }
}
