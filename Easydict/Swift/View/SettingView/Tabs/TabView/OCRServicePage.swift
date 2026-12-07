//
//  Copyright © 2026 izual. All rights reserved.
//

import Defaults
import SFSafeSymbols
import SwiftUI

// MARK: - OCRServicePage

/// Services settings page for choosing the text recognition (OCR) service.
struct OCRServicePage: View {
    // MARK: Internal

    var body: some View {
        Form {
            Section {
                ServiceChoiceRow(
                    icon: .asset(ServiceType.apple.rawValue),
                    title: String(localized: "setting.advance.ocr_service.apple"),
                    badge: String(localized: "service_page.badge.offline"),
                    isSelected: ocrServiceID == ServiceType.apple.rawValue
                ) {
                    OCRModeSwitcher.select(ServiceType.apple.rawValue, in: nil)
                }

                ForEach(services) { service in
                    HStack(spacing: 12) {
                        ServiceChoiceRow(
                            icon: Self.icon(for: service.metadata),
                            title: service.metadata.title,
                            badge: Self.badge(for: service.metadata),
                            isSelected: ocrServiceID == service.id
                        ) {
                            OCRModeSwitcher.select(service.id, in: nil)
                        }
                        if service.metadata.serviceType == .customOpenAI {
                            Button {
                                visionEditor = .edit(service.id)
                            } label: {
                                Label("service_page.ocr.vision.edit", systemSymbol: .pencil)
                                    .labelStyle(.iconOnly)
                            }
                            .buttonStyle(.borderless)
                            .help(String(localized: "service_page.ocr.vision.edit"))
                        }
                    }
                }
                Button {
                    visionEditor = .add
                } label: {
                    Label("service_page.ocr.add_vision", systemSymbol: .plusCircle)
                }
            } header: {
                Text("service_page.ocr.header")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("setting.advance.ocr_service.description")
                    Text("service_page.ocr.custom_hint")
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Section {
                ForEach(LocalOCRModel.allCases) { model in
                    LocalOCRModelRow(model: model)
                }
            } header: {
                Text("local_ocr.section.header")
            } footer: {
                Group {
                    if EZOnnxSession.isRuntimeAvailable() {
                        Text("local_ocr.section.footer")
                    } else {
                        Text("unsupported_service_type_error")
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Section {
                ForEach([ServiceType.apple.rawValue] + services.map(\.id), id: \.self) { identifier in
                    SwitcherCheckboxRow(
                        title: OCRModeSwitcher.shortTitle(for: identifier),
                        isChecked: switcherIDs.contains(identifier),
                        isCurrent: ocrServiceID == identifier
                    ) {
                        toggleSwitcher(identifier)
                    }
                }
            } header: {
                Text("local_ocr.switcher.header")
            } footer: {
                Text("local_ocr.switcher.footer")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Section {
                Button {
                    BobPluginInstallFlow.chooseAndInstall()
                } label: {
                    Label("plugin.install", systemImage: "puzzlepiece.extension")
                }
            } header: {
                Text("service_page.add.header")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .onAppear {
            refresh()
            if ocrServiceID != ServiceType.apple.rawValue,
               !services.contains(where: { $0.id == ocrServiceID }) {
                OCRModeSwitcher.select(LocalOCRModel.defaultOCRServiceID, in: nil)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .bobPluginsDidChange)) { _ in refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .ocrModesDidChange)) { _ in refresh() }
        .sheet(item: $visionEditor) { selection in
            OCRVisionModelSheet(selection: selection)
        }
    }

    // MARK: Private

    private struct ServiceOption: Identifiable {
        let id: String
        let metadata: QueryServiceMetadata
    }

    @State private var services: [ServiceOption] = []
    @State private var visionEditor: OCRVisionSelection?

    @Default(.ocrServiceID) private var ocrServiceID
    @Default(.ocrSwitcherServiceIDs) private var switcherIDs

    private static func icon(for metadata: QueryServiceMetadata) -> ServiceChoiceRow.Icon {
        switch metadata.serviceType {
        case .bobPlugin: .symbol("puzzlepiece.extension.fill")
        case .localOCR: .symbol("cpu")
        default: .asset(metadata.serviceType.rawValue)
        }
    }

    private static func badge(for metadata: QueryServiceMetadata) -> String {
        switch metadata.serviceType {
        case .bobPlugin: String(localized: "service_page.badge.plugin")
        case .localOCR: String(localized: "service_page.badge.offline")
        default: String(localized: "service_page.badge.online")
        }
    }

    private func refresh() {
        services = DetectManager.ocrServiceIDs.compactMap { identifier in
            QueryServiceFactory.shared.metadata(withTypeId: identifier)
                .map { ServiceOption(id: identifier, metadata: $0) }
        }
    }

    private func toggleSwitcher(_ identifier: String) {
        var ids = switcherIDs.isEmpty ? [ServiceType.apple.rawValue] : switcherIDs
        if ids.contains(identifier) {
            ids.removeAll { $0 == identifier }
        } else {
            ids.append(identifier)
        }
        switcherIDs = ids
        NotificationCenter.default.post(name: .ocrModesDidChange, object: nil)
    }
}

// MARK: - LocalOCRModelRow

/// One local model: download with progress, or delete (red, confirmed) once downloaded; bundled ones are fixed.
private struct LocalOCRModelRow: View {
    // MARK: Internal

    let model: LocalOCRModel

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: model == .manga ? "book.pages.fill" : "doc.text.viewfinder")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.accentColor))
            VStack(alignment: .leading, spacing: 2) {
                Text(model.title)
                Text(model.subtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if case let .failed(message) = state {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .lineLimit(2)
                }
            }
            Spacer()
            controls
        }
        .padding(.vertical, 2)
        .alert(
            String(format: String(localized: "local_ocr.delete.confirm %@"), model.title),
            isPresented: $showDeleteConfirm
        ) {
            Button(String(localized: "local_ocr.delete"), role: .destructive) {
                store.delete(model)
            }
            Button(String(localized: "ocr_history.cancel"), role: .cancel) {}
        } message: {
            Text("local_ocr.delete.message")
        }
    }

    // MARK: Private

    @ObservedObject private var store = LocalOCRModelStore.shared
    @State private var showDeleteConfirm = false

    private var state: LocalOCRModelStore.State {
        store.state(of: model)
    }

    @ViewBuilder private var controls: some View {
        switch state {
        case .failed, .notDownloaded:
            Button {
                store.download(model)
            } label: {
                Label(
                    String(
                        format: String(localized: "local_ocr.download %@"),
                        ByteCountFormatter.string(fromByteCount: model.totalSize, countStyle: .file)
                    ),
                    systemImage: "arrow.down.circle"
                )
            }
            .disabled(!EZOnnxSession.isRuntimeAvailable())
        case let .downloading(progress):
            HStack(spacing: 8) {
                ProgressView(value: progress)
                    .frame(width: 120)
                Text("\(Int(progress * 100))%")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 36, alignment: .trailing)
                Button {
                    store.cancelDownload(model)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(String(localized: "local_ocr.cancel"))
            }
        case .downloaded where model.isBundled:
            // Shipped inside the app: nothing to download or delete.
            Label("local_ocr.bundled", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .font(.footnote)
        case .downloaded:
            HStack(spacing: 10) {
                Label("local_ocr.downloaded", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.footnote)
                Button(role: .destructive) {
                    showDeleteConfirm = true
                } label: {
                    Text("local_ocr.delete")
                        .foregroundStyle(.red)
                }
            }
        }
    }
}

// MARK: - SwitcherCheckboxRow

/// A checkbox row for the query window OCR switcher.
private struct SwitcherCheckboxRow: View {
    let title: String
    let isChecked: Bool
    let isCurrent: Bool
    let toggle: () -> ()

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: isChecked ? "checkmark.square.fill" : "square")
                .font(.system(size: 15))
                .foregroundStyle(isChecked ? Color.accentColor : Color.secondary)
            Text(title)
            if isCurrent {
                Text("local_ocr.switcher.current")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))
            }
            Spacer()
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: toggle)
    }
}

