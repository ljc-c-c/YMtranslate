//
//  Copyright © 2026 izual. All rights reserved.
//

import Defaults
import SFSafeSymbols
import SwiftUI

// MARK: - MangaTranslationSettingsPage

struct MangaTranslationSettingsPage: View {
    // MARK: Internal

    var body: some View {
        SettingPageScaffold(page: .mangaTranslation) {
            SettingCard {
                SettingPickerRow(
                    glyph: .textScan,
                    tint: .green,
                    title: "setting.manga.ocr",
                    subtitle: "local_ocr.manga.language_guidance",
                    selection: $ocrID
                ) {
                    Text("setting.manga.follow_ocr").tag("")
                    options(ocrOptions, selection: ocrID)
                }
                SettingDivider()
                SettingPickerRow(
                    glyph: .translate,
                    tint: .blue,
                    title: "setting.manga.service",
                    selection: $serviceID
                ) {
                    Text("setting.manga.follow_custom_api").tag("")
                    options(serviceOptions, selection: serviceID)
                }
                SettingDivider()
                SettingPickerRow(
                    glyph: .translate,
                    tint: .indigo,
                    title: "setting.manga.secondary_service",
                    subtitle: "setting.manga.secondary_service_description",
                    selection: $secondaryID
                ) {
                    Text("setting.manga.secondary_none").tag("")
                    options(serviceOptions.filter { $0.id != primaryID }, selection: secondaryID)
                }
                SettingDivider()
                SettingPickerRow(
                    glyph: .deck,
                    tint: .teal,
                    title: "setting.manga.concurrency",
                    subtitle: "setting.manga.concurrency_description",
                    selection: concurrencySelection
                ) {
                    ForEach(MangaTranslationPreferences.concurrencyChoices, id: \.self) { count in
                        Text(count, format: .number).tag(count)
                    }
                }
                SettingDivider()
                SettingPickerRow(
                    glyph: .booksInfo,
                    tint: .blue,
                    title: "setting.manga.pretranslation_pages",
                    subtitle: "setting.manga.pretranslation_description",
                    selection: pretranslationSelection
                ) {
                    ForEach(MangaTranslationPreferences.pretranslationChoices, id: \.self) { count in
                        Text(count, format: .number).tag(count)
                    }
                }
                if serviceID.isEmpty || serviceOptions.first(where: { $0.id == serviceID })?
                    .supportsPromptModes == true {
                    SettingDivider()
                    SettingPickerRow(
                        glyph: .pageQuery,
                        tint: .purple,
                        title: "setting.manga.prompt",
                        selection: $promptID
                    ) {
                        Text("setting.manga.follow_prompt").tag("")
                        options(promptOptions, selection: promptID)
                    }
                }
            }
            MangaReaderWebsiteSettings()
        }
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: .ocrModesDidChange)) { _ in refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .serviceHasUpdated)) { _ in refresh() }
    }

    // MARK: Private

    @State private var ocrOptions: [MangaTranslationPreferences.Option] = []
    @State private var serviceOptions: [MangaTranslationPreferences.Option] = []
    @State private var promptOptions: [MangaTranslationPreferences.Option] = []

    @Default(.mangaOCRServiceID) private var ocrID
    @Default(.mangaTranslationServiceID) private var serviceID
    @Default(.mangaSecondaryTranslationServiceID) private var secondaryID
    @Default(.mangaTranslationPromptID) private var promptID
    @Default(.mangaTranslationConcurrency) private var concurrency
    @Default(.mangaPretranslationPageCount) private var pretranslationCount

    /// The main service as it resolves now, so the secondary list leaves it out.
    private var primaryID: String {
        serviceID.isEmpty ? MangaTranslationPreferences.translator()?
            .serviceTypeWithUniqueIdentifier() ?? "" : serviceID
    }

    private var concurrencySelection: Binding<Int> {
        Binding(
            get: { MangaTranslationPreferences.clampedConcurrency(concurrency) },
            set: { concurrency = $0 }
        )
    }

    private var pretranslationSelection: Binding<Int> {
        Binding(
            get: { MangaTranslationPreferences.pretranslationPageCount },
            set: { pretranslationCount = $0 }
        )
    }

    @ViewBuilder
    private func options(_ entries: [MangaTranslationPreferences.Option], selection: String) -> some View {
        ForEach(entries) { entry in
            Text(entry.title).tag(entry.id)
        }
        if !selection.isEmpty, !entries.contains(where: { $0.id == selection }) {
            Text("setting.manga.unavailable").tag(selection)
        }
    }

    private func refresh() {
        ocrOptions = MangaTranslationPreferences.ocrOptions
        serviceOptions = MangaTranslationPreferences.translationOptions
        promptOptions = TranslationPromptModeStore.modes(for: .translation).map {
            .init(id: $0.id, title: $0.displayName)
        }
    }
}

// MARK: - MangaReaderWebsiteSettings

private struct MangaReaderWebsiteSettings: View {
    // MARK: Internal

    var body: some View {
        SettingCard(title: "setting.manga.websites.title", footer: "setting.manga.websites.footer") {
            SettingToggleRow(
                glyph: .globe,
                tint: .blue,
                title: "setting.manga.websites.enabled",
                isOn: $enabled
            )
            SettingDivider()
            if domains.isEmpty {
                Text("setting.manga.websites.empty")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
            } else {
                ForEach(domains.sorted(), id: \.self) { domain in
                    HStack {
                        Text(verbatim: domain)
                            .textSelection(.enabled)
                        Spacer()
                        Button {
                            domains.removeAll { $0 == domain }
                        } label: {
                            Image(systemSymbol: .minusCircle)
                        }
                        .buttonStyle(.borderless)
                        .help(Text("setting.manga.websites.remove"))
                        .accessibilityLabel(Text("setting.manga.websites.remove"))
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                }
            }
            Divider()
            HStack(spacing: 10) {
                TextField("setting.manga.websites.domain", text: $input, prompt: Text(verbatim: "example.com"))
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(addDomain)
                Button("service_page.add.confirm", action: addDomain)
                    .disabled(candidate == nil || domains.contains(candidate ?? ""))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .onChange(of: enabled) { _ in MangaDexTranslation.shared.readerPreferencesDidChange() }
        .onChange(of: domains) { _ in MangaDexTranslation.shared.readerPreferencesDidChange() }
    }

    // MARK: Private

    @State private var input = ""

    @Default(.mangaAutomaticReaderEnabled) private var enabled
    @Default(.mangaAutomaticReaderDomains) private var domains

    private var candidate: String? { MangaTranslationPreferences.websiteDomain(from: input) }

    private func addDomain() {
        guard let domain = candidate, MangaTranslationPreferences.addAutomaticReaderDomain(domain) else { return }
        input = ""
    }
}
