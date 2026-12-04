//
//  Copyright © 2026 izual. All rights reserved.
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - PluginsSettingsPage

/// Settings page listing installed Bob-format plugins, with install, options and uninstall.
struct PluginsSettingsPage: View {
    // MARK: Internal

    var body: some View {
        VStack(spacing: 0) {
            SettingPageHeader(page: .plugins) {
                SettingStatusChip(text: Text(verbatim: "\(plugins.count)"), tint: .pink)
            }
            // Lines up with the grouped form below, which caps its own width.
            .padding(.horizontal, 20)
            .frame(maxWidth: 640)
            .padding(.top, 20)
            .padding(.bottom, 4)

            pluginForm
        }
        .background(SettingPageBackground(tint: .pink))
        .overlay {
            ZStack {
                if isDropTargeted {
                    PluginDropOverlay()
                        .transition(.scale(scale: 0.96).combined(with: .opacity))
                }
            }
            .animation(SettingMotion.spring, value: isDropTargeted)
            .allowsHitTesting(false)
        }
        .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted, perform: handleDrop)
        .onReceive(NotificationCenter.default.publisher(for: .bobPluginsDidChange)) { _ in
            withAnimation(SettingMotion.spring) {
                plugins = BobPluginManager.shared.plugins
            }
        }
    }

    // MARK: Private

    @State private var plugins = BobPluginManager.shared.plugins
    @State private var selectedID: String?
    @State private var isDropTargeted = false

    private var selectedPlugin: BobPluginInfo? {
        plugins.first { $0.id == selectedID } ?? plugins.first
    }

    private var pluginForm: some View {
        Form {
            Section {
                if plugins.isEmpty {
                    SettingEmptyState(glyph: .pagePlugins, tint: .pink, title: "plugin.page.empty")
                } else {
                    ForEach(plugins) { plugin in
                        ServiceChoiceRow(
                            icon: .symbol(plugin.category.symbolName),
                            title: plugin.name,
                            badge: "\(plugin.category.title) \(plugin.version)",
                            isSelected: plugin.id == selectedPlugin?.id,
                            reportsSelection: false
                        ) {
                            selectedID = plugin.id
                        }
                    }
                }
                Button {
                    if let info = BobPluginInstallFlow.chooseAndInstall() {
                        selectedID = info.id
                    }
                } label: {
                    Label("plugin.install", systemImage: "plus.circle")
                }
            } header: {
                Text("plugin.page.installed")
            } footer: {
                Text("plugin.page.footer")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let selectedPlugin {
                BobPluginDetailView(plugin: selectedPlugin)
                    .id(selectedPlugin.id)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
            guard let url else { return }
            DispatchQueue.main.async {
                if let info = BobPluginInstallFlow.install(url) {
                    selectedID = info.id
                }
            }
        }
        return true
    }
}

// MARK: - PluginDropOverlay

/// Shown while a plugin file is dragged over the page.
private struct PluginDropOverlay: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        ZStack {
            shape.fill(.regularMaterial)
            shape.fill(Color.accentColor.opacity(0.08))
            shape.strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
            SettingEmptyState(glyph: .pagePlugins, tint: .pink, title: "setting.plugins.drop_hint")
        }
        .padding(14)
    }
}

// MARK: - BobPluginDetailView

/// Sections describing one plugin: info, options generated from `info.json`, validate and uninstall.
/// Placed inside a Form (the Plugins page, or the translation page's service detail).
struct BobPluginDetailView: View {
    // MARK: Lifecycle

    init(plugin: BobPluginInfo) {
        self.plugin = plugin
        _values = State(initialValue: BobPluginManager.shared.optionValues(for: plugin))
    }

    // MARK: Internal

    let plugin: BobPluginInfo

