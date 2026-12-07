//
//  GeneralTab.swift
//  Easydict
//
//  Created by Kyle on 2023/12/29.
//  Copyright © 2023 izual. All rights reserved.
//

import Defaults
import LaunchAtLogin
import SFSafeSymbols
import SwiftUI

// MARK: - GeneralTab

struct GeneralTab: View {
    // MARK: Internal

    var body: some View {
        SettingPageScaffold(page: .general) {
            languageCard
            interfaceCard
            fontCard
            startupCard
        }
        .alert("hide_menu_bar_icon", isPresented: $showRefuseAlert) {
            Button("ok") {
                showRefuseAlert = false
            }
        } message: {
            Text("refuse_hide_menu_bar_icon_msg")
        }
        .alert("hide_menu_bar_icon", isPresented: $showHideMenuBarIconAlert) {
            HStack {
                Button("ok") {
                    showHideMenuBarIconAlert = false
                }
                Button("cancel") {
                    Defaults[.hideMenuBarIcon] = false
                }
            }
        } message: {
            Text("hide_menu_bar_icon_msg")
        }
        .onAppear {
            launchesAtLogin = LaunchAtLogin.isEnabled
        }
    }

    // MARK: Private

    // App setting
    @EnvironmentObject private var languageState: LanguageState
    @Environment(\.settingFeedback) private var feedback
    @State private var showRefuseAlert = false
    @State private var showHideMenuBarIconAlert = false
    @State private var launchesAtLogin = LaunchAtLogin.isEnabled

    @ObservedObject private var updater = AppUpdater.shared

    // Query language
    @Default(.languageDetectOptimize) private var languageDetectOptimize

    @Default(.appearanceType) private var appearanceType
    @Default(.appTheme) private var appTheme
    @Default(.hideMenuBarIcon) private var hideMenuBarIcon
    @Default(.selectedMenuBarIcon) private var selectedMenuBarIcon
    @Default(.fontSizeOptionIndex) private var fontSizeOptionIndex
    @Default(.enableMarkdownRendering) private var enableMarkdownRendering

    private var shortcutsHaveSetuped: Bool {
        Defaults[.inputShortcut] != nil || Defaults[.selectionShortcut] != nil
    }

    private var previewFontScale: CGFloat {
        let sizes = MyConfiguration.shared.fontSizes
        return sizes[max(0, min(Int(fontSizeOptionIndex), sizes.count - 1))]
    }

    private var languageCard: some View {
        SettingCard(title: "setting.general.query_language.header", order: 1) {
            FirstAndSecondLanguageSettingView()
            SettingDivider()
            SettingPickerRow(
                glyph: .detectLanguage,
                tint: .purple,
                title: "setting.general.language.language_detect_optimize",
                selection: $languageDetectOptimize
            ) {
                ForEach(LanguageDetectOptimize.allCases, id: \.rawValue) { option in
                    Text(option.localizedStringResource)
                        .tag(option)
                }
            }
        }
    }

    private var interfaceCard: some View {
        SettingCard(title: "setting.general.card.interface", order: 2) {
            SettingPickerRow(
                glyph: .globe,
                tint: .blue,
                title: "setting.general.language",
                selection: $languageState.language
            ) {
                ForEach(LanguageState.LanguageType.selectable, id: \.rawValue) { language in
                    Text(language.name)
                        .tag(language)
                }
            }
            SettingDivider()
            SettingRow(glyph: .appearance, tint: .indigo, title: "setting.general.appearance.light_dark_appearance") {
                HStack(spacing: 10) {
                    ForEach(AppearanceType.allCases, id: \.rawValue) { option in
                        SettingChoiceTile(
                            isSelected: appearanceType == option,
                            title: Text(verbatim: option.title),
                            accessibilityTitle: Text(verbatim: option.title)
                        ) {
                            select(appearance: option)
                        } preview: {
                            AppearanceThumbnail(type: option)
                        }
                    }
                }
            }
            SettingDivider()
            SettingRow(
                glyph: .preview,
                tint: .peach,
                title: "setting.general.appearance.theme",
                subtitle: "setting.general.appearance.theme.subtitle"
            ) {
                HStack(spacing: 10) {
                    ForEach(AppTheme.allCases, id: \.rawValue) { option in
                        SettingChoiceTile(
                            isSelected: appTheme == option,
                            title: Text(verbatim: option.title),
                            accessibilityTitle: Text(verbatim: option.title)
                        ) {
                            select(appTheme: option)
                        } preview: {
                            AppThemeThumbnail(theme: option)
                        }
                    }
                }
            }
            SettingDivider()
            SettingToggleRow(
                glyph: .markdown,
                tint: .teal,
                title: "setting.general.display.enable_markdown_rendering",
                subtitle: "setting.general.display.enable_markdown_rendering.description",
                isOn: $enableMarkdownRendering
            )
        }
    }

