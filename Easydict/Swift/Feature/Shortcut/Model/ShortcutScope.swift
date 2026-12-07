//
//  ShortcutScope.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import Defaults
import SwiftUI

// MARK: - ShortcutScope

/// Tabs of the shortcut settings page.
enum ShortcutScope: String, CaseIterable, Identifiable {
    case translate
    case ocr
    case inApp

    // MARK: Internal

    var id: String { rawValue }

    var titleKey: LocalizedStringKey {
        switch self {
        case .translate: "setting.shortcut.scope.translate"
        case .ocr: "setting.shortcut.scope.ocr"
        case .inApp: "setting.shortcut.scope.in_app"
        }
    }

    var hintKey: LocalizedStringKey {
        switch self {
        case .ocr, .translate: "setting.shortcut.scope.global_hint"
        case .inApp: "setting.shortcut.scope.in_app_hint"
        }
    }

    var glyph: SettingGlyph {
        switch self {
        case .translate: .translate
        case .ocr: .textScan
        case .inApp: .pageWindow
        }
    }

    var tint: SettingTint {
        switch self {
        case .translate: .blue
        case .ocr: .green
        case .inApp: .purple
        }
    }

    /// Cards of this tab, grouped by what the actions do.
    var groups: [ShortcutGroup] {
        switch self {
        case .translate:
            [
                .init(
                    id: "lookup",
                    titleKey: "setting.shortcut.group.lookup",
                    tint: .blue,
                    actions: [
                        .selectTranslate, .inputTranslate, .snipTranslate, .mangaTranslation, .pasteboardTranslate,
                        .showMiniWindow, .toggleAutoSelectText,
                    ]
                ),
                .init(
                    id: "replace",
                    titleKey: "setting.shortcut.group.replace",
                    tint: .purple,
                    actions: [.translateAndReplace, .polishAndReplace]
                ),
            ]
        case .ocr:
            [
                .init(
                    id: "ocr",
                    titleKey: "setting.shortcut.group.ocr",
                    tint: .green,
                    actions: [.screenshotOCR, .silentScreenshotOCR, .pasteboardOCR, .showOCRWindow]
                ),
            ]
        case .inApp:
            [
                .init(
                    id: "editing",
                    titleKey: "setting.shortcut.group.editing",
                    tint: .peach,
                    actions: [.focus, .clearInput, .clearAll, .copy, .copyFirstResult]
                ),
                .init(
                    id: "control",
                    titleKey: "setting.shortcut.group.control",
                    tint: .teal,
                    actions: [.play, .retry, .toggle, .pin, .hide, .increaseFontSize, .decreaseFontSize]
                ),
                .init(
                    id: "open_in",
                    titleKey: "setting.shortcut.group.open_in",
                    tint: .indigo,
                    actions: [.google, .eudic, .appleDic]
                ),
            ]
        }
    }
}

// MARK: - ShortcutGroup

struct ShortcutGroup: Identifiable {
    let id: String
    let titleKey: LocalizedStringKey
    let tint: SettingTint
    let actions: [ShortcutAction]
}

extension ShortcutAction {
    /// Icon of the action in the settings window.
    var glyph: SettingGlyph {
        switch self {
        case .inputTranslate: .scInputTranslate
        case .snipTranslate: .scSnipTranslate
        case .mangaTranslation: .booksInfo
        case .selectTranslate: .scSelectTranslate
        case .toggleAutoSelectText: .queryIcon
        case .showMiniWindow: .scMiniWindow
        case .pasteboardTranslate: .scPasteTranslate
        case .polishAndReplace: .scPolishReplace
        case .translateAndReplace: .scTranslateReplace
        case .silentScreenshotOCR: .scSilentOCR
        case .screenshotOCR: .scScreenshotOCR
        case .pasteboardOCR: .scPasteOCR
        case .showOCRWindow: .scOCRWindow
        case .clearInput: .clearInput
        case .clearAll: .scClearAll
        case .copy: .scCopy
        case .copyFirstResult: .scCopyResult
        case .focus: .scFocus
        case .play: .scPlay
        case .retry: .scRetry
        case .toggle: .scToggleLang
        case .pin: .pinWindow
        case .hide: .hideMain
        case .increaseFontSize: .scFontUp
        case .decreaseFontSize: .scFontDown
        case .google: .linkGoogle
        case .eudic: .linkEudic
        case .appleDic: .linkDictionary
        }
    }

    var hasAssignedShortcut: Bool {
        guard let defaultsKey else { return false }
        return Defaults[defaultsKey] != nil
    }
}
