//
//  ServiceTab.swift
//  Easydict
//
//  Created by phlpsong on 2024/1/6.
//  Copyright © 2024 izual. All rights reserved.
//

import Combine
import Foundation
import SwiftUI

// MARK: - ServiceTab

struct ServiceTab: View {
    // MARK: Lifecycle

    init(initialPage: Page = .translation) {
        _page = State(initialValue: initialPage)
    }

    // MARK: Internal

    /// The three service categories, each configured on its own page.
    enum Page: String, CaseIterable, Identifiable {
        case translation
        case ocr
        case tts

        // MARK: Internal

        var id: String { rawValue }

        var titleKey: LocalizedStringKey {
            switch self {
            case .translation: "service_page.translation"
            case .ocr: "service_page.ocr"
            case .tts: "service_page.tts"
            }
        }

        var glyph: SettingGlyph {
            switch self {
            case .translation: .translate
            case .ocr: .textScan
            case .tts: .speech
            }
        }

        var tint: SettingTint {
            switch self {
            case .translation: .blue
            case .ocr: .green
            case .tts: .purple
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            SettingPageHeader(page: .service) {
                SettingSegmentedBar(
                    segments: Page.allCases.map {
                        SettingSegment(value: $0, title: Text($0.titleKey), glyph: $0.glyph, tint: $0.tint)
                    },
                    selection: $page
                )
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 12)

            Divider()

            Group {
                switch page {
                case .translation:
                    translationPage
                case .ocr:
                    OCRServicePage()
                case .tts:
                    TTSServicePage()
                }
            }
            .id(page)
            .modifier(SettingEntrance(order: 0))
        }
        .background(SettingPageBackground(tint: page.tint))
    }

    // MARK: Private

    @State private var page: Page

    @StateObject private var viewModel: ServiceTabViewModel = .init()

    private let serviceHasUpdatedNotification = NotificationCenter.default
        .publisher(for: .serviceHasUpdated)
        .receive(on: DispatchQueue.main)

