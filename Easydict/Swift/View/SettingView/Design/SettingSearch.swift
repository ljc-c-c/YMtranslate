//
//  SettingSearch.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import Foundation

// MARK: - SettingSearchEntry

/// One thing that can be found from the sidebar search field.
struct SettingSearchEntry: Identifiable {
    // MARK: Lifecycle

    init(
        _ page: SettingPage,
        _ glyph: SettingGlyph,
        _ key: String,
        servicePage: ServiceTab.Page? = nil,
        shortcutScope: ShortcutScope? = nil,
        isPage: Bool = false
    ) {
        self.page = page
        self.glyph = glyph
        self.key = key
        self.servicePage = servicePage
        self.shortcutScope = shortcutScope
        self.isPage = isPage
    }

    // MARK: Internal

    let page: SettingPage
    let glyph: SettingGlyph
    /// String Catalog key of the title.
    let key: String
    let servicePage: ServiceTab.Page?
    let shortcutScope: ShortcutScope?
    let isPage: Bool

    var id: String { "\(page.rawValue).\(key)" }
}

extension SettingSearchEntry {
    /// Everything searchable, in sidebar order.
    static func catalog() -> [SettingSearchEntry] {
        let pages = SettingPage.allCases.map { SettingSearchEntry($0, $0.glyph, $0.titleCatalogKey, isPage: true) }
        let shortcuts = ShortcutScope.allCases.flatMap { scope in
            scope.groups.flatMap(\.actions).map { action in
                SettingSearchEntry(.shortcut, action.glyph, action.localizedStringKey(), shortcutScope: scope)
            }
        }
        return pages + general + query + selection + window + others + shortcuts
    }

    private static var general: [SettingSearchEntry] {
        [
            .init(.general, .firstLanguage, "setting.general.language.first_language"),
            .init(.general, .secondLanguage, "setting.general.language.second_language"),
            .init(.general, .detectLanguage, "setting.general.language.language_detect_optimize"),
            .init(.general, .globe, "setting.general.language"),
            .init(.general, .appearance, "setting.general.appearance.light_dark_appearance"),
            .init(.general, .preview, "setting.general.appearance.theme"),
            .init(.general, .markdown, "setting.general.display.enable_markdown_rendering"),
            .init(.general, .fontSize, "setting.general.font.font_size.label"),
            .init(.general, .launch, "launch_at_startup"),
            .init(.general, .autoUpdate, "update.auto_check"),
            .init(.about, .checkUpdate, "update.check_now"),
            .init(.general, .menuBarHide, "hide_menu_bar_icon"),
            .init(.general, .menuBarIcon, "modify_menubar_icon"),
        ]
    }

    private static var query: [SettingSearchEntry] {
        [
            .init(.query, .autoQuerySelected, "auto_query_selected_text"),
            .init(.query, .autoQueryOCR, "auto_query_ocr_text"),
            .init(.query, .autoQueryPasted, "auto_query_pasted_text"),
            .init(.query, .autoQueryTyping, "auto_query_when_text_changed"),
            .init(.query, .autoPlay, "setting.general.voice.auto_play_word_audio"),
            .init(.query, .pronunciation, "setting.general.voice.english_pronunciation"),
            .init(.query, .clearInput, "clear_input_when_translating"),
            .init(.query, .keepResult, "keep_prev_result_when_selected_text_is_empty"),
            .init(.query, .selectOnActivate, "select_query_text_when_window_activate"),
            .init(.query, .autoCopySelected, "auto_copy_selected_text"),
            .init(.query, .autoCopyOCR, "auto_copy_ocr_text"),
            .init(.query, .autoCopyResult, "auto_copy_first_translated_text"),
            .init(.query, .newline, "setting.advance.automatically_replace_newline_with_space"),
            .init(.query, .codeComment, "setting.advance.automatically_remove_code_comment_symbols"),
            .init(.query, .splitWords, "setting.advance.automatically_split_words"),
            .init(.query, .classical, "setting.advance.min_classical_chinese_text_detect_length"),
        ]
    }

    private static var selection: [SettingSearchEntry] {
        [
            .init(.selection, .queryIcon, "setting.advance.auto_show_query_icon"),
            .init(.selection, .clickQuery, "setting.advance.click_icon_query_info"),
            .init(.selection, .forceGetText, "setting.advance.enable_force_get_selected_text"),
            .init(.selection, .forceGetType, "setting.advance.force_get_selected_text_type"),
            .init(.selection, .appleScript, "setting.advance.prefer_applescript_api"),
            .init(.selection, .compatReplace, "setting.advance.enable_compatibility_replace"),
            .init(.selection, .selectAll, "setting.advance.auto_select_all_text_field_text"),
            .init(.selection, .booksInfo, "setting.advance.enable_remove_books_excerpt_info"),
            .init(.ocr, .youdaoOCR, "setting.advance.enable_youdao_ocr"),
            .init(.ocr, .ocrNormalize, "setting.advance.enable_ocr_text_normalization"),
            .init(.ocr, .ocrMenu, "setting.advance.show_ocr_menu_items"),
            .init(.ocr, .tipLayer, "setting.advance.hide_screenshot_tip_layer"),
        ]
    }

