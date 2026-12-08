//
//  TranslationPromptModesSection.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import Defaults
import SFSafeSymbols
import SwiftUI

// MARK: - TranslationPromptModesSection

/// Prompt-mode selector and editor embedded inside LLM and AI tool service configuration forms.
struct TranslationPromptModesSection: View {
    // MARK: Lifecycle

    init(scope: PromptModeScope = .translation) {
        self.scope = scope
        self._storedModes = .init(scope.modesKey)
        self._activeModeID = .init(scope.activeModeIDKey)
    }

    // MARK: Internal

    let scope: PromptModeScope

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(LocalizedStringKey(scope.sectionTitleKey))
                Spacer()
                Picker(selection: activeModeSelection) {
                    ForEach(modes) { mode in
                        Text(mode.displayName).tag(mode.id)
                    }
                } label: {
                    EmptyView()
                }
                .labelsHidden()
                .frame(maxWidth: 160)

                SettingActionButton(
                    isExpanded ? "prompt_mode.editor.collapse" : "prompt_mode.editor.edit",
                    symbol: isExpanded ? .chevronUp : .sliderHorizontal3,
                    role: isExpanded ? .tinted(.blue) : .secondary,
                    isCompact: true
                ) {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        isExpanded.toggle()
                    }
                }
            }

            Text(LocalizedStringKey(scope.sectionFootnoteKey))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if isExpanded {
                editorPanel
            }
        }
        .onAppear {
            loadDraft(for: editingModeID.isEmpty ? activeModeID : editingModeID)
        }
        .onChange(of: activeModeID) { newID in
            if editingModeID.isEmpty || !modes.contains(where: { $0.id == editingModeID }) {
                loadDraft(for: newID)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .translationPromptModeDidChange)) { _ in
            if !modes.contains(where: { $0.id == editingModeID }) {
                loadDraft(for: activeModeID)
            }
        }
    }

    // MARK: Private

    @State private var isExpanded = false
    @State private var editingModeID = ""
    @State private var draftName = ""
    @State private var draftSystemPrompt = ""
    @State private var draftUserPrompt = ""

    @Default private var storedModes: [TranslationPromptMode]
    @Default private var activeModeID: String

    private var modes: [TranslationPromptMode] {
        var list = storedModes
        let existing = Set(list.map(\.id))
        let missing = scope.builtInDefaults.filter { !existing.contains($0.id) }
        if !missing.isEmpty {
            list = missing + list
        }
        return list
    }

    private var currentEditingMode: TranslationPromptMode {
        modes.first(where: { $0.id == editingModeID })
            ?? modes.first(where: { $0.id == activeModeID })
            ?? scope.defaultMode
    }

    private var activeModeSelection: Binding<String> {
        Binding(
            get: { TranslationPromptModeStore.activeModeID(for: scope) },
            set: { newID in
                TranslationPromptModeStore.selectMode(id: newID, for: scope)
                loadDraft(for: newID)
            }
        )
    }

    private var editorPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(modes) { mode in
                        modeTabButton(mode)
                    }
                    SettingActionButton(
                        "prompt_mode.action.add",
                        symbol: .plus,
                        role: .tinted(.blue),
                        isCompact: true
                    ) {
                        let created = TranslationPromptModeStore.addCustomMode(for: scope)
                        TranslationPromptModeStore.selectMode(id: created.id, for: scope)
                        loadDraft(for: created.id)
                    }
                }
                .padding(.vertical, 1)
            }

            HStack(spacing: 8) {
                Text("prompt_mode.field.name")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                TextField(currentEditingMode.displayName, text: $draftName)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: draftName) { _ in
                        saveDraft()
                    }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("service.configuration.openai.system_prompt.title")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                TextEditorWithPlaceholder(
                    text: $draftSystemPrompt,
                    placeholder: "service.configuration.openai.system_prompt.placeholder",
                    font: .callout,
                    lineSpacing: 3
                )
                .padding(.horizontal, 4)
                .padding(.vertical, 5)
                .scrollContentBackground(.hidden)
                .background(Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(NSColor.separatorColor), lineWidth: 1))
                .frame(height: 92)
                .onChange(of: draftSystemPrompt) { _ in
                    saveDraft()
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("prompt_mode.field.user_prompt")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                TextEditorWithPlaceholder(
                    text: $draftUserPrompt,
                    placeholder: LocalizedStringKey(scope.userPromptPlaceholderKey),
                    font: .callout,
                    lineSpacing: 3
                )
                .padding(.horizontal, 4)
                .padding(.vertical, 5)
                .scrollContentBackground(.hidden)
                .background(Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(NSColor.separatorColor), lineWidth: 1))
                .frame(height: 56)
                .onChange(of: draftUserPrompt) { _ in
                    saveDraft()
                }
            }

            HStack {
                if currentEditingMode.id != TranslationPromptModeStore.activeModeID(for: scope) {
                    SettingActionButton(
                        "common.activate",
                        help: "prompt_mode.action.use_now",
                        symbol: .checkmark,
                        role: .tinted(.blue),
                        isCompact: true
                    ) {
                        TranslationPromptModeStore.selectMode(id: currentEditingMode.id, for: scope)
                    }
                }

                Spacer()

                if currentEditingMode.isBuiltIn(in: scope) {
                    SettingActionButton(
                        "prompt_mode.action.reset",
                        symbol: .arrowClockwise,
                        role: .secondary,
                        isCompact: true
                    ) {
                        TranslationPromptModeStore.resetBuiltInMode(id: currentEditingMode.id, for: scope)
                        loadDraft(for: currentEditingMode.id)
                    }
                } else {
                    SettingActionButton(
                        "common.delete",
                        help: "prompt_mode.action.delete",
                        symbol: .trash,
                        role: .destructive,
                        isCompact: true
                    ) {
                        let idToDelete = currentEditingMode.id
                        TranslationPromptModeStore.deleteMode(id: idToDelete, for: scope)
                        loadDraft(for: TranslationPromptModeStore.activeModeID(for: scope))
                    }
                }
            }
        }
        .padding(11)
        .background(
            Color(NSColor.controlBackgroundColor).opacity(0.55),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.75)
        )
    }

    private func modeTabButton(_ mode: TranslationPromptMode) -> some View {
        let isEditing = mode.id == currentEditingMode.id
        let isActive = mode.id == TranslationPromptModeStore.activeModeID(for: scope)
        return Button {
            loadDraft(for: mode.id)
        } label: {
            HStack(spacing: 4) {
                if isActive {
                    Image(systemSymbol: .checkmark)
                        .font(.system(size: 9, weight: .bold))
                }
                Text(mode.displayName)
                    .font(.system(size: 11.5, weight: isEditing ? .semibold : .medium))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4.5)
            .foregroundStyle(isEditing ? SettingTint.blue.color : Color.primary.opacity(0.85))
            .background(
                isEditing ? SettingTint.blue.color.opacity(0.13) : Color.primary.opacity(0.05),
                in: Capsule()
            )
            .overlay {
                Capsule()
                    .strokeBorder(
                        isEditing ? SettingTint.blue.color.opacity(0.28) : Color.primary.opacity(0.09),
                        lineWidth: 0.75
                    )
                    .allowsHitTesting(false)
            }
        }
        .buttonStyle(SettingPressButtonStyle())
    }

    private func loadDraft(for id: String) {
        let target = modes.first(where: { $0.id == id }) ?? scope.defaultMode
        editingModeID = target.id
        draftName = target.name
        draftSystemPrompt = target.systemPrompt
        draftUserPrompt = target.userPrompt
    }

    private func saveDraft() {
        let mode = currentEditingMode
        let updated = TranslationPromptMode(
            id: mode.id,
            name: draftName,
            systemPrompt: draftSystemPrompt,
            userPrompt: draftUserPrompt
        )
        guard updated != mode else { return }
        TranslationPromptModeStore.updateMode(updated, for: scope)
    }
}
