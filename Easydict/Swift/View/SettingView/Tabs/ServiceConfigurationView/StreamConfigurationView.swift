//
//  StreamConfigurationView.swift
//  Easydict
//
//  Created by tisfeng on 2024/6/20.
//  Copyright © 2024 izual. All rights reserved.
//

import Combine
import Defaults
import Foundation
import SFSafeSymbols
import SwiftUI

// MARK: - StreamConfigurationView

struct StreamConfigurationView: View {
    // MARK: Lifecycle

    init(
        service: StreamService,
        showCustomNameSection: Bool = false,
        showAPIKeySection: Bool = true,
        showEndpointSection: Bool = true,
        showSupportedModelsSection: Bool = true,
        showUsedModelSection: Bool = true,
        showCustomPromptSection: Bool = true,
        showPromptModesSection: Bool? = nil,
        promptModeScope: PromptModeScope = .translation,
        showTranslationToggle: Bool = true,
        showSentenceToggle: Bool = true,
        showDictionaryToggle: Bool = true,
        showUsageStatusPicker: Bool = true,
        showThinkTagContent: Bool = true,
        showStreamingToggle: Bool = false,
        staticModelSelectionKey: Defaults.Key<String>? = nil,
        staticModelValues: [String]? = nil,
        requiredKeysOverride: [Defaults.Key<String>]? = nil,
        topAccessory: AnyView? = nil,
        validationAction: (() -> ())? = nil,
        validationDisabled: Bool = false
    ) {
        self.service = service

        self.showCustomNameSection = showCustomNameSection
        self.showAPIKeySection = showAPIKeySection
        self.showEndpointSection = showEndpointSection
        self.showSupportedModelsSection = showSupportedModelsSection
        self.showUsedModelSection = showUsedModelSection
        self.showCustomPromptSection = showCustomPromptSection
        self.showPromptModesSection = showPromptModesSection ?? showCustomPromptSection
        self.promptModeScope = promptModeScope
        self.showTranslationToggle = showTranslationToggle
        self.showSentenceToggle = showSentenceToggle
        self.showDictionaryToggle = showDictionaryToggle
        self.showUsageStatusPicker = showUsageStatusPicker
        self.showThinkTagSection = showThinkTagContent
        self.showStreamingToggle = showStreamingToggle
        self.staticModelSelectionKey = staticModelSelectionKey
        self.staticModelValues = staticModelValues
        self.requiredKeysOverride = requiredKeysOverride
        self.topAccessory = topAccessory
        self.validationAction = validationAction
        self.validationDisabled = validationDisabled

        // Disable user to edit built-in supported models.
        self.isEditable = service.serviceType() != .builtInAI

        self._apiKey = .init(service.apiKeyKey)
        self._endpoint = .init(service.endpointKey)
        self._supportedModelsText = .init(service.supportedModelsKey)
        self._showCustomPromptTextEditor = .init(service.enableCustomPromptKey)
        self._validModels = .init(service.validModelsKey)
        self._currentModel = .init(service.modelKey)
    }

    // MARK: Internal

    let service: StreamService

    let showCustomNameSection: Bool
    let showAPIKeySection: Bool
    let showEndpointSection: Bool
    let showSupportedModelsSection: Bool
    let showUsedModelSection: Bool
    let showCustomPromptSection: Bool
    let showPromptModesSection: Bool
    let promptModeScope: PromptModeScope
    let showTranslationToggle: Bool
    let showSentenceToggle: Bool
    let showDictionaryToggle: Bool
    let showUsageStatusPicker: Bool
    let showThinkTagSection: Bool
    let showStreamingToggle: Bool
    let staticModelSelectionKey: Defaults.Key<String>?
    let staticModelValues: [String]?
    let requiredKeysOverride: [Defaults.Key<String>]?
    let topAccessory: AnyView?
    let validationAction: (() -> ())?
    let validationDisabled: Bool

    var isEditable = true

    @Default var apiKey: String
    @Default var endpoint: String
    @Default var supportedModelsText: String

    // show system prompt and user prompt, according to service.enableCustomPrompt
    @Default var showCustomPromptTextEditor: Bool
    @Default var validModels: [String]
    @Default var currentModel: String

