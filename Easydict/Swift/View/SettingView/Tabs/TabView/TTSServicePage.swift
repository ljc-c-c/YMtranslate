//
//  Copyright © 2026 izual. All rights reserved.
//

import AVFoundation
import Defaults
import SFSafeSymbols
import SwiftUI

// MARK: - TTSServicePage

/// Services settings page for choosing the text to speech service: built-in voices,
/// custom OpenAI-compatible endpoints (several profiles) and installed TTS plugins.
struct TTSServicePage: View {
    // MARK: Internal

    var body: some View {
        Form {
            Section {
                ForEach(TTSServiceType.allCases.filter { $0 != .custom }, id: \.self) { option in
                    ServiceChoiceRow(
                        icon: .asset(option.rawValue),
                        title: String(localized: option.localizedStringResource),
                        badge: String(localized: option == .apple ? "service_page.badge.offline" :
                            "service_page.badge.online"),
                        isSelected: selectedID == option.rawValue
                    ) {
                        selectedID = option.rawValue
                    }
                }
            } header: {
                Text("service_page.tts.header")
            }

            Section {
                ForEach(profiles) { profile in
                    ServiceChoiceRow(
                        icon: .symbol("waveform"),
                        title: profile.displayName,
                        badge: String(localized: "service_page.badge.custom"),
                        isSelected: selectedID == profile.serviceID
                    ) {
                        selectedID = profile.serviceID
                    }
                }
                ForEach(plugins) { plugin in
                    ServiceChoiceRow(
                        icon: .symbol("puzzlepiece.extension.fill"),
                        title: plugin.name,
                        badge: String(localized: "service_page.badge.plugin"),
                        isSelected: selectedID == plugin.serviceID
                    ) {
                        selectedID = plugin.serviceID
                    }
                }
                HStack(spacing: 8) {
                    SettingActionButton(
                        "common.add",
                        help: "service_page.tts.add_custom",
                        symbol: .plus,
                        isCompact: true
                    ) {
                        addProfile()
                    }
                    SettingActionButton(
                        "common.install_plugin",
                        help: "plugin.install",
                        symbol: .puzzlepieceExtension,
                        isCompact: true
                    ) {
                        BobPluginInstallFlow.chooseAndInstall()
                    }
                }
            } header: {
                Text("service_page.tts.custom_section")
            } footer: {
                Text("service_page.tts.custom_hint")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let index = selectedProfileIndex {
                profileEditor(index)
            } else if let plugin = selectedPlugin {
                Section {
                    Text(String(format: String(localized: "service_page.tts.plugin_hint %@"), plugin.name))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            if selectedProfileIndex != nil || selectedPlugin != nil {
                previewSection
            }

            youdaoSection
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .onAppear {
            // Materialize the migrated selection so the radio state always reflects one id.
            if ttsServiceID.isEmpty {
                ttsServiceID = TTSSelection.currentID
            }
            fallBackIfMissing()
        }
        .onReceive(NotificationCenter.default.publisher(for: .bobPluginsDidChange)) { _ in
            plugins = BobPluginManager.shared.plugins(in: .tts)
            fallBackIfMissing()
        }
    }

    // MARK: Private

    @State private var profiles = CustomTTSProfileStore.profiles
    @State private var plugins = BobPluginManager.shared.plugins(in: .tts)
    @State private var previewText = String(localized: "service_page.tts.preview_default_text")
    @StateObject private var previewPlayer = TTSPreviewPlayer()

    @Environment(\.settingFeedback) private var feedback

    @Default(.ttsServiceID) private var ttsServiceID
    @Default(.preferYoudaoTTSForEnglishWord) private var preferYoudaoTTSForEnglishWord

    private var selectedID: String {
        get { ttsServiceID.isEmpty ? TTSSelection.currentID : ttsServiceID }
        nonmutating set { ttsServiceID = newValue }
    }

    private var selectedProfileIndex: Int? {
        profiles.firstIndex { $0.serviceID == selectedID }
    }

    private var selectedPlugin: BobPluginInfo? {
        plugins.first { $0.serviceID == selectedID }
    }

    private var youdaoSection: some View {
        let title: LocalizedStringKey = "setting.advance.prefer_youdao_tts_for_english_word"
        let binding = $preferYoudaoTTSForEnglishWord.reportingChanges { on in
            feedback?.show(on ? .enabled : .disabled, title: Text(title))
        }
        return Section {
            Toggle(isOn: binding) {
                AdvancedTabItemView(
                    tint: .indigo,
                    glyph: .youdaoVoice,
                    labelText: title,
                    subtitleText: "setting.advance.prefer_youdao_tts_for_english_word_desc"
                )
            }
        }
    }

    private var previewSection: some View {
        Section {
            HStack(spacing: 10) {
                TextField("service_page.tts.preview_text", text: $previewText)
                SettingActionButton(
                    "service_page.tts.preview", symbol: .playFill, role: .tinted(), isCompact: true,
                    isLoading: previewPlayer.isLoading
                ) {
                    previewPlayer.play(previewText, serviceID: selectedID)
                }
                .disabled(previewPlayer.isLoading || previewText.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let errorMessage = previewPlayer.errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            } else if previewPlayer.succeeded {
                Label("service_page.tts.preview_ok", systemImage: "checkmark.circle.fill")
                    .font(.footnote)
                    .foregroundStyle(.green)
            }
        }
    }

    private func profileEditor(_ index: Int) -> some View {
        let profile = Binding<CustomTTSProfile>(
            get: { profiles[index] },
            set: { newValue in
                profiles[index] = newValue
                CustomTTSProfileStore.profiles = profiles
            }
        )
        return Section {
            TextField("service_page.ocr.vision.name", text: profile.name, prompt: Text("custom_tts.name"))
            TextField(
                "service_page.tts.endpoint",
                text: profile.endpoint,
                prompt: Text(verbatim: "https://api.openai.com/v1/audio/speech")
            )
            SecureField(
                "service_page.tts.api_key",
                text: profile.apiKey,
                prompt: Text("service_page.tts.api_key_prompt")
            )
            TextField("service_page.tts.model", text: profile.model, prompt: Text(verbatim: "gpt-4o-mini-tts"))
            TextField("service_page.tts.voice", text: profile.voice, prompt: Text(verbatim: "alloy"))
            LabeledContent("service_page.tts.speed") {
                HStack(spacing: 10) {
                    Slider(value: profile.speed, in: 0.5 ... 2.0, step: 0.05)
                        .frame(width: 180)
                    Text(String(format: "%.2fx", profile.wrappedValue.speed))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 48, alignment: .trailing)
                }
            }
            HStack {
                Spacer()
                SettingActionButton(
                    "common.delete",
                    help: "service_page.tts.delete_custom",
                    symbol: .trash,
                    role: .destructive,
                    isCompact: true
                ) {
                    deleteProfile(at: index)
                }
            }
        } header: {
            Text("service_page.tts.custom_header")
        }
    }

    private func addProfile() {
        var profile = CustomTTSProfile()
        profile.name = String(format: String(localized: "service_page.tts.profile_name %lld"), profiles.count + 1)
        profiles.append(profile)
        CustomTTSProfileStore.profiles = profiles
        selectedID = profile.serviceID
    }

    private func deleteProfile(at index: Int) {
        let removed = profiles.remove(at: index)
        CustomTTSProfileStore.profiles = profiles
        if selectedID == removed.serviceID {
            selectedID = ServiceType.youdao.rawValue
        }
    }

    /// A deleted profile or uninstalled plugin falls back to Youdao.
    private func fallBackIfMissing() {
        let id = selectedID
        let isCustom = id.hasPrefix(ServiceType.customTTS.rawValue)
        let isPlugin = BobPluginManager.pluginIdentifier(fromServiceID: id) != nil
        if (isCustom && selectedProfileIndex == nil) || (isPlugin && selectedPlugin == nil) {
            selectedID = ServiceType.youdao.rawValue
        }
    }
}

// MARK: - TTSPreviewPlayer

/// Speaks a sample through the selected custom profile or plugin and reports errors on the page.
@MainActor
private final class TTSPreviewPlayer: ObservableObject {
    // MARK: Internal

    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var succeeded = false

    func play(_ text: String, serviceID: String) {
        isLoading = true
        errorMessage = nil
        succeeded = false
        Task {
            do {
                guard let service = QueryServiceFactory.shared.service(withTypeId: serviceID) else {
                    throw QueryError(type: .parameter, message: String(localized: "plugin.error.not_installed"))
                }
                let fileURL: URL
                if let customService = service as? CustomTTSService {
                    fileURL = try await customService.synthesize(text, useCache: false)
                } else {
                    let language = AppleLanguageDetector().detectLanguage(text: text)
                    guard let location = try await service.textToAudio(text, fromLanguage: language, accent: nil) else {
                        throw QueryError(type: .noResult)
                    }
                    if let remote = URL(string: location), remote.scheme == "http" || remote.scheme == "https" {
                        let (downloaded, _) = try await URLSession.shared.download(from: remote)
                        fileURL = downloaded
                    } else {
                        fileURL = URL(fileURLWithPath: location)
                    }
                }
                let player = try AVAudioPlayer(contentsOf: fileURL)
                self.player = player
                player.play()
                succeeded = true
            } catch {
                errorMessage = error.localizedDescription
            }
            isLoading = false
        }
    }

    // MARK: Private

    private var player: AVAudioPlayer?
}
