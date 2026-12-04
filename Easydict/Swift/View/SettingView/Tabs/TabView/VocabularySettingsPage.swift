//
//  VocabularySettingsPage.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import AppKit
import Defaults
import SwiftUI

// MARK: - VocabularySettingsPage

/// Saving words: Anki cards and the Markdown vocabulary notebook.
struct VocabularySettingsPage: View {
    // MARK: Internal

    var body: some View {
        SettingPageScaffold(page: .vocabulary) {
            AdvancedTabAnkiSection()
            SettingCard(title: "setting.advance.header.vocabulary_notebook", order: 2) {
                SettingToggleRow(
                    glyph: .notebook,
                    tint: .cocoa,
                    title: "setting.advance.vocabulary_notebook",
                    subtitle: "setting.advance.vocabulary_notebook_desc",
                    isOn: $enableVocabularyNotebook
                )
                SettingDivider()
                SettingRow(glyph: .folder, tint: .amber, title: "setting.advance.vocabulary_notebook_directory") {
                    HStack(spacing: 8) {
                        Text(displayedVocabularyNotebookDirectory)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(maxWidth: 280, alignment: .trailing)
                            .help(displayedVocabularyNotebookDirectory)

                        Button {
                            chooseVocabularyNotebookDirectory()
                        } label: {
                            Text("setting.advance.vocabulary_notebook_choose_directory")
                        }
                    }
                }
                .disabled(!enableVocabularyNotebook)
            }
        }
    }

    // MARK: Private

    @Environment(\.settingFeedback) private var feedback

    @Default(.enableVocabularyNotebook) private var enableVocabularyNotebook
    @Default(.vocabularyNotebookDirectory) private var vocabularyNotebookDirectory

    /// The directory path shown in the picker row, or a placeholder when unset.
    private var displayedVocabularyNotebookDirectory: String {
        vocabularyNotebookDirectory.isEmpty
            ? String(localized: "setting.advance.vocabulary_notebook_directory_placeholder")
            : vocabularyNotebookDirectory
    }

    /// Presents an `NSOpenPanel` for choosing the vocabulary notebook directory.
    private func chooseVocabularyNotebookDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = String(localized: "setting.advance.vocabulary_notebook_choose_directory")

        guard panel.runModal() == .OK, let url = panel.url else {
            return
        }

        let directory = url.path
        guard FileManager.default.isWritableFile(atPath: directory) else {
            let alert = NSAlert()
            alert.messageText = String(
                localized: "setting.advance.vocabulary_notebook_directory_not_writable"
            )
            alert.addButton(withTitle: String(localized: "ok"))
            alert.runModal()
            return
        }

        vocabularyNotebookDirectory = directory
        feedback?.show(.updated, title: Text("setting.advance.vocabulary_notebook_directory"))
    }
}

#Preview {
    VocabularySettingsPage()
}
