//
//  SettingsView.swift
//  YMtranslate iOS
//
//  The Mac app's "Manga Translation" settings, plus the services and prompts it relies on, styled
//  with native Apple HIG grouped inset forms and Claude's warm editorial surface palette.
//

import SwiftUI

// MARK: - SettingsView

struct SettingsView: View {
    // MARK: Internal

    var body: some View {
        NavigationStack {
            Form {
                mangaSection
                readerSection
                servicesSection
                promptSection
                languageSection
                appearanceSection
                aboutSection
            }
            .scrollContentBackground(.hidden)
            .background(AppPalette.canvas)
            .navigationTitle(String(localized: "settings.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "done")) { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .onAppear(perform: reload)
            .onReceive(NotificationCenter.default.publisher(for: .mangaModelChoiceDidChange)) { _ in reload() }
        }
        .overlay { ToastOverlay() }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss

    @AppStorage(PreferenceKey.ocrServiceID) private var ocrServiceID = MangaOCRService.general.rawValue
    @AppStorage(PreferenceKey.translationServiceID) private var translationServiceID = TranslationService
        .bilibiliPresetID
    @AppStorage(PreferenceKey.secondaryTranslationServiceID) private var secondaryServiceID = ""
    @AppStorage(PreferenceKey.translationPromptID) private var promptID = TranslationPromptMode.BuiltInID.manga
    @AppStorage(PreferenceKey.concurrency) private var concurrency = 20
    @AppStorage(PreferenceKey.pretranslationPageCount) private var pretranslationPages = 5
    @State private var glossaryCleared = false
    @AppStorage(PreferenceKey.autoPageTurn) private var autoPageTurn = true
    @AppStorage(PreferenceKey.automaticReaderEnabled) private var automaticReader = true
    @AppStorage(PreferenceKey.fromLanguage) private var fromLanguage = Language.auto.rawValue
    @AppStorage(PreferenceKey.toLanguage) private var toLanguage = Language.auto.rawValue
    @AppStorage(PreferenceKey.appTheme) private var appTheme = "manga-ink"
    @AppStorage(PreferenceKey.appearance) private var appearance = "system"
    @AppStorage(PreferenceKey.homePage) private var homePage = "https://www.google.com"
    @AppStorage(UpdateChecker.autoCheckKey) private var autoCheckUpdates = true

    @State private var services: [TranslationService] = []
    @State private var modes: [TranslationPromptMode] = []
    @State private var domains: [String] = []
    @State private var modelIDs: [String: String] = [:]
    @State private var newDomain = ""

    private var selectedService: TranslationService? {
        services.first { $0.id == translationServiceID }
    }

    private var selectedOCR: MangaOCRService {
        MangaOCRService(rawValue: ocrServiceID) ?? .general
    }

    private var mangaSection: some View {
        Section {
            Picker(selection: $ocrServiceID) {
                ForEach(MangaOCRService.allCases) { service in
                    Text(service.title).tag(service.rawValue)
                }
            } label: {
                SettingLabel(String(localized: "mangadex.translation.ocr_model"), symbol: "text.viewfinder")
            }

            Text(selectedOCR.subtitle)
                .font(.caption)
                .foregroundStyle(AppPalette.textSecondary)

            Picker(selection: $translationServiceID) {
                ForEach(services) { service in
                    Text(service.isUsable ? service.title : service
                        .title + String(localized: "setting.manga.needs_key"))
                        .tag(service.id)
                }
            } label: {
                SettingLabel(String(localized: "setting.manga.translation_service"), symbol: "character.bubble")
            }

            if let service = selectedService, !service.selectableModels.isEmpty {
                Picker(selection: modelBinding(for: service)) {
                    Text(String(format: String(localized: "setting.manga.follow_model %@"), service.model)).tag("")
                    ForEach(service.selectableModels, id: \.self) { model in
                        Text(model).tag(model)
                    }
                } label: {
                    SettingLabel(String(localized: "mangadex.translation.translation_model"), symbol: "cpu")
                }
            }

            Picker(selection: $secondaryServiceID) {
                Text(String(localized: "setting.manga.none")).tag("")
                ForEach(services.filter { $0.id != translationServiceID }) { service in
                    Text(service.title).tag(service.id)
                }
            } label: {
                SettingLabel(String(localized: "setting.manga.secondary_service"), symbol: "square.stack.3d.up")
            }

            Picker(selection: $promptID) {
                ForEach(modes) { mode in
                    Text(mode.displayName).tag(mode.id)
                }
            } label: {
                SettingLabel(String(localized: "setting.manga.prompt"), symbol: "text.quote")
            }

            Stepper(value: $concurrency, in: MangaTranslationPreferences.concurrencyChoices) {
                LabeledContent {
                    Text("\(concurrency)")
                        .monospacedDigit()
                        .foregroundStyle(AppPalette.textSecondary)
                } label: {
                    SettingLabel(String(localized: "setting.manga.concurrency"), symbol: "bolt")
                }
            }

            Stepper(value: $pretranslationPages, in: MangaTranslationPreferences.pretranslationChoices) {
                LabeledContent {
                    Text("\(pretranslationPages)")
                        .monospacedDigit()
                        .foregroundStyle(AppPalette.textSecondary)
                } label: {
                    SettingLabel(String(localized: "setting.manga.pretranslation"), symbol: "doc.on.doc")
                }
            }

            Toggle(isOn: $autoPageTurn) {
                SettingLabel(String(localized: "mangadex.translation.auto_page_turn"), symbol: "book.pages")
            }

            // Names and terms each manga's translations remember (see MangaGlossary).
            Button(role: .destructive) {
                MangaGlossary.shared.clear()
                glossaryCleared = true
            } label: {
                SettingLabel(
                    String(localized: glossaryCleared ? "setting.manga.glossary.cleared" :
                        "setting.manga.glossary.clear_names"),
                    symbol: "person.text.rectangle"
                )
            }
            .disabled(glossaryCleared)
            .onAppear { glossaryCleared = MangaGlossary.shared.isEmpty }
        } header: {
            Text(String(localized: "setting.manga.title"))
        } footer: {
            Text(String(localized: "setting.manga.footer"))
        }
        .listRowBackground(AppPalette.surface)
    }

    private var readerSection: some View {
        Section {
            Toggle(isOn: $automaticReader) {
                SettingLabel(String(localized: "setting.manga.automatic_reader"), symbol: "sparkles.rectangle.stack")
            }

            ForEach(domains, id: \.self) { domain in
                HStack(spacing: 10) {
                    Image(systemName: "globe")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(AppPalette.textTertiary)
                    Text(domain)
                        .foregroundStyle(AppPalette.textPrimary)
                }
            }
            .onDelete { offsets in
                domains.remove(atOffsets: offsets)
                MangaTranslationPreferences.automaticReaderDomains = domains
            }

            HStack(spacing: 10) {
                TextField(String(localized: "setting.manga.add_domain_placeholder"), text: $newDomain)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                Button(String(localized: "add")) {
                    guard let domain = MangaTranslationPreferences.websiteDomain(from: newDomain) else { return }
                    MangaTranslationPreferences.addAutomaticReaderDomain(domain)
                    domains = MangaTranslationPreferences.automaticReaderDomains
                    newDomain = ""
                }
                .fontWeight(.medium)
                .disabled(MangaTranslationPreferences.websiteDomain(from: newDomain) == nil)
            }
        } header: {
            Text(String(localized: "setting.manga.websites"))
        } footer: {
            Text(String(localized: "setting.manga.websites_footer"))
        }
        .listRowBackground(AppPalette.surface)
    }

    private var servicesSection: some View {
        Section {
            ForEach(services) { service in
                NavigationLink {
                    ServiceEditor(service: service) { updated in
                        save { list in
                            if let index = list.firstIndex(where: { $0.id == updated.id }) { list[index] = updated }
                        }
                    }
                } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(service.title)
                                .foregroundStyle(AppPalette.textPrimary)
                            Text(service.isUsable ? service.model : String(localized: "setting.service.needs_setup"))
                                .font(.caption)
                                .foregroundStyle(service.isUsable ? AppPalette.textSecondary : AppPalette.warning)
                        }
                        Spacer(minLength: 4)
                        Circle()
                            .fill(service.isUsable ? AppPalette.success : AppPalette.warning)
                            .frame(width: 7, height: 7)
                    }
                }
                .deleteDisabled(service.isBilibiliPreset)
            }
            .onDelete { offsets in
                let removed = offsets.map { services[$0] }.filter { $0.saveAPIKey("") }
                save { list in list.removeAll { item in removed.contains { $0.id == item.id } } }
                if removed.count != offsets.count {
                    Toast.show(
                        String(localized: "setting.service.keychain_delete_failed"),
                        icon: "exclamationmark.triangle.fill"
                    )
                }
            }
            Button {
                save { list in
                    list.append(TranslationService(
                        name: "",
                        endpoint: "https://api.openai.com/v1/chat/completions",
                        model: ""
                    ))
                }
            } label: {
                Label(String(localized: "setting.service.add"), systemImage: "plus")
                    .fontWeight(.medium)
            }
        } header: {
            Text(String(localized: "setting.service.title"))
        }
        .listRowBackground(AppPalette.surface)
    }