    /// A plain stack instead of `HSplitView`: the split view builds an AppKit split controller with a
    /// hosting view per pane on every visit and was most of the cost of opening this page.
    private var translationPage: some View {
        HStack(spacing: 0) {
            VStack(spacing: 12) {
                WindowTypePicker(windowType: $viewModel.windowType)
                    .padding(.horizontal, 12)
                    .padding(.top, 12)

                VStack(alignment: .leading, spacing: 8) {
                    List(
                        selection: Binding(
                            get: { viewModel.selectedItems },
                            set: { viewModel.scheduleSelectionUpdate($0) }
                        )
                    ) {
                        ServiceItems()

                        // Window settings come after the services, set apart by a divider.
                        Section {
                            WindowConfigurationItem()
                                .tag(ServiceTabSelection.windowConfiguration)
                        } header: {
                            Divider()
                                .padding(.vertical, 4)
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .scrollIndicators(.never)
                    .modifier(SettingCardSurface(radius: 12))
                    .onReceive(serviceHasUpdatedNotification) { _ in
                        viewModel.updateServices()
                    }

                    ServiceListControls()
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
            .frame(width: 290)
            .frame(maxHeight: .infinity)

            Divider()

            ServiceDetailView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .environmentObject(viewModel)
        .onChange(of: viewModel.windowType) { _ in
            viewModel.handleWindowTypeChange()
        }
    }
}

// MARK: - ServiceTabSelection

enum ServiceTabSelection: Hashable {
    case windowConfiguration
    case service(String)
}

// MARK: - ServiceTabViewModel

@MainActor
class ServiceTabViewModel: ObservableObject {
    // MARK: Lifecycle

    init(windowType: EZWindowType = .fixed) {
        self.windowType = windowType
        self.serviceItems = Self.loadServiceItems(windowType)
        self.availableServiceItems = Self.loadAvailableServiceItems(windowType)
        setSelection(defaultSelection)
    }

    // MARK: Internal

    @Published private(set) var serviceItems: [ServiceListItem]

    @Published private(set) var availableServiceItems: [ServiceListItem]

    @Published private(set) var selectedService: QueryService?

    @Published var windowType: EZWindowType

    @Published private(set) var selectedItems: Set<ServiceTabSelection> = [
        .windowConfiguration,
    ]

    var canRemoveSelectedServices: Bool {
        let selectedCount = selectedServiceItems.count
        return selectedCount > 0 && selectedCount < serviceItems.count
    }

    /// Refresh services when the window type changes.
    func handleWindowTypeChange() {
        serviceItems = Self.loadServiceItems(windowType)
        setSelection(defaultSelection)
        updateServices()
    }

    func updateServices() {
        serviceItems = Self.loadServiceItems(windowType)
        availableServiceItems = Self.loadAvailableServiceItems(windowType)

        let availableSelections = Set(
            serviceItems.map { ServiceTabSelection.service($0.id) }
        )
        let validSelections = selectedItems.filter {
            $0 == .windowConfiguration || availableSelections.contains($0)
        }
        setSelection(Set(validSelections), preferred: selectedItem)
    }

    func moveServices(fromOffsets: IndexSet, toOffset: Int) {
        var serviceItems = serviceItems
        serviceItems.move(fromOffsets: fromOffsets, toOffset: toOffset)

        let serviceTypes = serviceItems.map(\.id)
        LocalStorage.shared().setAllServiceTypes(serviceTypes, windowType: windowType)

        postUpdateServiceNotification()
        updateServices()
    }

    func addServices(_ items: [ServiceListItem]) async {
        let targetWindow = windowType
        var addedTypeIds: [String] = []
        var addedItems: [ServiceListItem] = []

        for item in items {
            guard !Task.isCancelled else { break }
            let serviceTypeId = item.createsNewInstance
                ? "\(item.type.rawValue)#\(UUID().uuidString)"
                : item.id
            guard await LocalStorage.shared().addServiceType(
                serviceTypeId,
                windowType: targetWindow
            ) else {
                continue
            }
            addedTypeIds.append(serviceTypeId)
            addedItems.append(item)
        }

        guard let selectedTypeId = addedTypeIds.last else { return }
        if windowType == targetWindow {
            setSelection([.service(selectedTypeId)])
        }
        NotificationCenter.default.postServiceUpdateNotification(windowType: targetWindow)
        reloadLLMSubscribersIfNeeded(for: addedItems)
        updateServices()
    }

    func removeSelectedServices() {
        let selectedItems = selectedServiceItems
        guard !selectedItems.isEmpty, selectedItems.count < serviceItems.count else { return }

        let selectedTypeIds = Set(selectedItems.map(\.id))
        let remainingTypeIds = serviceItems
            .map(\.id)
            .filter { !selectedTypeIds.contains($0) }
        LocalStorage.shared().setAllServiceTypes(
            remainingTypeIds,
            windowType: windowType
        )

        serviceItems = Self.loadServiceItems(windowType)
        setSelection(defaultSelection)
        postUpdateServiceNotification()
        reloadLLMSubscribersIfNeeded(for: selectedItems)
        updateServices()
    }

    func selectItems(_ items: Set<ServiceTabSelection>) {
        let addedItems = items.subtracting(selectedItems)
        var selection = items

        if addedItems.contains(.windowConfiguration) {
            selection = [.windowConfiguration]
        } else {
            selection.remove(.windowConfiguration)
        }

        let preferredItem = orderedSelection(in: addedItems)
            ?? selectedItem
        setSelection(selection, preferred: preferredItem)
    }

    /// Defers selection changes until the current SwiftUI update has completed.
    func scheduleSelectionUpdate(_ items: Set<ServiceTabSelection>) {
        selectionUpdateGeneration += 1
        let generation = selectionUpdateGeneration
        DispatchQueue.main.async { [weak self] in
            guard let self, selectionUpdateGeneration == generation else { return }
            selectItems(items)
        }
    }

    func setServiceEnabled(_ enabled: Bool, for item: ServiceListItem) {
        if selectedService?.serviceTypeWithUniqueIdentifier() == item.id {
            selectedService?.enabled = enabled
            if let selectedService {
                LocalStorage.shared().setService(selectedService, windowType: windowType)
            }
        } else {
            LocalStorage.shared().setServiceEnabled(
                enabled,
                serviceTypeId: item.id,
                windowType: windowType
            )
        }

        postUpdateServiceNotification()
        reloadLLMSubscribersIfNeeded(for: [item])
        updateServices()
    }

    func postUpdateServiceNotification() {
        NotificationCenter.default.postServiceUpdateNotification(windowType: windowType)
    }

    // MARK: Private

    private var selectedItem: ServiceTabSelection? = .windowConfiguration
    private var selectionUpdateGeneration = 0

    /// The first service, or the window settings when there is none.
    private var defaultSelection: Set<ServiceTabSelection> {
        serviceItems.first.map { [.service($0.id)] } ?? [.windowConfiguration]
    }

    private var selectedServiceItems: [ServiceListItem] {
        serviceItems.filter {
            selectedItems.contains(.service($0.id))
        }
    }

    private static func loadServiceItems(_ windowType: EZWindowType) -> [ServiceListItem] {
        serviceItems(from: LocalStorage.shared().allServiceTypes(windowType), windowType: windowType)
    }

    private static func loadAvailableServiceItems(_ windowType: EZWindowType) -> [ServiceListItem] {
        serviceItems(
            from: LocalStorage.shared().availableServiceTypeIDs(windowType: windowType),
            windowType: windowType,
            forAddition: true
        )
    }

    private static func serviceItems(
        from serviceTypeIds: [String],
        windowType: EZWindowType,
        forAddition: Bool = false
    )
        -> [ServiceListItem] {
        serviceTypeIds.compactMap { typeId in
            guard let metadata = QueryServiceFactory.shared.metadata(withTypeId: typeId) else {
                return nil
            }
            let createsNewInstance = forAddition
                && metadata.allowsMultipleInstances
                && metadata.uuid.isEmpty
            let info = LocalStorage.shared().serviceInfo(
                withType: metadata.serviceType,
                serviceId: metadata.uuid,
                windowType: windowType
            )
            return ServiceListItem(
                id: typeId,
                type: metadata.serviceType,
                name: createsNewInstance
                    ? NSLocalizedString("custom_openai", comment: "")
                    : metadata.title,
                enabled: info?.enabled == true,
                requirement: metadata.apiKeyRequirement,
                isStream: metadata.isStream,
                createsNewInstance: createsNewInstance
            )
        }
    }

    private func updateSelectedService() {
        guard case let .service(serviceID) = selectedItem else {
            selectedService = nil
            return
        }
        guard serviceItems.contains(where: { $0.id == serviceID }) else {
            selectedService = nil
            return
        }
        // Keep the service while it stays selected: a new instance rebuilds its form, which drops
        // focus from the field being edited (e.g. renaming saves, and notifies, on every keystroke).
        if let selectedService,
           selectedService.serviceTypeWithUniqueIdentifier() == serviceID,
           selectedService.windowType == windowType {
            return
        }
        selectedService = LocalStorage.shared().service(serviceID, windowType: windowType)
    }

    private func orderedSelection(
        in selections: Set<ServiceTabSelection>
    )
        -> ServiceTabSelection? {
        if selections.contains(.windowConfiguration) {
            return .windowConfiguration
        }
        return serviceItems.reversed().lazy
            .map { ServiceTabSelection.service($0.id) }
            .first { selections.contains($0) }
    }

    private func setSelection(
        _ selection: Set<ServiceTabSelection>,
        preferred: ServiceTabSelection? = nil
    ) {
        selectionUpdateGeneration += 1
        let selection = selection.isEmpty ? defaultSelection : selection
        selectedItems = selection
        selectedItem = preferred.flatMap {
            selection.contains($0) ? $0 : nil
        } ?? orderedSelection(in: selection)
        updateSelectedService()
    }

    private func reloadLLMSubscribersIfNeeded(for items: [ServiceListItem]) {
        // Stream configuration observers cover all window memberships, so any
        // window can add or remove a service that changes the observed union.
        guard items.contains(where: { $0.isStream }) else { return }
        GlobalContext.shared.reloadLLMServicesSubscribers()
    }
}

// MARK: - ServiceListItem

struct ServiceListItem: Identifiable {
    let id: String
    let type: ServiceType
    let name: String
    let enabled: Bool
    let requirement: ServiceAPIKeyRequirement
    let isStream: Bool
    let createsNewInstance: Bool

    /// Polishing, summary and explain (AIToolService) rather than a translator.
    var isAITool: Bool {
        type == .polishing || type == .summary || type == .explain
    }
}

// MARK: - WindowConfigurationItem

private struct WindowConfigurationItem: View {
    var body: some View {
        HStack(spacing: 10) {
            SettingIconTile(glyph: .pageWindow, tint: .teal, size: 24)
            Text("setting.service.window_configuration")
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .listRowSeparator(.hidden)
        .listRowInsets(.init())
    }
}

// MARK: - ServiceDetailView

private struct ServiceDetailView: View {
    // MARK: Internal

    var body: some View {
        Group {
            if let service = viewModel.selectedService {
                VStack(spacing: 0) {
                    ServiceDetailHeader(
                        service: service,
                        isEnabled: viewModel.serviceItems.first {
                            $0.id == service.serviceTypeWithUniqueIdentifier()
                        }?.enabled == true
                    )
                    if let view = service.configurationListItems() as? (any View) {
                        Form {
                            AnyView(view)
                        }
                        .formStyle(.grouped)
                        .scrollContentBackground(.hidden)
                    } else {
                        VStack {
                            Spacer()

                            Text("setting.service.detail.no_configuration \(service.name())")
                                .foregroundStyle(.secondary)

                            Spacer()
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .id(service.serviceTypeWithUniqueIdentifier())
                .modifier(SettingEntrance(order: 0))
            } else {
                WindowConfigurationView(windowType: viewModel.windowType)
            }
        }
    }

    // MARK: Private

    @EnvironmentObject private var viewModel: ServiceTabViewModel
}

// MARK: - ServiceDetailHeader

/// Names the service being configured and shows whether it is switched on.
private struct ServiceDetailHeader: View {
    let service: QueryService
    let isEnabled: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(service.serviceType().rawValue)
                .resizable()
                .scaledToFit()
                .frame(width: 26, height: 26)
                .frame(width: 40, height: 40)
                .modifier(SettingCardSurface(radius: 11))
                .saturation(isEnabled ? 1 : 0)
            ServiceNameEditor(service: service)
            Spacer()
            SettingStatusChip(
                text: Text(isEnabled ? "setting.sheet.enabled" : "setting.sheet.disabled"),
                tint: isEnabled ? .green : .slate
            )
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 2)
        .animation(SettingMotion.spring, value: isEnabled)
    }
}

// MARK: - ServiceNameEditor

/// The service name, renamable in place: click the pencil or double-click the name, then Return or
/// clicking away saves and Escape cancels. An empty name restores the default name.
private struct ServiceNameEditor: View {
    // MARK: Internal

    let service: QueryService

    var body: some View {
        if isEditing {
            TextField("", text: $draft, prompt: Text(verbatim: defaultName))
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 14, weight: .semibold))
                .frame(maxWidth: 240)
                .focused($isFocused)
                .onSubmit(commit)
                .onExitCommand { isEditing = false }
                .onChange(of: isFocused) { focused in
                    if !focused {
                        commit()
                    }
                }
                .onChange(of: draft) { value in
                    if value.count > ServiceDisplayName.maxLength {
                        draft = String(value.prefix(ServiceDisplayName.maxLength))
                    }
                }
                .onAppear {
                    isFocused = true
                }
        } else {
            HStack(spacing: 4) {
                Text(verbatim: service.displayName())
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .onTapGesture(count: 2, perform: beginEditing)
                Button(action: beginEditing) {
                    Image(systemName: "pencil")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help(Text("setting.service.rename"))
                .accessibilityLabel(Text("setting.service.rename"))
            }
        }
    }

    // MARK: Private

    @State private var isEditing = false
    @State private var draft = ""
    @FocusState private var isFocused: Bool

    private var serviceID: String {
        service.serviceTypeWithUniqueIdentifier()
    }

    /// The name shown when no custom name is set.
    private var defaultName: String {
        if service.serviceType() == .customOpenAI, serviceID != CustomOpenAIService.bilibiliPresetID {
            return String(localized: "custom_openai")
        }
        return service.name()
    }

    private func beginEditing() {
        draft = ServiceDisplayName.customName(serviceID: serviceID)
        isEditing = true
    }

    private func commit() {
        guard isEditing else { return }
        isEditing = false
        guard draft.trimmingCharacters(in: .whitespacesAndNewlines) != ServiceDisplayName
            .customName(serviceID: serviceID)
        else { return }
        ServiceDisplayName.setCustomName(draft, serviceID: serviceID)
        // Refreshes the service list and the result headers of open query windows.
        NotificationCenter.default.postServiceUpdateNotification(serviceType: serviceID, windowType: service.windowType)
    }
}

// MARK: - WindowTypePicker

private struct WindowTypePicker: View {
    @Binding var windowType: EZWindowType

    var body: some View {
        SettingSegmentedBar(
            segments: [EZWindowType]([.fixed, .mini, .main]).map {
                SettingSegment(value: $0, title: Text($0.localizedStringResource))
            },
            selection: $windowType,
            fillsWidth: true
        )
    }
}