    var body: some View {
        ServiceConfigurationSecretSectionView(
            service: service,
            observeKeys: service.observeKeys,
            requiredKeys: requiredKeysOverride ?? (service.apiKeyRequirement() == .none ? [] : nil),
            validationAction: validationAction,
            validationDisabled: validationDisabled
        ) {
            if let topAccessory {
                topAccessory
            }

            if showCustomNameSection {
                InputCell(
                    textFieldTitleKey: "service.configuration.custom_openai.name.title",
                    key: service.nameKey,
                    placeholder: "custom_openai",
                    limitLength: 20
                )
            }

            if showAPIKeySection {
                SecureInputCell(
                    textFieldTitleKey: "service.configuration.openai.api_key.title",
                    key: service.apiKeyKey,
                    placeholder: service.apiKeyPlaceholder
                )
            }

            if showEndpointSection {
                SecureInputCell(
                    textFieldTitleKey: "service.configuration.openai.endpoint.title",
                    key: service.endpointKey,
                    placeholder: service.endpointPlaceholder,
                    showText: true
                )
            }

            if showSupportedModelsSection {
                VStack(alignment: .leading, spacing: 8) {
                    TextEditorCell(
                        titleKey: "service.configuration.custom_openai.supported_models.title",
                        storedValueKey: service.supportedModelsKey,
                        placeholder: "service.configuration.custom_openai.model.placeholder",
                        minHeight: 55,
                        maxHeight: 100
                    )
                    .disabled(!isEditable)

                    if !configuredQuickSwitchModels.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(configuredQuickSwitchModels, id: \.self) { modelID in
                                    quickSwitchModelPill(modelID)
                                }
                            }
                            .padding(.vertical, 1)
                        }
                    }

                    HStack(spacing: 8) {
                        Text("service.configuration.fetch_models.multi_select_hint")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Spacer()
                        if canFetchModels {
                            SettingActionButton(
                                fetchModelsTitle,
                                symbol: .squareAndArrowDown,
                                role: .tinted(.blue),
                                isCompact: true
                            ) {
                                isFetchModelsPresented = true
                            }
                            .disabled(isFetchModelsDisabled)
                            .help(Text(fetchModelsHelp))
                        }
                    }
                }
                .onAppear {
                    syncValidModels(from: supportedModelsText)
                }
                .onChange(of: supportedModelsText) { newValue in
                    syncValidModels(from: newValue)
                }
            }

            if showUsedModelSection {
                if let staticModelSelectionKey, let staticModelValues {
                    StaticStringPickerCell(
                        titleKey: "service.configuration.openai.model.title",
                        selectionKey: staticModelSelectionKey,
                        values: staticModelValues
                    )
                } else {
                    PickerCell(
                        titleKey: "service.configuration.openai.model.title",
                        selectionKey: service.modelKey,
                        valuesKey: service.validModelsKey
                    )
                }
            }

            if service.supportsReasoningEffort {
                StaticPickerCell(
                    titleKey: "service.configuration.reasoning_effort.title",
                    key: service.reasoningEffortDefaultsKey,
                    values: ReasoningEffort.allCases
                )
            }

            if showPromptModesSection {
                TranslationPromptModesSection(scope: promptModeScope)
            }

            if showCustomPromptSection {
                ToggleCell(
                    titleKey: "service.configuration.openai.enable_custom_prompt.title",
                    key: service.enableCustomPromptKey,
                    footnote: "service.configuration.openai.enable_custom_prompt.footnote"
                )

                if showCustomPromptTextEditor {
                    VStack(spacing: 5) {
                        // system prompt
                        TextEditorCell(
                            titleKey: "service.configuration.openai.system_prompt.title",
                            storedValueKey: service.systemPromptKey,
                            placeholder: "service.configuration.openai.system_prompt.placeholder",
                            height: 100
                        )

                        // user prompt
                        TextEditorCell(
                            titleKey: "service.configuration.openai.user_prompt.title",
                            storedValueKey: service.userPromptKey,
                            placeholder: "service.configuration.openai.user_prompt.placeholder",
                            footnote: "service.configuration.openai.user_prompt.footnote",
                            height: 120
                        )
                    }
                }
            }

            if showTranslationToggle {
                StringToggleCell(
                    titleKey: "service.configuration.openai.translation.title",
                    key: service.translationKey
                )
            }
            if showSentenceToggle {
                StringToggleCell(
                    titleKey: "service.configuration.openai.sentence.title",
                    key: service.sentenceKey
                )
            }
            if showDictionaryToggle {
                StringToggleCell(
                    titleKey: "service.configuration.openai.dictionary.title",
                    key: service.dictionaryKey
                )
            }

            if showUsageStatusPicker {
                StaticPickerCell(
                    titleKey: "service.configuration.openai.usage_status.title",
                    key: service.serviceUsageStatusKey,
                    values: ServiceUsageStatus.allCases
                )
            }

            if showThinkTagSection {
                ToggleCell(
                    titleKey: "service.configuration.openai.hide_think_tag_content.title",
                    key: service.thinkTagKey
                )
            }

            if showStreamingToggle {
                ToggleCell(
                    titleKey: "service.configuration.custom_openai.enable_streaming.title",
                    key: service.enableStreamingKey,
                    footnote: "service.configuration.custom_openai.enable_streaming.footnote"
                )
            }

            if !service.uuid.isEmpty {
                LabeledContent {
                    Text(verbatim: service.serviceTypeWithUniqueIdentifier())
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .lineLimit(1)
                } label: {
                    Text("service.configuration.service_identifier.title")
                }
            }
        }
        .sheet(isPresented: $isFetchModelsPresented) {
            if service.canFetchRemoteModels {
                RemoteModelsSheet(
                    titleKey: fetchModelsTitle,
                    existingModels: existingModelIDs,
                    modelLookupID: { service.remoteModelLookupID($0) },
                    modelGroupName: { service.remoteModelGroupName($0) },
                    fetchModels: {
                        try await service.fetchRemoteModelIDs()
                    },
                    onSave: updateModels
                )
            }
        }
    }

    // MARK: Private

    @State private var isFetchModelsPresented = false

    private var canFetchModels: Bool {
        isEditable && service.canFetchRemoteModels
    }

    private var effectiveEndpoint: String {
        let trimmed = endpoint.trim()
        return trimmed.isEmpty ? service.defaultEndpoint : trimmed
    }

    private var isFetchModelsDisabled: Bool {
        guard service.canFetchRemoteModels else { return true }
        if !isEditable { return true }
        if service.apiKeyRequirement().needsUserProvidedKey, apiKey.trim().isEmpty {
            return true
        }
        return shouldValidateFetchEndpoint && !isValidEndpoint(effectiveEndpoint)
    }

    private var fetchModelsHelp: LocalizedStringKey {
        guard service.canFetchRemoteModels else {
            return "service.configuration.fetch_models.title"
        }
        if service.apiKeyRequirement().needsUserProvidedKey, apiKey.trim().isEmpty {
            return "missing_secret_key_error"
        }
        if shouldValidateFetchEndpoint, !isValidEndpoint(effectiveEndpoint) {
            return "parameter_error"
        }
        return fetchModelsTitle
    }

    private var shouldValidateFetchEndpoint: Bool {
        showEndpointSection && service.remoteModelFetchRequiresEndpoint
    }

    private var fetchModelsTitle: LocalizedStringKey {
        service.serviceType() == .ollama
            ? "service.configuration.fetch_models.local_title"
            : "service.configuration.fetch_models.title"
    }

    private var configuredQuickSwitchModels: [String] {
        let parsed = service.validModels(from: supportedModelsText)
        if !parsed.isEmpty {
            return parsed
        }
        return validModels.filter { !$0.trim().isEmpty }
    }

    private var existingModelIDs: [String] {
        service.validModels(from: supportedModelsText)
    }

    private func quickSwitchModelPill(_ modelID: String) -> some View {
        let isActive = modelID == currentModel
        let displayTitle = modelID.split(separator: "/").last.map(String.init) ?? modelID
        return HStack(spacing: 4) {
            Button {
                service.selectModel(modelID)
            } label: {
                HStack(spacing: 4) {
                    if isActive {
                        Image(systemSymbol: .checkmark)
                            .font(.system(size: 9, weight: .bold))
                    }
                    Text(displayTitle)
                        .font(.system(size: 11.5, weight: isActive ? .semibold : .medium))
                        .lineLimit(1)
                }
            }
            .buttonStyle(SettingPressButtonStyle())
            .help(modelID)

            if isEditable, configuredQuickSwitchModels.count > 1 {
                Button {
                    removeSupportedModel(modelID)
                } label: {
                    Image(systemSymbol: .xmark)
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(2)
                        .contentShape(Circle())
                }
                .buttonStyle(SettingPressButtonStyle())
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4.5)
        .foregroundStyle(isActive ? SettingTint.blue.color : Color.primary.opacity(0.85))
        .background(
            isActive ? SettingTint.blue.color.opacity(0.13) : Color.primary.opacity(0.05),
            in: Capsule()
        )
        .overlay {
            Capsule()
                .strokeBorder(
                    isActive ? SettingTint.blue.color.opacity(0.28) : Color.primary.opacity(0.09),
                    lineWidth: 0.75
                )
                .allowsHitTesting(false)
        }
    }

    private func syncValidModels(from text: String) {
        guard isEditable, service.synchronizesModelWithSupportedModels else { return }
        let parsed = service.validModels(from: text)
        if Defaults[service.validModelsKey] != parsed {
            Defaults[service.validModelsKey] = parsed
        }
        if parsed.isEmpty {
            if !Defaults[service.modelKey].isEmpty {
                Defaults[service.modelKey] = ""
            }
        } else if !parsed.contains(Defaults[service.modelKey]) {
            Defaults[service.modelKey] = parsed[0]
        }
    }

    private func removeSupportedModel(_ modelID: String) {
        let remaining = configuredQuickSwitchModels.filter { $0 != modelID }
        guard !remaining.isEmpty else { return }
        service.supportedModels = service.supportedModels(from: remaining)
        if !remaining.contains(service.model) {
            service.selectModel(remaining[0])
        }
        NotificationCenter.default.postServiceUpdateNotification(
            serviceType: service.serviceTypeWithUniqueIdentifier(),
            windowType: service.windowType,
            autoQuery: false
        )
    }

    private func updateModels(remoteModelIDs: [String], selectedModelIDs: [String]) {
        guard !remoteModelIDs.isEmpty else { return }

        var models = service.validModels(from: Defaults[service.supportedModelsKey])
        let remoteModels = Set(remoteModelIDs.map { service.remoteModelLookupID($0) })
        let selectedModels = Set(selectedModelIDs.map { service.remoteModelLookupID($0) })

        models = models.filter {
            let modelID = service.remoteModelLookupID($0)
            return !remoteModels.contains(modelID) || selectedModels.contains(modelID)
        }

        var existingModels = Set<String>()
        models = models.filter {
            existingModels.insert(service.remoteModelLookupID($0)).inserted
        }
        for modelID in selectedModelIDs where existingModels.insert(service.remoteModelLookupID(modelID)).inserted {
            models.append(modelID)
        }
        service.supportedModels = service.supportedModels(from: models)
        if let first = models.first, !models.contains(service.model) {
            service.selectModel(first)
        }
        NotificationCenter.default.postServiceUpdateNotification(
            serviceType: service.serviceTypeWithUniqueIdentifier(),
            windowType: service.windowType,
            autoQuery: false
        )
    }

    private func isValidEndpoint(_ endpoint: String) -> Bool {
        URL(string: endpoint.trim())?.isValid == true
    }
}