    private var promptSection: some View {
        Section {
            ForEach(modes) { mode in
                NavigationLink {
                    PromptEditor(mode: mode) { updated in
                        var list = MangaTranslationPreferences.promptModes
                        if let index = list.firstIndex(where: { $0.id == updated.id }) { list[index] = updated }
                        MangaTranslationPreferences.promptModes = list
                        modes = list
                    }
                } label: {
                    Text(mode.displayName)
                        .foregroundStyle(AppPalette.textPrimary)
                }
                .deleteDisabled(mode.isBuiltIn)
            }
            .onDelete { offsets in
                var list = modes
                list.remove(atOffsets: offsets)
                MangaTranslationPreferences.promptModes = list
                modes = list
                if !list.contains(where: { $0.id == promptID }) { promptID = TranslationPromptMode.BuiltInID.manga }
            }
            Button {
                var list = modes
                list.append(TranslationPromptMode(
                    name: String(localized: "setting.prompt.new_name"),
                    systemPrompt: TranslationPromptMode.mangaMode.systemPrompt
                ))
                MangaTranslationPreferences.promptModes = list
                modes = list
            } label: {
                Label(String(localized: "setting.prompt.add"), systemImage: "plus")
                    .fontWeight(.medium)
            }
        } header: {
            Text(String(localized: "setting.prompt.title"))
        }
        .listRowBackground(AppPalette.surface)
    }