    private static var window: [SettingSearchEntry] {
        [
            .init(.window, .mouseWindow, "setting.advance.window.mouse_select_translate_window_type"),
            .init(.window, .keyboardWindow, "setting.advance.window.shortcut_select_translate_window_type"),
            .init(.window, .fixedPosition, "setting.advance.window.fixed_window_position"),
            .init(.window, .followMouse, "setting.advance.window.ocr_window_follows_mouse"),
            .init(.window, .miniPosition, "setting.advance.window.mini_window_position"),
            .init(.window, .pinWindow, "setting.advance.pin_window_when_showing"),
            .init(.window, .fadeHover, "setting.advance.window.pinned_window_fades_on_hover"),
            .init(.window, .hideMain, "setting.advance.hide_main_window"),
            .init(.window, .maxHeight, "setting.advance.window.max_height_percentage"),
            .init(.window, .linkGoogle, "show_google_quick_link"),
            .init(.window, .linkEudic, "show_eudic_quick_link"),
            .init(.window, .linkDictionary, "show_apple_dictionary_quick_link"),
            .init(.window, .linkSettings, "show_setting_quick_link"),
        ]
    }

    private static var others: [SettingSearchEntry] {
        [
            .init(.service, .translate, "service_page.translation", servicePage: .translation),
            .init(.service, .textScan, "service_page.ocr", servicePage: .ocr),
            .init(.mangaTranslation, .textScan, "setting.manga.ocr"),
            .init(.mangaTranslation, .translate, "setting.manga.service"),
            .init(.mangaTranslation, .translate, "setting.manga.secondary_service"),
            .init(.mangaTranslation, .deck, "setting.manga.concurrency"),
            .init(.mangaTranslation, .pageQuery, "setting.manga.prompt"),
            .init(.service, .speech, "service_page.tts", servicePage: .tts),
            .init(.service, .youdaoVoice, "setting.advance.prefer_youdao_tts_for_english_word", servicePage: .tts),
            .init(.favorites, .history, "history.tab"),
            .init(.vocabulary, .anki, "setting.advance.header.anki_connect"),
            .init(.vocabulary, .notebook, "setting.advance.vocabulary_notebook"),
            .init(.vocabulary, .folder, "setting.advance.vocabulary_notebook_directory"),
            .init(.privacy, .statement, "privacy_statement"),
            .init(.privacy, .localSave, "setting.privacy.local_auto_save"),
            .init(.advanced, .beta, "setting.advance.enable_beta_feature"),
            .init(.advanced, .httpServer, "setting.advance.enable_http_server"),
            .init(.advanced, .httpPort, "setting.advance.http_port"),
        ]
    }
}

// MARK: - SettingSearchIndex

/// Matches titles in the interface language, in English, and by pinyin or pinyin initials.
/// Built on the first search and rebuilt only when the interface language changes.
final class SettingSearchIndex {
    // MARK: Internal

    struct Match: Identifiable {
        let entry: SettingSearchEntry
        let title: String

        var id: String { entry.id }
    }

    func matches(for query: String) -> [Match] {
        let needle = normalize(query)
        guard !needle.isEmpty else { return [] }
        rebuildIfNeeded()
        return Array(records.lazy.filter { record in
            record.haystacks.contains { $0.contains(needle) }
        }.map(\.match).prefix(40))
    }

    // MARK: Private

    private struct Record {
        let match: Match
        let haystacks: [String]
    }

    private var language: String?
    private var records: [Record] = []

    private func rebuildIfNeeded() {
        let current = I18nHelper.shared.localizeCode
        guard language != current else { return }
        language = current

        let localized = I18nHelper.shared.localizedBundle
        let english = Bundle.main.path(forResource: "en", ofType: "lproj").flatMap { Bundle(path: $0) } ?? .main
        records = SettingSearchEntry.catalog().map { entry in
            let title = localized.localizedString(forKey: entry.key, value: nil, table: nil)
            let englishTitle = english.localizedString(forKey: entry.key, value: nil, table: nil)
            var haystacks = [normalize(title), normalize(englishTitle)]
            if let latin = title.applyingTransform(.toLatin, reverse: false), latin != title {
                haystacks.append(normalize(latin))
                haystacks.append(normalize(String(latin.split(separator: " ").compactMap(\.first))))
            }
            return Record(match: Match(entry: entry, title: title), haystacks: haystacks)
        }
    }

    private func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .filter { !$0.isWhitespace }
    }
}