    private var fontCard: some View {
        SettingCard(
            title: "setting.general.font.header",
            footer: "hints_keyboard_shortcuts_font_size",
            order: 3
        ) {
            let bindingFontSize = Binding<Double>(
                get: {
                    Double(fontSizeOptionIndex)
                },
                set: { newValue in
                    let index = UInt(newValue)
                    guard index != fontSizeOptionIndex else { return }
                    fontSizeOptionIndex = index
                    feedback?.show(.updated, title: Text("setting.general.font.font_size.label"))
                }
            )
            SettingRow(glyph: .fontSize, tint: .peach, title: "setting.general.font.font_size.label") {
                Slider(value: bindingFontSize, in: 0.0 ... 4.0, step: 1) {
                    Text("setting.general.font.font_size.label")
                } minimumValueLabel: {
                    Text("small")
                        .font(.system(size: 10))
                } maximumValueLabel: {
                    Text("large")
                        .font(.system(size: 14))
                }
                .labelsHidden()
                .frame(width: 260)
            }
            SettingDivider()
            Text("setting.general.font.preview_sample")
                .font(.system(size: 13 * previewFontScale))
                .frame(maxWidth: .infinity, minHeight: 46)
                .padding(.horizontal, 14)
                .animation(SettingMotion.spring, value: previewFontScale)
        }
    }

    private var startupCard: some View {
        SettingCard(title: "setting.general.card.system", order: 4) {
            SettingToggleRow(
                glyph: .launch,
                tint: .green,
                title: "launch_at_startup",
                isOn: Binding(get: { launchesAtLogin }, set: setLaunchAtLogin),
                showsFeedback: false
            )
            SettingDivider()
            if updater.isAvailable {
                SettingToggleRow(
                    glyph: .autoUpdate,
                    tint: .blue,
                    title: "update.auto_check",
                    subtitle: "update.auto_check.subtitle",
                    isOn: Binding(
                        get: { updater.automaticallyChecksForUpdates },
                        set: { updater.automaticallyChecksForUpdates = $0 }
                    )
                )
                SettingDivider()
            }
            SettingToggleRow(
                glyph: .menuBarHide,
                tint: .red,
                title: "hide_menu_bar_icon",
                isOn: $hideMenuBarIcon.didSet(execute: { state in
                    if state {
                        // user is not set input shortcut and selection shortcut not allow hide menu bar
                        if !shortcutsHaveSetuped {
                            Defaults[.hideMenuBarIcon] = false
                            showRefuseAlert = true
                        } else {
                            showHideMenuBarIconAlert = true
                        }
                    }
                }),
                showsFeedback: false
            )
            SettingDivider()
            SettingRow(glyph: .menuBarIcon, tint: .slate, title: "modify_menubar_icon") {
                HStack(spacing: 10) {
                    ForEach(MenuBarIconType.allCases) { option in
                        SettingChoiceTile(
                            isSelected: selectedMenuBarIcon == option,
                            accessibilityTitle: Text("modify_menubar_icon")
                        ) {
                            select(menuBarIcon: option)
                        } preview: {
                            ZStack {
                                Color.primary.opacity(0.05)
                                Image(option.rawValue)
                                    .renderingMode(.template)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 22, height: 22)
                            }
                        }
                    }
                }
            }
        }
    }

    private func select(appearance: AppearanceType) {
        guard appearance != appearanceType else { return }
        appearanceType = appearance
        feedback?.show(.updated, title: Text("setting.general.appearance.light_dark_appearance"))
    }

    private func select(appTheme option: AppTheme) {
        guard option != appTheme else { return }
        AppThemeHelper.shared.updateAppTheme(option)
        feedback?.show(.updated, title: Text("setting.general.appearance.theme"))
    }

    private func select(menuBarIcon: MenuBarIconType) {
        guard menuBarIcon != selectedMenuBarIcon else { return }
        selectedMenuBarIcon = menuBarIcon
        feedback?.show(.updated, title: Text("modify_menubar_icon"))
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        LaunchAtLogin.isEnabled = enabled
        // Read back: registration can be refused by the system.
        launchesAtLogin = LaunchAtLogin.isEnabled
        feedback?.show(launchesAtLogin ? .enabled : .disabled, title: Text("launch_at_startup"))
    }
}