// MARK: - RemoteModelsSheet

private struct RemoteModelsSheet: View {
    // MARK: Internal

    let titleKey: LocalizedStringKey
    let existingModels: [String]
    let modelLookupID: (String) -> String
    let modelGroupName: (String) -> String?
    let fetchModels: () async throws -> [String]
    let onSave: ([String], [String]) -> ()

    var body: some View {
        VStack(spacing: 12) {
            Text(titleKey)
                .font(.headline)

            if isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if !errorMessage.isEmpty {
                errorView
            } else {
                pickerView
            }

            HStack(spacing: 8) {
                if !isLoading, errorMessage.isEmpty, !models.isEmpty {
                    Text(String(
                        format: String(localized: "service.configuration.fetch_models.selected_count"),
                        selectedIDs.count
                    ))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                SettingActionButton("cancel", role: .secondary) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                SettingActionButton("ok", role: .primary(.blue)) {
                    let remoteModelIDs = models.map(\.id)
                    let selectedModelIDs = remoteModelIDs.filter(selectedIDs.contains)
                    dismiss()
                    Task { @MainActor in
                        onSave(remoteModelIDs, selectedModelIDs)
                    }
                }
                .disabled(!canSave)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 520, height: 440)
        .task {
            await loadModels()
        }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var models: [RemoteModelRow] = []
    @State private var selectedIDs = Set<String>()
    @State private var searchText = ""
    @State private var selectedGroup = ""
    @State private var showSelectedOnly = false
    @State private var isLoading = true
    @State private var errorMessage = ""

    private var filteredModels: [RemoteModelRow] {
        let query = searchText.trim()
        return models.filter { model in
            let matchesSelected = !showSelectedOnly || selectedIDs.contains(model.id)
            let matchesGroup = selectedGroup.isEmpty || model.groupName == selectedGroup
            let matchesSearch = query.isEmpty || model.id.localizedCaseInsensitiveContains(query)
            return matchesSelected && matchesGroup && matchesSearch
        }
    }

    private var selectableIDs: [String] {
        filteredModels.map(\.id)
    }

    private var isAllSelected: Bool {
        !selectableIDs.isEmpty && selectableIDs.allSatisfy(selectedIDs.contains)
    }

    private var canSave: Bool {
        !isLoading && errorMessage.isEmpty && !models.isEmpty
    }

    private var modelGroups: [String] {
        var groups = Set<String>()
        return models.compactMap(\.groupName).filter {
            groups.insert($0).inserted
        }
    }

    private var pickerView: some View {
        VStack(spacing: 10) {
            SettingSearchField(
                prompt: "service.configuration.fetch_models.search",
                text: $searchText
            )

            HStack(spacing: 8) {
                if !modelGroups.isEmpty {
                    Picker(selection: $selectedGroup) {
                        Text(verbatim: "All").tag("")
                        ForEach(modelGroups, id: \.self) { groupName in
                            Text(groupName).tag(groupName)
                        }
                    } label: {
                        EmptyView()
                    }
                    .labelsHidden()
                    .frame(width: 140)
                }

                SettingActionButton(
                    isAllSelected
                        ? "service.configuration.fetch_models.deselect_all"
                        : "service.configuration.fetch_models.select_all",
                    role: .secondary,
                    isCompact: true
                ) {
                    toggleSelectAll()
                }
                .disabled(selectableIDs.isEmpty)

                SettingActionButton(
                    title: Text(String(
                        format: String(localized: "service.configuration.fetch_models.selected_only"),
                        selectedIDs.count
                    )),
                    symbol: showSelectedOnly ? .checkmark : nil,
                    role: showSelectedOnly ? .tinted(.blue) : .secondary,
                    isCompact: true
                ) {
                    showSelectedOnly.toggle()
                }
                .disabled(selectedIDs.isEmpty && !showSelectedOnly)

                Spacer()
            }

            List(filteredModels) { model in
                modelToggle(model)
            }
        }
    }

    private var errorView: some View {
        VStack(spacing: 12) {
            Text("api_error")
                .font(.headline)
            Text(errorMessage)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .textSelection(.enabled)
            SettingActionButton("retry", symbol: .arrowClockwise, role: .tinted(.blue), isCompact: true) {
                Task { await loadModels() }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func modelToggle(_ model: RemoteModelRow) -> some View {
        let isSelected = selectedIDs.contains(model.id)
        return Button {
            if isSelected {
                selectedIDs.remove(model.id)
            } else {
                selectedIDs.insert(model.id)
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemSymbol: isSelected ? .checkmarkSquareFill : .square)
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    .font(.system(size: 14))
                Text(model.id)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func toggleSelectAll() {
        if isAllSelected {
            selectableIDs.forEach { selectedIDs.remove($0) }
        } else {
            selectedIDs.formUnion(selectableIDs)
        }
    }

    @MainActor
    private func loadModels() async {
        isLoading = true
        errorMessage = ""
        selectedIDs.removeAll()

        do {
            let existingModelSet = Set(existingModels.map(modelLookupID))
            models = try await fetchModels().map {
                RemoteModelRow(
                    id: $0,
                    exists: existingModelSet.contains(modelLookupID($0)),
                    groupName: modelGroupName($0)
                )
            }
            selectedIDs = Set(models.filter(\.exists).map(\.id))
        } catch {
            errorMessage = error.localizedDescription
        }

        isLoading = false
    }
}

// MARK: - RemoteModelRow

private struct RemoteModelRow: Identifiable {
    let id: String
    let exists: Bool
    let groupName: String?
}

// MARK: - StaticStringPickerCell

private struct StaticStringPickerCell: View {
    // MARK: Lifecycle

    init(
        titleKey: LocalizedStringKey,
        selectionKey: Defaults.Key<String>,
        values: [String]
    ) {
        self.titleKey = titleKey
        self._selection = .init(selectionKey)
        self.values = values
    }

    // MARK: Internal

    let titleKey: LocalizedStringKey
    let values: [String]

    @Default var selection: String

    var body: some View {
        Picker(titleKey, selection: $selection) {
            ForEach(values, id: \.self) { value in
                Text(value).tag(value)
            }
        }
    }
}

// MARK: - AIToolConfigurationView

/// Configuration view for AI Tools (Polishing, Summary, Explain):
/// lets users switch between built-in free AI and their own OpenAI-compatible API,
/// import credentials from an existing configured service, sync across all three tools,
/// and customize/switch prompt styles per tool.
struct AIToolConfigurationView: View {
    // MARK: Lifecycle

    init(service: AIToolService) {
        self.service = service
        self._useCustomAPI = .init(service.useCustomAPIKey)
        self._apiKey = .init(service.apiKeyKey)
        self._endpoint = .init(service.endpointKey)
    }

    // MARK: Internal

    let service: AIToolService

    var body: some View {
        StreamConfigurationView(
            service: service,
            showCustomNameSection: false,
            showAPIKeySection: useCustomAPI,
            showEndpointSection: useCustomAPI,
            showSupportedModelsSection: useCustomAPI,
            showUsedModelSection: true,
            showCustomPromptSection: false,
            showPromptModesSection: true,
            promptModeScope: service.promptModeScope,
            showTranslationToggle: false,
            showSentenceToggle: false,
            showDictionaryToggle: false,
            showUsageStatusPicker: true,
            showThinkTagContent: true,
            showStreamingToggle: useCustomAPI,
            staticModelSelectionKey: useCustomAPI ? nil : service.builtInModelKey,
            staticModelValues: useCustomAPI ? nil : AIToolService.builtInModels,
            requiredKeysOverride: useCustomAPI ? nil : [],
            topAccessory: AnyView(apiSourceSection)
        )
        .id("\(service.serviceType().rawValue)-\(useCustomAPI)")
    }

    // MARK: Private

    @State private var feedbackMessage = ""
    @State private var feedbackResetTask: Task<(), Never>?

    @Default private var useCustomAPI: Bool
    @Default private var apiKey: String
    @Default private var endpoint: String

    private var apiSourceBinding: Binding<Bool> {
        Binding(
            get: { useCustomAPI },
            set: { newValue in
                service.useCustomAPI = newValue
            }
        )
    }

    private var canSyncToAllTools: Bool {
        !apiKey.trim().isEmpty && !endpoint.trim().isEmpty
    }

    private var apiSourceSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("service.configuration.ai_tool.api_source.title")
                Spacer()
                SettingSegmentedBar(
                    segments: [
                        SettingSegment(
                            value: false,
                            title: Text("service.configuration.ai_tool.api_source.built_in"),
                            tint: .blue
                        ),
                        SettingSegment(
                            value: true,
                            title: Text("service.configuration.ai_tool.api_source.custom"),
                            tint: .blue
                        ),
                    ],
                    selection: apiSourceBinding
                )
            }

            if useCustomAPI {
                let importSources = service.availableImportableAPISources()
                HStack(spacing: 8) {
                    Menu {
                        if importSources.isEmpty {
                            Text("service.configuration.ai_tool.import_empty")
                        } else {
                            ForEach(importSources) { source in
                                Button(source.title) {
                                    service.importAPIConfiguration(from: source)
                                    showTemporaryFeedback(
                                        String(
                                            format: String(localized: "service.configuration.ai_tool.imported_format"),
                                            source.title
                                        )
                                    )
                                }
                            }
                        }
                    } label: {
                        SettingActionPillLabel(
                            title: Text("service.configuration.ai_tool.import_from_existing"),
                            symbol: .squareAndArrowDown,
                            trailingSymbol: .chevronDown,
                            role: .secondary,
                            isCompact: true
                        )
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .disabled(importSources.isEmpty)

                    SettingActionButton(
                        "common.sync",
                        help: "service.configuration.ai_tool.sync_to_all",
                        symbol: .arrowClockwise,
                        role: .tinted(.teal),
                        isCompact: true
                    ) {
                        service.syncCustomAPIToAllAITools()
                        showTemporaryFeedback(String(localized: "service.configuration.ai_tool.synced_all"))
                    }
                    .disabled(!canSyncToAllTools)
                    .help(Text("service.configuration.ai_tool.sync_to_all.help"))

                    Spacer()

                    if !feedbackMessage.isEmpty {
                        HStack(spacing: 4) {
                            Image(systemSymbol: .checkmarkCircleFill)
                                .foregroundStyle(.green)
                            Text(feedbackMessage)
                                .foregroundStyle(.secondary)
                        }
                        .font(.caption)
                        .transition(.opacity)
                    }
                }
            }
        }
    }

    private func showTemporaryFeedback(_ message: String) {
        feedbackResetTask?.cancel()
        withAnimation(.easeInOut(duration: 0.15)) {
            feedbackMessage = message
        }
        feedbackResetTask = Task {
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.easeInOut(duration: 0.2)) {
                    feedbackMessage = ""
                }
            }
        }
    }
}
