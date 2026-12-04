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

// MARK: - TranslationPromptMode

/// A reusable prompt preset for LLM translation (e.g. default, manga, academic, or user-created).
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
            """,
            userPrompt: ""
        )
    }

    static var mangaMode: TranslationPromptMode {
        TranslationPromptMode(
            id: BuiltInID.manga,
            name: "",
            systemPrompt: """
            You are a manga translator. Translate the comic dialogue into natural, colloquial speech suitable for speech bubbles in the requested target language. Infer and repair minor OCR line-break or recognition artifacts from context, localize SFX concisely, and preserve character tone and emotion. Output only the translation with no quotes or notes.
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

    let id: String
    /// Empty string for built-in modes means "use the localized built-in title".
    var name: String
    var systemPrompt: String
    /// When empty, uses the compact default user message (`Translate from <source> to <target>:\n\n<text>`).
    var userPrompt: String

    var isBuiltIn: Bool {
        Self.builtInDefault(for: id) != nil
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
        default:
            return String(localized: "prompt_mode.custom.untitled")
        }
    }

    static func builtInDefault(for id: String) -> TranslationPromptMode? {
        switch id {
        case BuiltInID.default:
            defaultMode
        case BuiltInID.manga:
            mangaMode
        case BuiltInID.academic:
            academicMode
        default:
            nil
        }
    }
}

// MARK: - Defaults.Keys

extension Defaults.Keys {
    /// Shared list of translation prompt modes across LLM services.
    static let translationPromptModes = Key<[TranslationPromptMode]>(
        "YMTranslationPromptModes",
        default: TranslationPromptMode.builtInDefaults
    )

    /// Currently active prompt mode id.
    static let activeTranslationPromptModeID = Key<String>(
        "YMActiveTranslationPromptModeID",
        default: TranslationPromptMode.BuiltInID.default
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

    /// Guaranteed non-empty mode list with all three built-in modes preserved in order.
    static var modes: [TranslationPromptMode] {
        var stored = Defaults[.translationPromptModes]
        let existingIDs = Set(stored.map(\.id))
        var missingBuiltIns: [TranslationPromptMode] = []
        for builtIn in TranslationPromptMode.builtInDefaults where !existingIDs.contains(builtIn.id) {
            missingBuiltIns.append(builtIn)
        }
        if !missingBuiltIns.isEmpty {
            stored = missingBuiltIns + stored
            Defaults[.translationPromptModes] = stored
        }
        return stored
    }

    static var activeModeID: String {
        let current = Defaults[.activeTranslationPromptModeID]
        if modes.contains(where: { $0.id == current }) {
            return current
        }
        return TranslationPromptMode.BuiltInID.default
    }

    static var activeMode: TranslationPromptMode {
        let id = activeModeID
        return modes.first(where: { $0.id == id }) ?? .defaultMode
    }

    static var currentTitle: String {
        activeMode.displayName
    }

    static var optionTitles: [String] {
        modes.map(\.displayName)
    }

    static var optionIDs: [String] {
        modes.map(\.id)
    }

    /// Selects a mode manually (e.g. from the result card chip or settings) and notifies listeners.
    @objc(selectModeWithID:)
    static func selectMode(id: String) {
        guard modes.contains(where: { $0.id == id }) else { return }
        // Manual selection overrides any pending OCR auto-restore.
        Defaults[.previousPromptModeIDBeforeMangaOCR] = ""
        guard Defaults[.activeTranslationPromptModeID] != id else { return }
        Defaults[.activeTranslationPromptModeID] = id
        postDidChange()
    }

    /// Auto-links with OCR mode: entering manga OCR switches to manga prompt; leaving restores the previous mode.
    static func syncWithOCRServiceChange(to ocrServiceID: String) {
        let isMangaOCR = ocrServiceID == LocalOCRModel.manga.serviceID
        let currentID = activeModeID

        if isMangaOCR {
            guard currentID != TranslationPromptMode.BuiltInID.manga else { return }
            Defaults[.previousPromptModeIDBeforeMangaOCR] = currentID
            Defaults[.activeTranslationPromptModeID] = TranslationPromptMode.BuiltInID.manga
            postDidChange()
            return
        }

        let previousID = Defaults[.previousPromptModeIDBeforeMangaOCR]
        guard !previousID.isEmpty else { return }
        Defaults[.previousPromptModeIDBeforeMangaOCR] = ""
        guard currentID == TranslationPromptMode.BuiltInID.manga else { return }

        let targetID = modes.contains(where: { $0.id == previousID })
            ? previousID
            : TranslationPromptMode.BuiltInID.default
        if targetID != currentID {
            Defaults[.activeTranslationPromptModeID] = targetID
            postDidChange()
        }
    }

    static func updateMode(_ mode: TranslationPromptMode) {
        var list = modes
        if let index = list.firstIndex(where: { $0.id == mode.id }) {
            list[index] = mode
        } else {
            list.append(mode)
        }
        Defaults[.translationPromptModes] = list
        postDidChange()
    }

    @discardableResult
    static func addCustomMode() -> TranslationPromptMode {
        var list = modes
        let customCount = list.filter { !$0.isBuiltIn }.count + 1
        let newMode = TranslationPromptMode(
            name: String(
                format: String(localized: "prompt_mode.custom.new_name_format"),
                customCount
            ),
            systemPrompt: TranslationPromptMode.defaultMode.systemPrompt,
            userPrompt: ""
        )
        list.append(newMode)
        Defaults[.translationPromptModes] = list
        postDidChange()
        return newMode
    }

    static func deleteMode(id: String) {
        guard TranslationPromptMode.builtInDefault(for: id) == nil else { return }
        var list = modes
        list.removeAll { $0.id == id }
        Defaults[.translationPromptModes] = list
        if Defaults[.activeTranslationPromptModeID] == id {
            Defaults[.activeTranslationPromptModeID] = TranslationPromptMode.BuiltInID.default
        }
        if Defaults[.previousPromptModeIDBeforeMangaOCR] == id {
            Defaults[.previousPromptModeIDBeforeMangaOCR] = ""
        }
        postDidChange()
    }

    static func resetBuiltInMode(id: String) {
        guard let builtIn = TranslationPromptMode.builtInDefault(for: id) else { return }
        updateMode(builtIn)
    }

    // MARK: Private

    private static func postDidChange() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .translationPromptModeDidChange, object: nil)
        }
    }
}
