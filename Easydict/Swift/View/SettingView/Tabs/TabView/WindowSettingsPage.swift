//
//  WindowSettingsPage.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import Defaults
import SwiftUI

// MARK: - WindowSettingsPage

/// Which query window opens, where it appears, how it behaves and what its title bar links to.
struct WindowSettingsPage: View {
    // MARK: Internal

    var body: some View {
        SettingPageScaffold(page: .window) {
            SettingEnabledCountChip(
                switches: [
                    ocrWindowFollowsMouse, pinWindowWhenDisplayed, pinnedWindowFadesOnHover, hideMainWindow,
                    showGoogleQuickLink, showEudicQuickLink, showAppleDictionaryQuickLink, showQuickActionButton,
                ],
                tint: .teal
            )
        } content: {
            typeCard
            positionCard
            behaviorCard
            quickLinkCard
        }
    }

    // MARK: Private

    // Windows management
    @Default(.fixedWindowPosition) private var fixedWindowPosition
    @Default(.miniWindowPosition) private var miniWindowPosition
    @Default(.ocrWindowFollowsMouse) private var ocrWindowFollowsMouse
    @Default(.mouseSelectTranslateWindowType) private var mouseSelectTranslateWindowType
    @Default(.shortcutSelectTranslateWindowType) private var shortcutSelectTranslateWindowType
    @Default(.pinWindowWhenDisplayed) private var pinWindowWhenDisplayed
    @Default(.pinnedWindowFadesOnHover) private var pinnedWindowFadesOnHover
    @Default(.hideMainWindow) private var hideMainWindow
    @Default(.maxWindowHeightPercentage) private var maxWindowHeightPercentageValue

    // Quick link
    @Default(.showGoogleQuickLink) private var showGoogleQuickLink
    @Default(.showEudicQuickLink) private var showEudicQuickLink
    @Default(.showAppleDictionaryQuickLink) private var showAppleDictionaryQuickLink
    @Default(.showQuickActionButton) private var showQuickActionButton

    private var typeCard: some View {
        SettingCard(title: "setting.window.card.types", order: 1) {
            SettingPickerRow(
                glyph: .mouseWindow,
                tint: .blue,
                title: "setting.advance.window.mouse_select_translate_window_type",
                selection: $mouseSelectTranslateWindowType
            ) {
                ForEach(EZWindowType.availableOptions, id: \.rawValue) { option in
                    Text(option.localizedStringResource)
                        .tag(option)
                }
            }
            SettingDivider()
            SettingPickerRow(
                glyph: .keyboardWindow,
                tint: .green,
                title: "setting.advance.window.shortcut_select_translate_window_type",
                selection: $shortcutSelectTranslateWindowType
            ) {
                ForEach(EZWindowType.availableOptions, id: \.rawValue) { option in
                    Text(option.localizedStringResource)
                        .tag(option)
                }
            }
        }
    }

    private var positionCard: some View {
        SettingCard(title: "setting.window.card.position", order: 2) {
            SettingPickerRow(
                glyph: .fixedPosition,
                tint: .peach,
                title: "setting.advance.window.fixed_window_position",
                selection: $fixedWindowPosition
            ) {
                ForEach(EZShowWindowPosition.allCases, id: \.rawValue) { option in
                    Text(option.localizedStringResource)
                        .tag(option)
                }
            }
            SettingDivider()
            SettingPickerRow(
                glyph: .miniPosition,
                tint: .purple,
                title: "setting.advance.window.mini_window_position",
                selection: $miniWindowPosition
            ) {
                ForEach(EZShowWindowPosition.allCases, id: \.rawValue) { option in
                    Text(option.localizedStringResource)
                        .tag(option)
                }
            }
            SettingDivider()
            SettingToggleRow(
                glyph: .followMouse,
                tint: .teal,
                title: "setting.advance.window.ocr_window_follows_mouse",
                subtitle: "setting.advance.window.ocr_window_follows_mouse_desc",
                isOn: $ocrWindowFollowsMouse
            )
        }
    }

    private var behaviorCard: some View {
        SettingCard(title: "setting.window.card.behavior", order: 3) {
            SettingToggleRow(
                glyph: .pinWindow,
                tint: .red,
                title: "setting.advance.pin_window_when_showing",
                isOn: $pinWindowWhenDisplayed
            )
            SettingDivider()
            SettingToggleRow(
                glyph: .fadeHover,
                tint: .cyan,
                title: "setting.advance.window.pinned_window_fades_on_hover",
                subtitle: "setting.advance.window.pinned_window_fades_on_hover_desc",
                isOn: $pinnedWindowFadesOnHover
            )
            SettingDivider()
            SettingToggleRow(
                glyph: .hideMain,
                tint: .slate,
                title: "setting.advance.hide_main_window",
                isOn: $hideMainWindow
            )
            SettingDivider()
            SettingPickerRow(
                glyph: .maxHeight,
                tint: .amber,
                title: "setting.advance.window.max_height_percentage",
                selection: $maxWindowHeightPercentageValue
            ) {
                ForEach(MaxWindowHeightPercentageOption.allCases) { option in
                    Text(option.title)
                        .tag(option)
                }
            }
            .onChange(of: maxWindowHeightPercentageValue) { _ in
                // Post notification when max window height percentage changes
                NotificationCenter.default.post(name: .maxWindowHeightSettingsChanged, object: nil)
            }
        }
    }

    private var quickLinkCard: some View {
        SettingCard(title: "setting.general.quick_link.header", order: 4) {
            SettingToggleRow(
                glyph: .linkGoogle,
                tint: .blue,
                title: "show_google_quick_link",
                isOn: $showGoogleQuickLink
            )
            SettingDivider()
            SettingToggleRow(
                glyph: .linkEudic,
                tint: .indigo,
                title: "show_eudic_quick_link",
                isOn: $showEudicQuickLink
            )
            SettingDivider()
            SettingToggleRow(
                glyph: .linkDictionary,
                tint: .cocoa,
                title: "show_apple_dictionary_quick_link",
                isOn: $showAppleDictionaryQuickLink
            )
            SettingDivider()
            SettingToggleRow(
                glyph: .linkSettings,
                tint: .slate,
                title: "show_setting_quick_link",
                isOn: $showQuickActionButton
            )
        }
    }
}

#Preview {
    WindowSettingsPage()
}