    var body: some View {
        Section {
            LabeledContent("plugin.detail.category", value: plugin.category.title)
            LabeledContent("plugin.detail.version", value: plugin.version)
            if let author = plugin.author, !author.isEmpty {
                LabeledContent("plugin.detail.author", value: author)
            }
            if let homepage = plugin.homepage, let url = URL(string: homepage) {
                LabeledContent("plugin.detail.homepage") {
                    Link(homepage, destination: url)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        } header: {
            Text(plugin.name)
        } footer: {
            if let summary = plugin.summary, !summary.isEmpty {
                Text(summary)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }

        if !plugin.options.isEmpty {
            Section("plugin.detail.options") {
                ForEach(plugin.options) { option in
                    optionRow(option)
                }
            }
        }

        Section {
            HStack(spacing: 12) {
                Button {
                    validate()
                } label: {
                    if isValidating {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("plugin.validate", systemImage: "checkmark.shield")
                    }
                }
                .disabled(isValidating)

                if let validationMessage {
                    Text(validationMessage.text)
                        .font(.footnote)
                        .foregroundStyle(validationMessage.isError ? .red : .green)
                        .textSelection(.enabled)
                        .lineLimit(3)
                }

                Spacer()

                Button(role: .destructive) {
                    showUninstallConfirm = true
                } label: {
                    Label("plugin.uninstall", systemImage: "trash")
                }
            }
        }
        .alert(
            String(format: String(localized: "plugin.uninstall.confirm %@"), plugin.name),
            isPresented: $showUninstallConfirm
        ) {
            Button(String(localized: "plugin.uninstall"), role: .destructive) {
                BobPluginManager.shared.uninstall(plugin.identifier)
            }
            Button(String(localized: "ocr_history.cancel"), role: .cancel) {}
        }
    }

    // MARK: Private

    private struct ValidationMessage {
        let text: String
        let isError: Bool
    }

    @State private var values: [String: String]
    @State private var isValidating = false
    @State private var validationMessage: ValidationMessage?
    @State private var showUninstallConfirm = false

    @ViewBuilder
    private func optionRow(_ option: BobPluginInfo.Option) -> some View {
        let binding = Binding<String>(
            get: { values[option.identifier] ?? option.defaultValue },
            set: { newValue in
                values[option.identifier] = newValue
                BobPluginManager.shared.setOptionValue(newValue, for: option.identifier, plugin: plugin)
                validationMessage = nil
            }
        )
        VStack(alignment: .leading, spacing: 4) {
            if option.type == "menu", !option.menuValues.isEmpty {
                Picker(option.title, selection: binding) {
                    ForEach(option.menuValues, id: \.value) { item in
                        Text(item.title).tag(item.value)
                    }
                }
            } else if option.isSecure {
                SecureField(option.title, text: binding, prompt: option.placeholder.map { Text($0) })
            } else {
                TextField(option.title, text: binding, prompt: option.placeholder.map { Text($0) })
            }
            if let desc = option.desc, !desc.isEmpty {
                Text(desc)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func validate() {
        isValidating = true
        validationMessage = nil
        Task {
            do {
                let valid = try await BobPluginManager.shared.validate(plugin.identifier)
                validationMessage = ValidationMessage(
                    text: String(localized: valid ? "plugin.validate.ok" : "plugin.validate.failed"),
                    isError: !valid
                )
            } catch {
                validationMessage = ValidationMessage(text: error.localizedDescription, isError: true)
            }
            isValidating = false
        }
    }
}

// MARK: - BobPluginInstallFlow

/// Picks a `.bobplugin` file (or unpacked plugin folder), installs it and reports the outcome.
@MainActor
enum BobPluginInstallFlow {
    @discardableResult
    static func chooseAndInstall() -> BobPluginInfo? {
        let panel = NSOpenPanel()
        panel.title = String(localized: "plugin.install")
        panel.message = String(localized: "plugin.install.panel_message")
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return install(url)
    }

    @discardableResult
    static func install(_ url: URL) -> BobPluginInfo? {
        let alert = NSAlert()
        do {
            let info = try BobPluginManager.shared.install(from: url)
            alert.alertStyle = .informational
            alert.messageText = String(format: String(localized: "plugin.install.success %@"), info.name)
            alert.informativeText = String(localized: info.category.installHint)
            alert.runModal()
            return info
        } catch {
            alert.alertStyle = .warning
            alert.messageText = String(localized: "plugin.install.failed")
            alert.informativeText = error.localizedDescription
            alert.runModal()
            return nil
        }
    }
}

// MARK: - BobPluginInfo.Category + Display

extension BobPluginInfo.Category {
    var title: String {
        switch self {
        case .translate: String(localized: "service_page.translation")
        case .ocr: String(localized: "service_page.ocr")
        case .tts: String(localized: "service_page.tts")
        }
    }

    var symbolName: String {
        switch self {
        case .translate: "character.book.closed.fill"
        case .ocr: "text.viewfinder"
        case .tts: "waveform"
        }
    }

    /// Where the installed plugin shows up.
    var installHint: String.LocalizationValue {
        switch self {
        case .translate: "plugin.install.hint.translate"
        case .ocr: "plugin.install.hint.ocr"
        case .tts: "plugin.install.hint.tts"
        }
    }
}
