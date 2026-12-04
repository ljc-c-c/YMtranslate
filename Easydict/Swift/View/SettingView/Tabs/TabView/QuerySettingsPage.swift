//
//  QuerySettingsPage.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import Defaults
import SwiftUI

// MARK: - QuerySettingsPage

/// What happens to text before and after a query.
struct QuerySettingsPage: View {
    // MARK: Internal

    var body: some View {
        SettingPageScaffold(page: .query) {
            SettingEnabledCountChip(
                switches: [
                    autoQuerySelectedText, autoQueryOCRText, autoQueryPastedText, autoQueryWhenTextChanged,
                    autoPlayAudio, clearInput, keepPrevResultWhenEmpty, selectQueryTextWhenWindowActivate,
                    autoCopySelectedText, autoCopyOCRText, autoCopyFirstTranslatedText,
                    replaceNewlineWithSpace, automaticallyRemoveCodeCommentSymbols, automaticWordSegmentation,
                ],
                tint: .peach
            )
        } content: {
            autoQueryCard
            voiceCard
            inputCard
            autoCopyCard
            processingCard
        }
    }

    // MARK: Private

    // Input textfield
    @Default(.clearQueryWhenInputTranslate) private var clearInput
    @Default(.keepPrevResultWhenSelectTranslateTextIsEmpty) private var keepPrevResultWhenEmpty
    @Default(.selectQueryTextWhenWindowActivate) private var selectQueryTextWhenWindowActivate

    // Auto query
    @Default(.autoQueryOCRText) private var autoQueryOCRText
    @Default(.autoQuerySelectedText) private var autoQuerySelectedText
    @Default(.autoQueryPastedText) private var autoQueryPastedText
    @Default(.autoQueryWhenTextChanged) private var autoQueryWhenTextChanged
    @Default(.autoPlayAudio) private var autoPlayAudio
    @Default(.pronunciation) private var pronunciation

    // Auto copy
    @Default(.autoCopyOCRText) private var autoCopyOCRText
    @Default(.autoCopySelectedText) private var autoCopySelectedText
    @Default(.autoCopyFirstTranslatedText) private var autoCopyFirstTranslatedText

    // Query text processing
    @Default(.replaceNewlineWithSpace) private var replaceNewlineWithSpace
    @Default(.automaticallyRemoveCodeCommentSymbols) private var automaticallyRemoveCodeCommentSymbols
    @Default(.automaticWordSegmentation) private var automaticWordSegmentation
    @Default(.minClassicalChineseTextDetectLength) private var minClassicalChineseTextDetectLength

    private var autoQueryCard: some View {
        SettingCard(title: "setting.general.auto_query.header", order: 1) {
            SettingToggleRow(
                glyph: .autoQuerySelected,
                tint: .peach,
                title: "auto_query_selected_text",
                isOn: $autoQuerySelectedText
            )
            SettingDivider()
            SettingToggleRow(glyph: .autoQueryOCR, tint: .green, title: "auto_query_ocr_text", isOn: $autoQueryOCRText)
            SettingDivider()
            SettingToggleRow(
                glyph: .autoQueryPasted,
                tint: .blue,
                title: "auto_query_pasted_text",
                isOn: $autoQueryPastedText
            )
            SettingDivider()
            SettingToggleRow(
                glyph: .autoQueryTyping,
                tint: .purple,
                title: "auto_query_when_text_changed",
                isOn: $autoQueryWhenTextChanged
            )
        }
    }

    private var voiceCard: some View {
        SettingCard(title: "setting.query.card.voice", order: 2) {
            SettingToggleRow(
                glyph: .autoPlay,
                tint: .pink,
                title: "setting.general.voice.auto_play_word_audio",
                isOn: $autoPlayAudio
            )
            SettingDivider()
            SettingPickerRow(
                glyph: .pronunciation,
                tint: .indigo,
                title: "setting.general.voice.english_pronunciation",
                selection: $pronunciation
            ) {
                ForEach(EnglishPronunciation.allCases, id: \.rawValue) { option in
                    Text(option.localizedStringResource)
                        .tag(option)
                }
            }
        }
    }

    private var inputCard: some View {
        SettingCard(title: "setting.general.input.header", order: 3) {
            SettingToggleRow(glyph: .clearInput, tint: .red, title: "clear_input_when_translating", isOn: $clearInput)
            SettingDivider()
            SettingToggleRow(
                glyph: .keepResult,
                tint: .amber,
                title: "keep_prev_result_when_selected_text_is_empty",
                isOn: $keepPrevResultWhenEmpty
            )
            SettingDivider()
            SettingToggleRow(
                glyph: .selectOnActivate,
                tint: .teal,
                title: "select_query_text_when_window_activate",
                isOn: $selectQueryTextWhenWindowActivate
            )
        }
    }

    private var autoCopyCard: some View {
        SettingCard(title: "setting.general.auto_copy.header", order: 4) {
            SettingToggleRow(
                glyph: .autoCopySelected,
                tint: .blue,
                title: "auto_copy_selected_text",
                isOn: $autoCopySelectedText
            )
            SettingDivider()
            SettingToggleRow(glyph: .autoCopyOCR, tint: .green, title: "auto_copy_ocr_text", isOn: $autoCopyOCRText)
            SettingDivider()
            SettingToggleRow(
                glyph: .autoCopyResult,
                tint: .purple,
                title: "auto_copy_first_translated_text",
                isOn: $autoCopyFirstTranslatedText
            )
        }
    }

    private var processingCard: some View {
        SettingCard(
            title: "setting.advance.header.query_text_processing",
            footer: "setting.advance.footer.query_text_processing_desc",
            order: 5
        ) {
            SettingToggleRow(
                glyph: .newline,
                tint: .blue,
                title: "setting.advance.automatically_replace_newline_with_space",
                isOn: $replaceNewlineWithSpace
            )
            SettingDivider()
            SettingToggleRow(
                glyph: .codeComment,
                tint: .green,
                title: "setting.advance.automatically_remove_code_comment_symbols",
                isOn: $automaticallyRemoveCodeCommentSymbols
            )
            SettingDivider()
            SettingToggleRow(
                glyph: .splitWords,
                tint: .peach,
                title: "setting.advance.automatically_split_words",
                isOn: $automaticWordSegmentation
            )
            SettingDivider()
            // TTS service and the Youdao preference live in Services > Text to Speech.
            SettingRow(
                glyph: .classical,
                tint: .cocoa,
                title: "setting.advance.min_classical_chinese_text_detect_length"
            ) {
                TextField(
                    text: $minClassicalChineseTextDetectLength,
                    prompt: Text(verbatim: "\(AppConstants.minClassicalChineseLength)")
                ) {
                    Text("setting.advance.min_classical_chinese_text_detect_length")
                }
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.center)
                .frame(width: 84)
                .onChange(of: minClassicalChineseTextDetectLength) { newValue in
                    minClassicalChineseTextDetectLength = newValue.filter { $0.isNumber }
                    logInfo("Min classical Chinese text detect length: \(minClassicalChineseTextDetectLength)")
                }
            }
        }
    }
}

#Preview {
    QuerySettingsPage()
}