    private var languageSection: some View {
        Section {
            Picker(selection: $fromLanguage) {
                ForEach(Language.allCases) { Text($0.displayName).tag($0.rawValue) }
            } label: {
                SettingLabel(String(localized: "setting.language.source"), symbol: "doc.plaintext")
            }
            Picker(selection: $toLanguage) {
                ForEach(Language.allCases) { Text($0.displayName).tag($0.rawValue) }
            } label: {
                SettingLabel(String(localized: "setting.language.target"), symbol: "text.bubble")
            }
        } header: {
            Text(String(localized: "setting.language.title"))
        } footer: {
            Text(String(localized: "setting.language.footer"))
        }
        .listRowBackground(AppPalette.surface)
    }

    private var appearanceSection: some View {
        Section {
            Picker(selection: $appTheme) {
                Text(String(localized: "setting.appearance.manga_ink")).tag("manga-ink")
                Text(String(localized: "setting.appearance.classic")).tag("classic")
            } label: {
                SettingLabel(String(localized: "setting.appearance.theme"), symbol: "paintpalette")
            }

            Picker(selection: $appearance) {
                Text(String(localized: "setting.appearance.system")).tag("system")
                Text(String(localized: "setting.appearance.light")).tag("light")
                Text(String(localized: "setting.appearance.dark")).tag("dark")
            } label: {
                SettingLabel(String(localized: "setting.appearance.mode"), symbol: "circle.lefthalf.filled")
            }

            LabeledContent {
                TextField(String(localized: "setting.home_page"), text: $homePage)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .multilineTextAlignment(.trailing)
                    .foregroundStyle(AppPalette.textSecondary)
            } label: {
                SettingLabel(String(localized: "setting.home_page"), symbol: "house")
            }
        } header: {
            Text(String(localized: "setting.appearance.title"))
        }
        .listRowBackground(AppPalette.surface)
        .onChange(of: appTheme) { MangaDexTranslation.shared.themeDidChange() }
        .onChange(of: appearance) { MangaDexTranslation.shared.themeDidChange() }
    }