#Preview {
    GeneralTab()
}

// MARK: - AppearanceThumbnail

/// Tiny window drawing for the light, dark and follow-system choices.
private struct AppearanceThumbnail: View {
    // MARK: Internal

    let type: AppearanceType

    var body: some View {
        switch type {
        case .light:
            miniWindow(isDark: false)
        case .dark:
            miniWindow(isDark: true)
        case .followSystem:
            HStack(spacing: 0) {
                miniWindow(isDark: false)
                    .frame(width: 31, alignment: .leading)
                    .clipped()
                miniWindow(isDark: true)
                    .frame(width: 31, alignment: .trailing)
                    .clipped()
            }
        }
    }

    // MARK: Private

    private func miniWindow(isDark: Bool) -> some View {
        let ink = isDark ? Color.white : Color.black
        return ZStack(alignment: .topLeading) {
            Color(white: isDark ? 0.16 : 0.95)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 2.5) {
                    Circle().fill(Color.red.opacity(0.85))
                    Circle().fill(Color.yellow.opacity(0.9))
                    Circle().fill(Color.green.opacity(0.85))
                }
                .frame(width: 18, height: 4.5)
                Capsule().fill(ink.opacity(0.55)).frame(width: 36, height: 3.5)
                Capsule().fill(ink.opacity(0.25)).frame(width: 46, height: 3.5)
                Capsule().fill(Color.accentColor).frame(width: 22, height: 3.5)
            }
            .padding(6)
        }
        .frame(width: 62, height: 40)
    }
}

// MARK: - AppThemeThumbnail

/// Mini preview comparing the Classic soft-card surface with the Manga Ink halftone + ink-border style.
private struct AppThemeThumbnail: View {
    // MARK: Internal

    let theme: AppTheme

    var body: some View {
        switch theme {
        case .classic:
            classicPreview
        case .mangaInk:
            mangaInkPreview
        }
    }

    // MARK: Private

    @Environment(\.colorScheme) private var colorScheme

    private var classicPreview: some View {
        let isDark = colorScheme == .dark
        let ink = isDark ? Color.white : Color.black
        let cardShape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        return ZStack {
            Color(white: isDark ? 0.16 : 0.93)
            cardShape
                .fill(isDark ? Color.white.opacity(0.09) : Color.white)
                .shadow(color: .black.opacity(isDark ? 0.25 : 0.08), radius: 2, y: 1)
                .overlay {
                    cardShape.strokeBorder(ink.opacity(0.1), lineWidth: 0.75)
                }
                .overlay(alignment: .leading) {
                    VStack(alignment: .leading, spacing: 3.5) {
                        Capsule().fill(ink.opacity(0.6)).frame(width: 26, height: 3)
                        Capsule().fill(ink.opacity(0.24)).frame(width: 34, height: 2.5)
                        HStack(spacing: 3) {
                            Capsule().fill(SettingTint.blue.color).frame(width: 14, height: 4)
                            Capsule().fill(ink.opacity(0.14)).frame(width: 10, height: 4)
                        }
                    }
                    .padding(.horizontal, 6)
                }
                .padding(5)
        }
        .frame(width: 62, height: 40)
    }

