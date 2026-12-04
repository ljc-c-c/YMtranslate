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

                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        isExpanded.toggle()
                    }
                } label: {
                    Label(
                        isExpanded ? "prompt_mode.editor.collapse" : "prompt_mode.editor.edit",
                        systemSymbol: isExpanded ? .chevronUp : .sliderHorizontal3
                    )
                    .labelStyle(.titleOnly)
                }
                .controlSize(.small)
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
                    Button {
                        let created = TranslationPromptModeStore.addCustomMode(for: scope)
                        TranslationPromptModeStore.selectMode(id: created.id, for: scope)
                        loadDraft(for: created.id)
                    } label: {
                        Label("prompt_mode.action.add", systemSymbol: .plus)
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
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
                    Button("prompt_mode.action.use_now") {
                        TranslationPromptModeStore.selectMode(id: currentEditingMode.id, for: scope)
                    }
                    .controlSize(.small)
                }

                Spacer()

                if currentEditingMode.isBuiltIn(in: scope) {
                    Button("prompt_mode.action.reset") {
                        TranslationPromptModeStore.resetBuiltInMode(id: currentEditingMode.id, for: scope)
                        loadDraft(for: currentEditingMode.id)
                    }
                    .controlSize(.small)
                } else {
                    Button("prompt_mode.action.delete", role: .destructive) {
                        let idToDelete = currentEditingMode.id
                        TranslationPromptModeStore.deleteMode(id: idToDelete, for: scope)
                        loadDraft(for: TranslationPromptModeStore.activeModeID(for: scope))
                    }
                    .controlSize(.small)
                }
            }
        }
        .padding(10)
        .background(Color(NSColor.controlBackgroundColor).opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color(NSColor.separatorColor).opacity(0.6), lineWidth: 0.5)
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
                    .font(.caption.weight(isEditing ? .semibold : .regular))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .foregroundStyle(isEditing ? Color.accentColor : Color.primary)
            .background(
                isEditing ? Color.accentColor.opacity(0.14) : Color(NSColor.quaternaryLabelColor).opacity(0.35),
                in: Capsule()
            )
        }
        .buttonStyle(.plain)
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