    private var aboutSection: some View {
        Section {
            Toggle(isOn: $autoCheckUpdates) {
                SettingLabel(String(localized: "update.auto_check"), symbol: "arrow.triangle.2.circlepath")
            }
            Button {
                Task {
                    await UpdateChecker.shared.check(interactive: true)
                    // The alert lives on the browser screen, under this sheet.
                    if UpdateChecker.shared.offered != nil { dismiss() }
                }
            } label: {
                HStack {
                    SettingLabel(String(localized: "update.check_now"), symbol: "icloud.and.arrow.down")
                    Spacer()
                    Text("v\(UpdateChecker.shared.currentVersion)").foregroundStyle(.secondary)
                }
            }
            .foregroundStyle(.primary)
            Button {
                UIPasteboard.general.string = UpdateChecker.sourceAddress
                Toast.show(String(localized: "update.source_copied"))
            } label: {
                SettingLabel(String(localized: "update.copy_source"), symbol: "link")
            }
            .foregroundStyle(.primary)
            NavigationLink {
                LicensesView()
            } label: {
                SettingLabel(String(localized: "setting.about.licenses"), symbol: "doc.text")
            }
        } footer: {
            Text(String(localized: "setting.about.footer"))
        }
        .listRowBackground(AppPalette.surface)
    }

    private func reload() {
        services = MangaTranslationPreferences.services
        modes = MangaTranslationPreferences.promptModes
        domains = MangaTranslationPreferences.automaticReaderDomains
        modelIDs = MangaTranslationPreferences.translationModelIDs
    }

    private func save(_ change: (inout [TranslationService]) -> ()) {
        var list = MangaTranslationPreferences.services
        change(&list)
        MangaTranslationPreferences.services = list
        services = list
    }

    private func modelBinding(for service: TranslationService) -> Binding<String> {
        Binding {
            modelIDs[service.id] ?? ""
        } set: { value in
            modelIDs[service.id] = value.isEmpty ? nil : value
            MangaTranslationPreferences.translationModelIDs = modelIDs
        }
    }
}

// MARK: - SettingLabel

/// Restrained iOS Settings row label with a warm monochrome squircle badge.
private struct SettingLabel: View {
    // MARK: Lifecycle

    init(_ title: String, symbol: String) {
        self.title = title
        self.symbol = symbol
    }

    // MARK: Internal

    let title: String
    let symbol: String

    var body: some View {
        HStack(spacing: 11) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(AppPalette.accent)
                .frame(width: AppMetrics.Badge.row, height: AppMetrics.Badge.row)
                .background(
                    AppPalette.accentSoft,
                    in: RoundedRectangle(
                        cornerRadius: AppMetrics.Radius.badge(AppMetrics.Badge.row),
                        style: .continuous
                    )
                )
            Text(title)
                .foregroundStyle(AppPalette.textPrimary)
        }
    }
}

// MARK: - ServiceEditor

private struct ServiceEditor: View {
    // MARK: Lifecycle

    init(service: TranslationService, onSave: @escaping (TranslationService) -> ()) {
        self.onSave = onSave
        _draft = State(initialValue: service)
        _apiKey = State(initialValue: service.apiKey)
    }

    // MARK: Internal