    private var mangaInkPreview: some View {
        let paperBg = MangaInkPalette.pageBackground(for: colorScheme)
        let cardPaper = MangaInkPalette.cardPaper(for: colorScheme)
        let ink = MangaInkPalette.ink(for: colorScheme)
        let border = MangaInkPalette.border(for: colorScheme)
        let shadow = MangaInkPalette.hardShadow(for: colorScheme)
        let accent = MangaInkPalette.accent(for: colorScheme)
        let cardShape = RoundedRectangle(cornerRadius: 4.5, style: .continuous)
        return ZStack(alignment: .topTrailing) {
            paperBg
            MangaHalftoneCorner(
                dotColor: ink.opacity(colorScheme == .dark ? 0.24 : 0.26),
                spacing: 4,
                dotRadius: 0.75
            )
            .frame(width: 34, height: 22)

            ZStack {
                cardShape
                    .fill(shadow)
                    .offset(x: 2, y: 2)
                cardShape
                    .fill(cardPaper)
                cardShape
                    .strokeBorder(border, lineWidth: 1.25)
                VStack(alignment: .leading, spacing: 3.5) {
                    Capsule().fill(ink).frame(width: 24, height: 3)
                    Capsule().fill(ink.opacity(0.4)).frame(width: 32, height: 2.5)
                    HStack(spacing: 4) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(accent)
                                .offset(x: 1.2, y: 1.2)
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(ink)
                        }
                        .frame(width: 15, height: 5)
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(cardPaper)
                            .overlay {
                                RoundedRectangle(cornerRadius: 2, style: .continuous)
                                    .strokeBorder(border, lineWidth: 0.9)
                            }
                            .frame(width: 11, height: 5)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 5.5)
            }
            .padding(.leading, 5)
            .padding(.top, 5)
            .padding(.trailing, 7)
            .padding(.bottom, 7)
        }
        .frame(width: 62, height: 40)
    }
}

// MARK: - FirstAndSecondLanguageSettingView

private struct FirstAndSecondLanguageSettingView: View {
    // MARK: Internal

    var body: some View {
        VStack(spacing: 0) {
            SettingPickerRow(
                glyph: .firstLanguage,
                tint: .blue,
                title: "setting.general.language.first_language",
                selection: $firstLanguage
            ) {
                ForEach(Language.allAvailableOptions, id: \.rawValue) { option in
                    LanguageOptionLabel(language: option)
                        .tag(option)
                }
            }
            SettingDivider()
            SettingPickerRow(
                glyph: .secondLanguage,
                tint: .peach,
                title: "setting.general.language.second_language",
                selection: $secondLanguage
            ) {
                ForEach(Language.allAvailableOptions, id: \.rawValue) { option in
                    LanguageOptionLabel(language: option)
                        .tag(option)
                }
            }
        }
        .onChange(of: firstLanguage) { [firstLanguage] newValue in
            let oldValue = firstLanguage
            if newValue == secondLanguage {
                secondLanguage = oldValue
                languageDuplicatedAlert = .init(
                    duplicatedLanguage: newValue, setField: .second, setLanguage: oldValue
                )
            }
        }
        .onChange(of: secondLanguage) { [secondLanguage] newValue in
            let oldValue = secondLanguage
            if newValue == firstLanguage {
                firstLanguage = oldValue
                languageDuplicatedAlert = .init(
                    duplicatedLanguage: newValue, setField: .first, setLanguage: oldValue
                )
            }
        }
        .alert(
            "setting.general.language.duplicated_alert.title",
            isPresented: showLanguageDuplicatedAlert,
            presenting: languageDuplicatedAlert
        ) { _ in
        } message: { alert in
            Text(alert.description)
        }
    }

    // MARK: Private

    private struct LanguageDuplicateAlert: CustomStringConvertible {
        enum Field: CustomLocalizedStringResourceConvertible {
            case first
            case second

            // MARK: Internal

            var localizedStringResource: LocalizedStringResource {
                switch self {
                case .first:
                    "setting.general.language.duplicated_alert.field.first"
                case .second:
                    "setting.general.language.duplicated_alert.field.second"
                }
            }
        }

        let duplicatedLanguage: Language

        let setField: Field

        let setLanguage: Language

        var description: String {
            // First language should not be same as second language. (\(duplicatedLanguage))
            // \(setField) is replaced with \(setLanguage).
            String(
                localized:
                "setting.general.language.duplicated_alert \(duplicatedLanguage.localizedName)\(String(localized: setField.localizedStringResource))\(setLanguage.localizedName)"
            )
        }
    }

    @State private var languageDuplicatedAlert: LanguageDuplicateAlert?

    @Default(.firstLanguage) private var firstLanguage
    @Default(.secondLanguage) private var secondLanguage

    private var showLanguageDuplicatedAlert: Binding<Bool> {
        .init {
            languageDuplicatedAlert != nil
        } set: { newValue in
            if !newValue {
                languageDuplicatedAlert = nil
            }
        }
    }
}
