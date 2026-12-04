//
//  SelectionSettingsPage.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import Defaults
import SwiftUI

// MARK: - SelectionSettingsPage

/// Mouse selection: the query icon and how selected text is read.
struct SelectionSettingsPage: View {
    // MARK: Internal

    var body: some View {
        SettingPageScaffold(page: .selection) {
            SettingEnabledCountChip(
                switches: [
                    autoShowQueryIcon, clickQuery, enableForceGetSelectedText, preferAppleScriptAPI,
                    enableCompatibilityReplace, autoSelectAllTextFieldText, enableRemoveBooksExcerptInfo,
                ],
                tint: .purple
            )
        } content: {
            queryIconCard
            readingCard
        }
    }

    // MARK: Private

    @Default(.enableForceGetSelectedText) private var enableForceGetSelectedText
    @Default(.forceGetSelectedTextType) private var forceGetSelectedTextType
    @Default(.enableRemoveBooksExcerptInfo) private var enableRemoveBooksExcerptInfo
    @Default(.autoShowQueryIcon) private var autoShowQueryIcon
    @Default(.autoShowQueryIconExcludedLanguage) private var autoShowQueryIconExcludedLanguage
    @Default(.autoShowQueryIconMinTextLength) private var autoShowQueryIconMinTextLength
    @Default(.clickQuery) private var clickQuery
    @Default(.preferAppleScriptAPI) private var preferAppleScriptAPI
    @Default(.enableCompatibilityReplace) private var enableCompatibilityReplace
    @Default(.autoSelectAllTextFieldText) private var autoSelectAllTextFieldText

    private var queryIconCard: some View {
        SettingCard(title: "setting.advance.mouse_select_query.header", order: 1) {
            SettingToggleRow(
                glyph: .queryIcon,
                tint: .purple,
                title: "setting.advance.auto_show_query_icon",
                isOn: $autoShowQueryIcon.animation(SettingMotion.spring)
            )
            if autoShowQueryIcon {
                queryIconConditions
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            SettingDivider()
            SettingToggleRow(
                glyph: .clickQuery,
                tint: .green,
                title: "setting.advance.click_icon_query_info",
                isOn: $clickQuery
            )
        }
    }

    private var queryIconConditions: some View {
        let minLengthBinding = Binding<Double>(
            get: {
                Double(min(50, max(0, autoShowQueryIconMinTextLength)))
            },
            set: { newValue in
                autoShowQueryIconMinTextLength = min(50, max(0, Int(newValue)))
            }
        )

        return VStack(spacing: 0) {
            SettingDivider()
            SettingRow(
                glyph: .excludedLanguage,
                tint: .indigo,
                title: "setting.advance.auto_show_query_icon.condition.language"
            ) {
                Picker(selection: $autoShowQueryIconExcludedLanguage) {
                    ForEach(Language.allAvailableOptions, id: \.rawValue) { option in
                        LanguageOptionLabel(language: option)
                            .tag(option)
                    }
                } label: {
                    Text("setting.advance.auto_show_query_icon.condition.language")
                }
                .labelsHidden()
                .fixedSize()
            }
            SettingDivider()
            SettingRow(
                glyph: .textLength,
                tint: .cyan,
                title: "setting.advance.auto_show_query_icon.condition.min_length",
                subtitle: "setting.advance.auto_show_query_icon.condition.desc"
            ) {
                HStack(spacing: 8) {
                    Slider(value: minLengthBinding, in: 0 ... 50, step: 10)
                        .frame(width: 200)
                    Text(verbatim: "\(autoShowQueryIconMinTextLength)")
                        .font(.system(size: 12, weight: .semibold))
                        .monospacedDigit()
                        .frame(width: 30)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.accentColor.opacity(0.13)))
                }
            }
        }
        .background(Color.primary.opacity(0.025))
    }

    private var readingCard: some View {
        SettingCard(title: "setting.advance.header.text_selection_and_replacement", order: 2) {
            SettingToggleRow(
                glyph: .forceGetText,
                tint: .blue,
                title: "setting.advance.enable_force_get_selected_text",
                subtitle: "setting.advance.enable_force_get_selected_text_desc",
                isOn: $enableForceGetSelectedText
            )
            SettingDivider()
            SettingPickerRow(
                glyph: .forceGetType,
                tint: .green,
                title: "setting.advance.force_get_selected_text_type",
                selection: $forceGetSelectedTextType
            ) {
                ForEach(ForceGetSelectedTextType.allCases, id: \.rawValue) { option in
                    Text(option.localizedStringResource)
                        .tag(option)
                }
            }
            SettingDivider()
            SettingToggleRow(
                glyph: .appleScript,
                tint: .peach,
                title: "setting.advance.prefer_applescript_api",
                subtitle: "setting.advance.prefer_applescript_api_desc",
                isOn: $preferAppleScriptAPI
            )
            SettingDivider()
            SettingToggleRow(
                glyph: .compatReplace,
                tint: .purple,
                title: "setting.advance.enable_compatibility_replace",
                subtitle: "setting.advance.enable_compatibility_replace_desc",
                isOn: $enableCompatibilityReplace
            )
            SettingDivider()
            SettingToggleRow(
                glyph: .selectAll,
                tint: .red,
                title: "setting.advance.auto_select_all_text_field_text",
                subtitle: "setting.advance.auto_select_all_text_field_text_desc",
                isOn: $autoSelectAllTextFieldText
            )
            SettingDivider()
            SettingToggleRow(
                glyph: .booksInfo,
                tint: .cocoa,
                title: "setting.advance.enable_remove_books_excerpt_info",
                isOn: $enableRemoveBooksExcerptInfo
            )
        }
    }
}

#Preview {
    SelectionSettingsPage()
}