    var body: some View {
        Form {
            if draft.isBilibiliPreset {
                Section {
                    LabeledContent(String(localized: "setting.service.name"), value: draft.title)
                    LabeledContent(String(localized: "setting.service.model"), value: draft.model)
                } footer: {
                    Text(String(localized: "setting.service.bilibili_footer"))
                }
                .listRowBackground(AppPalette.surface)
            } else {
                Section {
                    TextField(String(localized: "setting.service.name"), text: $draft.name)
                    TextField(String(localized: "setting.service.endpoint"), text: $draft.endpoint, axis: .vertical)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    SecureField(String(localized: "setting.service.api_key"), text: $apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField(String(localized: "setting.service.model"), text: $draft.model)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } footer: {
                    Text(String(localized: "setting.service.endpoint_footer"))
                }
                .listRowBackground(AppPalette.surface)

                Section {
                    Button {
                        _ = commit()
                        showsRemoteModels = true
                    } label: {
                        HStack(spacing: 11) {
                            Image(systemName: "square.stack.3d.down.right")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(canFetchModels ? AppPalette.accent : AppPalette.textTertiary)
                                .frame(width: AppMetrics.Badge.row, height: AppMetrics.Badge.row)
                                .background(
                                    canFetchModels ? AppPalette.accentSoft : AppPalette.surfaceSecondary,
                                    in: RoundedRectangle(
                                        cornerRadius: AppMetrics.Radius.badge(AppMetrics.Badge.row),
                                        style: .continuous
                                    )
                                )
                            Text(String(localized: "setting.service.fetch_models"))
                                .fontWeight(.medium)
                                .foregroundStyle(canFetchModels ? AppPalette.accent : AppPalette.textTertiary)
                            Spacer()
                            if !draft.selectableModels.isEmpty {
                                Text(String(
                                    format: String(localized: "setting.service.models_selected_count %lld"),
                                    draft.selectableModels.count
                                ))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(AppPalette.textSecondary)
                            }
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(AppPalette.textTertiary)
                        }
                    }
                    .disabled(!canFetchModels)

                    ForEach(draft.selectableModels, id: \.self) { modelID in
                        let isDefault = draft.model.trimmingCharacters(in: .whitespacesAndNewlines) == modelID
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            draft.model = modelID
                            _ = commit()
                        } label: {
                            HStack(spacing: 10) {
                                Text(modelID)
                                    .font(.subheadline)
                                    .foregroundStyle(AppPalette.textPrimary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer(minLength: 8)
                                if isDefault {
                                    Text(String(localized: "setting.service.default_badge"))
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(AppPalette.accent)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(AppPalette.accentSoft, in: Capsule(style: .continuous))
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .onDelete(perform: removeModels)

                    HStack(spacing: 10) {
                        TextField(String(localized: "setting.service.add_model_placeholder"), text: $newModelID)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.done)
                            .onSubmit(addManualModel)
                        Button(String(localized: "add")) {
                            addManualModel()
                        }
                        .fontWeight(.medium)
                        .disabled(newModelID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                } header: {
                    Text(String(localized: "setting.service.models"))
                } footer: {
                    Text(String(localized: "setting.service.models_footer"))
                }
                .listRowBackground(AppPalette.surface)
            }

            Section {
                Toggle(String(localized: "setting.service.streaming"), isOn: $draft.enableStreaming)
            }
            .listRowBackground(AppPalette.surface)

            Section {
                Button {
                    Task { await test() }
                } label: {
                    HStack {
                        Text(String(localized: "setting.service.test"))
                            .fontWeight(.medium)
                        Spacer()
                        if testing { ProgressView() }
                    }
                }
                .disabled(testing)
                if let testResult {
                    Text(testResult)
                        .font(.callout)
                        .foregroundStyle(AppPalette.textSecondary)
                        .textSelection(.enabled)
                }
            }
            .listRowBackground(AppPalette.surface)
        }
        .scrollContentBackground(.hidden)
        .background(AppPalette.canvas)
        .navigationTitle(draft.title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showsRemoteModels) {
            RemoteModelsPickerSheet(
                endpoint: draft.endpoint,
                apiKey: apiKey,
                userAgent: draft.userAgent,
                existingModels: draft.selectableModels
            ) { remoteModelIDs, selectedModelIDs in
                applyFetchedModels(remoteModelIDs: remoteModelIDs, selectedModelIDs: selectedModelIDs)
            }
            .appAppearance()
        }
        .onDisappear {
            if !commit() {
                Toast.show(
                    String(localized: "setting.service.keychain_save_failed"),
                    icon: "exclamationmark.triangle.fill"
                )
            }
        }
    }

    // MARK: Private

    @State private var draft: TranslationService
    @State private var apiKey: String
    @State private var newModelID = ""
    @State private var showsRemoteModels = false
    @State private var testing = false
    @State private var testResult: String?

    private let onSave: (TranslationService) -> ()

    private var canFetchModels: Bool {
        (try? OpenAICompatibleClient.modelsURL(from: draft.endpoint)) != nil
    }

    private func addManualModel() {
        let trimmed = newModelID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if !draft.models.contains(trimmed) {
            draft.models.append(trimmed)
        }
        if draft.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            draft.model = trimmed
        }
        newModelID = ""
        _ = commit()
    }

    private func removeModels(at offsets: IndexSet) {
        var list = draft.selectableModels
        list.remove(atOffsets: offsets)
        draft.models = list
        let currentDefault = draft.model.trimmingCharacters(in: .whitespacesAndNewlines)
        if !list.isEmpty, !list.contains(currentDefault) {
            draft.model = list[0]
        }
        _ = commit()
    }

    private func applyFetchedModels(remoteModelIDs: [String], selectedModelIDs: [String]) {
        guard !remoteModelIDs.isEmpty else { return }
        let remoteSet = Set(remoteModelIDs)
        let selectedSet = Set(selectedModelIDs)

        // Preserve manually-added models not in the remote list, and update all remote selections.
        var merged = draft.selectableModels.filter { !remoteSet.contains($0) || selectedSet.contains($0) }
        var seen = Set(merged)
        for id in selectedModelIDs where seen.insert(id).inserted {
            merged.append(id)
        }
        draft.models = merged
        let currentDefault = draft.model.trimmingCharacters(in: .whitespacesAndNewlines)
        if let first = merged.first,
           currentDefault.isEmpty || (remoteSet.contains(currentDefault) && !selectedSet.contains(currentDefault)) {
            draft.model = first
        }
        if commit() {
            NotificationCenter.default.post(name: .mangaModelChoiceDidChange, object: nil)
            Toast.show(
                String(format: String(localized: "setting.service.models_updated %lld"), merged.count),
                icon: "checkmark.circle.fill"
            )
        }
    }

    private func commit() -> Bool {
        draft.endpoint = draft.endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        draft.model = draft.model.trimmingCharacters(in: .whitespacesAndNewlines)
        if !draft.isBilibiliPreset {
            draft.models = draft.selectableModels
            guard draft.saveAPIKey(apiKey.trimmingCharacters(in: .whitespacesAndNewlines)) else { return false }
        }
        onSave(draft)
        return true
    }

    private func test() async {
        guard commit() else {
            testResult = String(localized: "setting.service.keychain_save_failed")
            return
        }
        testing = true
        defer { testing = false }
        let messages = TranslationPromptMode.mangaMode.translationMessages(
            text: "Let's go! We can still make it!", from: .english, to: .simplifiedChinese
        )
        do {
            let reply = try await OpenAICompatibleClient.complete(
                service: draft,
                model: draft.model,
                messages: messages
            )
            testResult = String(localized: "setting.service.test_ok") + reply
        } catch {
            testResult = String(localized: "setting.service.test_failed") + error.localizedDescription
        }
    }
}

// MARK: - RemoteModelsPickerSheet

private struct RemoteModelsPickerSheet: View {
    // MARK: Internal

    let endpoint: String
    let apiKey: String
    let userAgent: String?
    let existingModels: [String]
    let onSave: ([String], [String]) -> ()

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    loadingView
                } else if let errorMessage {
                    errorView(errorMessage)
                } else if remoteModels.isEmpty {
                    emptyView
                } else {
                    modelListView
                }
            }
            .background(AppPalette.canvas)
            .navigationTitle(String(localized: "setting.service.fetch_models"))
            .navigationBarTitleDisplayMode(.inline)
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: Text(String(localized: "setting.service.search_models"))
            )
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "cancel")) { dismiss() }
                }
                ToolbarItemGroup(placement: .confirmationAction) {
                    if !isLoading {
                        Button {
                            Task { await loadModels() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .accessibilityLabel(String(localized: "browser.reload"))
                    }
                    Button(saveButtonTitle) {
                        let orderedSelected = remoteModels.filter { selectedIDs.contains($0) }
                        onSave(remoteModels, orderedSelected)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(isLoading || errorMessage != nil || remoteModels.isEmpty)
                }
            }
            .task {
                await loadModels()
            }
        }
        .tint(AppPalette.accent)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var remoteModels: [String] = []
    @State private var selectedIDs = Set<String>()
    @State private var searchText = ""
    @State private var selectedGroup = ""
    @State private var showSelectedOnly = false
    @State private var isLoading = true
    @State private var errorMessage: String?

    private var saveButtonTitle: String {
        if selectedIDs.isEmpty {
            return String(localized: "save")
        }
        return String(format: String(localized: "setting.service.save_selected %lld"), selectedIDs.count)
    }

    private var modelGroups: [String] {
        var seen = Set<String>()
        return remoteModels.compactMap(groupName(for:)).filter { seen.insert($0).inserted }
    }

    private var filteredModels: [String] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return remoteModels.filter { model in
            if showSelectedOnly, !selectedIDs.contains(model) { return false }
            if !selectedGroup.isEmpty, groupName(for: model) != selectedGroup { return false }
            if !query.isEmpty, !model.localizedCaseInsensitiveContains(query) { return false }
            return true
        }
    }

    private var isAllFilteredSelected: Bool {
        !filteredModels.isEmpty && filteredModels.allSatisfy { selectedIDs.contains($0) }
    }

    private var loadingView: some View {
        VStack(spacing: 12) {
            ProgressView()
                .controlSize(.regular)
            Text(String(localized: "setting.service.loading_models"))
                .font(.subheadline)
                .foregroundStyle(AppPalette.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyView: some View {
        VStack(spacing: 12) {
            Image(systemName: "tray")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(AppPalette.textTertiary)
            Text(String(localized: "setting.service.no_models_found"))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(AppPalette.textPrimary)
            Button(String(localized: "setting.service.retry")) {
                Task { await loadModels() }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(AppPalette.accent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var modelListView: some View {
        VStack(spacing: 0) {
            filterHeader
            Rectangle()
                .fill(AppPalette.separator)
                .frame(height: 0.5)

            if filteredModels.isEmpty {
                VStack(spacing: 8) {
                    Text(String(localized: "setting.service.no_matching_models"))
                        .font(.subheadline)
                        .foregroundStyle(AppPalette.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    Section {
                        ForEach(filteredModels, id: \.self) { modelID in
                            let selected = selectedIDs.contains(modelID)
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                if selected {
                                    selectedIDs.remove(modelID)
                                } else {
                                    selectedIDs.insert(modelID)
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 20, weight: .regular))
                                        .foregroundStyle(selected ? AppPalette.accent : AppPalette.textTertiary)
                                    Text(modelID)
                                        .font(.subheadline)
                                        .foregroundStyle(AppPalette.textPrimary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Spacer(minLength: 4)
                                }
                                .padding(.vertical, 2)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .listRowBackground(AppPalette.surface)
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
                .background(AppPalette.canvas)
            }
        }
    }

    private var filterHeader: some View {
        VStack(spacing: 8) {
            if modelGroups.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        groupChip(title: String(localized: "setting.service.group_all"), value: "")
                        ForEach(modelGroups, id: \.self) { group in
                            groupChip(title: group, value: group)
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }

            HStack(spacing: 8) {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    toggleSelectAllFiltered()
                } label: {
                    Text(String(localized: isAllFilteredSelected
                            ? "setting.service.deselect_all"
                            : "setting.service.select_all"))
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(AppPalette.textPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(AppPalette.surface, in: Capsule(style: .continuous))
                        .overlay(Capsule(style: .continuous).strokeBorder(AppPalette.separator, lineWidth: 0.5))
                }
                .buttonStyle(TactileButtonStyle())
                .disabled(filteredModels.isEmpty)

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    showSelectedOnly.toggle()
                } label: {
                    HStack(spacing: 4) {
                        if showSelectedOnly {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .bold))
                        }
                        Text(String(
                            format: String(localized: "setting.service.selected_only %lld"),
                            selectedIDs.count
                        ))
                        .font(.footnote.weight(.medium))
                    }
                    .foregroundStyle(showSelectedOnly ? AppPalette.accent : AppPalette.textPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        showSelectedOnly ? AppPalette.accentSoft : AppPalette.surface,
                        in: Capsule(style: .continuous)
                    )
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(
                                showSelectedOnly ? AppPalette.accent.opacity(0.35) : AppPalette.separator,
                                lineWidth: 0.5
                            )
                    )
                }
                .buttonStyle(TactileButtonStyle())
                .disabled(selectedIDs.isEmpty && !showSelectedOnly)

                Spacer()

                Text("\(filteredModels.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(AppPalette.textTertiary)
            }
            .padding(.horizontal, 16)
        }
        .padding(.vertical, 10)
        .background(AppPalette.canvas)
    }

    private func groupChip(title: String, value: String) -> some View {
        let active = selectedGroup == value
        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            selectedGroup = value
        } label: {
            Text(title)
                .font(.caption.weight(active ? .semibold : .medium))
                .foregroundStyle(active ? .white : AppPalette.textSecondary)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(
                    active ? AppPalette.accent : AppPalette.surfaceSecondary,
                    in: Capsule(style: .continuous)
                )
        }
        .buttonStyle(TactileButtonStyle())
    }

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(AppPalette.warning)
                .frame(width: 54, height: 54)
                .background(AppPalette.surfaceSecondary, in: Circle())

            VStack(spacing: 6) {
                Text(String(localized: "setting.service.fetch_failed_title"))
                    .font(.headline)
                    .foregroundStyle(AppPalette.textPrimary)
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(AppPalette.textSecondary)
                    .multilineTextAlignment(.center)
                    .textSelection(.enabled)
            }

            Button {
                Task { await loadModels() }
            } label: {
                Text(String(localized: "setting.service.retry"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 9)
                    .background(AppPalette.accent, in: Capsule(style: .continuous))
            }
            .buttonStyle(TactileButtonStyle())
        }
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func groupName(for modelID: String) -> String? {
        guard let slash = modelID.firstIndex(of: "/") else { return nil }
        let prefix = String(modelID[..<slash]).trimmingCharacters(in: .whitespacesAndNewlines)
        return prefix.isEmpty ? nil : prefix
    }

    private func toggleSelectAllFiltered() {
        if isAllFilteredSelected {
            for id in filteredModels { selectedIDs.remove(id) }
        } else {
            selectedIDs.formUnion(filteredModels)
        }
    }

    @MainActor
    private func loadModels() async {
        isLoading = true
        errorMessage = nil
        do {
            let fetched = try await OpenAICompatibleClient.fetchModels(
                endpoint: endpoint,
                apiKey: apiKey,
                userAgent: userAgent
            )
            remoteModels = fetched
            let existingSet = Set(existingModels)
            selectedIDs = Set(fetched.filter { existingSet.contains($0) })
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

// MARK: - PromptEditor

private struct PromptEditor: View {
    // MARK: Lifecycle

    init(mode: TranslationPromptMode, onSave: @escaping (TranslationPromptMode) -> ()) {
        self.onSave = onSave
        _draft = State(initialValue: mode)
    }

    // MARK: Internal

    var body: some View {
        Form {
            if !draft.isBuiltIn {
                Section {
                    TextField(String(localized: "setting.prompt.name"), text: $draft.name)
                }
                .listRowBackground(AppPalette.surface)
            }
            Section {
                TextField("", text: $draft.systemPrompt, axis: .vertical)
                    .lineLimit(6 ... 20)
                    .font(.callout)
            } header: {
                Text(String(localized: "setting.prompt.system"))
            }
            .listRowBackground(AppPalette.surface)

            Section {
                TextField(
                    String(localized: "setting.prompt.user_placeholder"),
                    text: $draft.userPrompt,
                    axis: .vertical
                )
                .lineLimit(3 ... 12)
                .font(.callout)
            } header: {
                Text(String(localized: "setting.prompt.user"))
            } footer: {
                Text(String(localized: "setting.prompt.footer"))
            }
            .listRowBackground(AppPalette.surface)

            if draft.isBuiltIn {
                Section {
                    Button(String(localized: "setting.prompt.restore")) {
                        if let builtIn = TranslationPromptMode.builtInDefaults.first(where: { $0.id == draft.id }) {
                            draft = builtIn
                        }
                    }
                }
                .listRowBackground(AppPalette.surface)
            }
        }
        .scrollContentBackground(.hidden)
        .background(AppPalette.canvas)
        .navigationTitle(draft.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { onSave(draft) }
    }

    // MARK: Private

    @State private var draft: TranslationPromptMode

    private let onSave: (TranslationPromptMode) -> ()
}

// MARK: - LicensesView

private struct LicensesView: View {
    // MARK: Internal

    var body: some View {
        List {
            ForEach(Self.notices, id: \.0) { title, file in
                NavigationLink(title) {
                    ScrollView {
                        Text(Self.text(file))
                            .font(.caption.monospaced())
                            .foregroundStyle(AppPalette.textPrimary)
                            .padding()
                            .textSelection(.enabled)
                    }
                    .background(AppPalette.canvas)
                    .navigationTitle(title)
                }
                .listRowBackground(AppPalette.surface)
            }
        }
        .scrollContentBackground(.hidden)
        .background(AppPalette.canvas)
        .navigationTitle(String(localized: "setting.about.licenses"))
    }

    // MARK: Private

    private static let notices = [
        ("YMtranslate / Easydict (GPL-3.0)", "LICENSE"),
        ("ONNX Runtime (MIT)", "onnxruntime-LICENSE"),
        ("Comic Text Detector (GPL-3.0)", "ComicTextDetector-NOTICE"),
        ("BubblePop", "BubblePop-LICENSE"),
        ("PP-OCRv6 / manga-ocr", "OCR-Models-NOTICE"),
    ]

    private static func text(_ name: String) -> String {
        guard let url = Bundle.main.url(forResource: name, withExtension: "txt", subdirectory: "Licenses"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return text
    }
}
