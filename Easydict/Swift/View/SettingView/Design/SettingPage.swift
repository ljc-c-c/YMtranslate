//
//  SettingPage.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import SwiftUI

// MARK: - SettingPage

/// Pages of the settings sidebar.
enum SettingPage: String, CaseIterable, Identifiable {
    case general
    case service
    case plugins
    case shortcut
    case query
    case selection
    case ocr
    case mangaTranslation
    case window
    case favorites
    case vocabulary
    case disabledApps
    case privacy
    case advanced
    case about

    // MARK: Internal

    var id: String { rawValue }

    /// String Catalog key of the title, also used to search by title.
    var titleCatalogKey: String {
        switch self {
        case .general: "setting_general"
        case .service: "service"
        case .plugins: "plugin.page.title"
        case .shortcut: "shortcut"
        case .query: "setting.sidebar.query"
        case .selection: "setting.sidebar.selection"
        case .ocr: "setting.sidebar.ocr"
        case .mangaTranslation: "setting.manga.title"
        case .window: "setting.sidebar.window"
        case .favorites: "favorites.tab"
        case .vocabulary: "setting.sidebar.vocabulary"
        case .disabledApps: "disabled_app_list"
        case .privacy: "privacy"
        case .advanced: "advanced"
        case .about: "setting.about"
        }
    }

    var titleKey: LocalizedStringKey {
        LocalizedStringKey(titleCatalogKey)
    }

    var subtitleKey: LocalizedStringKey {
        switch self {
        case .general: "setting.page.general.subtitle"
        case .service: "setting.page.service.subtitle"
        case .plugins: "setting.page.plugins.subtitle"
        case .shortcut: "setting.page.shortcut.subtitle"
        case .query: "setting.page.query.subtitle"
        case .selection: "setting.page.selection.subtitle"
        case .ocr: "setting.page.ocr.subtitle"
        case .mangaTranslation: "setting.manga.subtitle"
        case .window: "setting.page.window.subtitle"
        case .favorites: "setting.page.favorites.subtitle"
        case .vocabulary: "setting.page.vocabulary.subtitle"
        case .disabledApps: "setting.page.disabled_apps.subtitle"
        case .privacy: "setting.page.privacy.subtitle"
        case .advanced: "setting.page.advanced.subtitle"
        case .about: "setting.page.about.subtitle"
        }
    }

    var glyph: SettingGlyph {
        switch self {
        case .general: .pageGeneral
        case .service: .pageService
        case .plugins: .pagePlugins
        case .shortcut: .pageShortcut
        case .query: .pageQuery
        case .selection: .pageSelection
        case .ocr: .pageOCR
        case .mangaTranslation: .booksInfo
        case .window: .pageWindow
        case .favorites: .pageFavorites
        case .vocabulary: .pageVocabulary
        case .disabledApps: .pageDisabled
        case .privacy: .pagePrivacy
        case .advanced: .pageAdvanced
        case .about: .pageAbout
        }
    }

    var tint: SettingTint {
        switch self {
        case .advanced, .general: .slate
        case .service: .blue
        case .plugins: .pink
        case .shortcut: .indigo
        case .query: .peach
        case .selection: .purple
        case .ocr: .green
        case .mangaTranslation: .indigo
        case .window: .teal
        case .favorites: .amber
        case .vocabulary: .cocoa
        case .disabledApps: .red
        case .privacy: .cyan
        case .about: .peach
        }
    }
}

// MARK: - SettingPageGroup

/// A titled block of the sidebar.
struct SettingPageGroup: Identifiable {
    static let sidebar: [SettingPageGroup] = [
        .init(id: "basics", titleKey: "setting.sidebar.group.basics", pages: [.general, .service, .plugins, .shortcut]),
        .init(
            id: "interaction",
            titleKey: "setting.sidebar.group.interaction",
            pages: [.query, .selection, .ocr, .mangaTranslation, .window]
        ),
        .init(
            id: "content",
            titleKey: "setting.sidebar.group.content",
            pages: [.favorites, .vocabulary, .disabledApps, .privacy]
        ),
        .init(id: "more", titleKey: "setting.sidebar.group.more", pages: [.advanced, .about]),
    ]

    let id: String
    let titleKey: LocalizedStringKey
    let pages: [SettingPage]
}

// MARK: - SettingRoute

/// Where the settings window is, including targets inside a page.
struct SettingRoute {
    var page: SettingPage = .general
    var servicePage: ServiceTab.Page?
    var shortcutScope: ShortcutScope?
    var focus: SettingGlyph?
    /// Bumped for programmatic navigation, including jumps within the current page.
    var revision = 0
    var revealsSelection = false
    var animatesEntrance = false
}