// MARK: - OCRVisionSelection

private enum OCRVisionSelection: Identifiable {
    case add
    case edit(String)

    // MARK: Internal

    var id: String {
        switch self {
        case .add: ""
        case let .edit(identifier): identifier
        }
    }
}

// MARK: - OCRVisionModelSheet

/// Configures an OpenAI-compatible vision model registered exclusively for OCR.
private struct OCRVisionModelSheet: View {
    // MARK: Lifecycle

    init(selection: OCRVisionSelection) {
        let service = CustomOpenAIService()
        self.selection = selection
        switch selection {
        case .add:
            service.uuid = UUID().uuidString
        case let .edit(identifier):
            service.uuid = ServiceIdentifier(identifier).uuid
        }
        self.service = service
        _name = State(initialValue: Defaults[service.nameKey])
        _endpoint = State(initialValue: Defaults[service.endpointKey])
        _apiKey = State(initialValue: Defaults[service.apiKeyKey])
        _model = State(initialValue: Defaults[service.modelKey])
    }

    // MARK: Internal

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Form {
                Section {
                    TextField(
                        "service_page.ocr.vision.name",
                        text: $name,
                        prompt: Text("service_page.ocr.vision.default_name")
                    )
                    TextField(
                        "service_page.tts.endpoint",
                        text: $endpoint,
                        prompt: Text(verbatim: "https://api.siliconflow.cn/v1/chat/completions")
                    )
                    SecureField("service_page.tts.api_key", text: $apiKey)
                    TextField(
                        "service_page.tts.model",
                        text: $model,
                        prompt: Text(verbatim: "Qwen/Qwen2.5-VL-72B-Instruct")
                    )
                } header: {
                    Text(isNew ? "service_page.ocr.add_vision" : "service_page.ocr.vision.edit")
                } footer: {
                    Text("service_page.ocr.vision.hint")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .formStyle(.grouped)

            HStack {
                if !isNew {
                    Button("common.delete", role: .destructive) {
                        showDeleteConfirmation = true
                    }
                }
                Spacer()
                Button(String(localized: "ocr_history.cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(isNew ? "service_page.add.confirm" : "service_page.ocr.vision.save") {
                    save()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 520)
        .alert("service_page.ocr.vision.delete_confirm", isPresented: $showDeleteConfirmation) {
            Button("common.delete", role: .destructive) { delete() }
            Button("ocr_history.cancel", role: .cancel) {}
        }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var endpoint: String
    @State private var apiKey: String
    @State private var model: String
    @State private var showDeleteConfirmation = false

    private let selection: OCRVisionSelection
    private let service: CustomOpenAIService

    private var isNew: Bool {
        if case .add = selection { return true }
        return false
    }

    private var canSave: Bool {
        guard let url = URLComponents(string: endpoint.trim()),
              let scheme = url.scheme?.lowercased(), ["https", "http"].contains(scheme),
              let host = url.host, !host.isEmpty else { return false }
        let modelID = model.trim()
        return !modelID.isEmpty && !modelID.contains(",")
    }

    private func save() {
        guard canSave else { return }
        let identifier = service.serviceTypeWithUniqueIdentifier()
        guard isNew || Defaults[.customOCRServiceIDs].contains(identifier) else { return }
        let displayName = name.trim()
        Defaults[service.nameKey] = displayName.isEmpty
            ? String(localized: "service_page.ocr.vision.default_name")
            : displayName
        Defaults[service.endpointKey] = endpoint.trim()
        Defaults[service.apiKeyKey] = apiKey.trim()
        service.supportedModels = model.trim()
        service.model = model.trim()

        if isNew {
            Defaults[.customOCRServiceIDs].append(identifier)
            OCRModeSwitcher.select(identifier, in: nil)
        } else {
            NotificationCenter.default.post(name: .ocrModesDidChange, object: nil)
        }
        dismiss()
    }

    private func delete() {
        let identifier = service.serviceTypeWithUniqueIdentifier()
        guard Defaults[.customOCRServiceIDs].contains(identifier) else { return }
        Defaults[.customOCRServiceIDs].removeAll { $0 == identifier }
        OCRModeSwitcher.remove(identifier)
        if Defaults[.mangaOCRServiceID] == identifier {
            Defaults[.mangaOCRServiceID] = ""
        }
        Defaults.reset(
            service.nameKey, service.endpointKey, service.apiKeyKey,
            service.supportedModelsKey, service.validModelsKey, service.modelKey
        )
        NotificationCenter.default.post(name: .ocrModesDidChange, object: nil)
        dismiss()
    }
}

// MARK: - ServiceChoiceRow

/// One selectable service in the OCR / TTS pages: icon, name, badge and a radio indicator.
struct ServiceChoiceRow: View {
    // MARK: Internal

    enum Icon {
        case asset(String)
        case symbol(String)
    }

    let icon: Icon
    let title: String
    var badge: String?
    let isSelected: Bool
    /// Off where selecting only shows details instead of changing a setting.
    var reportsSelection = true
    let select: () -> ()

    var body: some View {
        Button {
            let isChange = !isSelected
            select()
            if isChange, reportsSelection {
                feedback?.show(.updated, title: Text(verbatim: title))
            }
        } label: {
            HStack(spacing: 11) {
                iconView
                    .frame(width: 22, height: 22)
                    .frame(width: 30, height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isSelected ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.05))
                    )
                    .scaleEffect(isHovered ? 1.08 : 1)
                Text(title)
                    .fontWeight(isSelected ? .semibold : .regular)
                    .lineLimit(1)
                if let badge {
                    Text(badge)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.primary.opacity(0.08)))
                }
                Spacer()
                ZStack {
                    Circle()
                        .strokeBorder(Color.secondary.opacity(0.4), lineWidth: 1.5)
                        .opacity(isSelected ? 0 : 1)
                    Image(systemName: "checkmark.circle.fill")
                        .resizable()
                        .foregroundStyle(.white, Color.accentColor)
                        .scaleEffect(isSelected ? 1 : 0.2)
                        .opacity(isSelected ? 1 : 0)
                }
                .frame(width: 18, height: 18)
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(SettingPressButtonStyle())
        .animation(SettingMotion.bounce, value: isSelected)
        .onHover { hovering in
            withAnimation(SettingMotion.hover) {
                isHovered = hovering
            }
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: Private

    @State private var isHovered = false
    @Environment(\.settingFeedback) private var feedback

    @ViewBuilder private var iconView: some View {
        switch icon {
        case let .asset(name):
            Image(name)
                .resizable()
                .scaledToFit()
        case let .symbol(name):
            Image(systemName: name)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.accentColor))
        }
    }
}
