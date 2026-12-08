//
//  DisabledAppTab.swift
//  Easydict
//
//  Created by phlpsong on 2024/1/15.
//  Copyright © 2024 izual. All rights reserved.
//

import Combine
import SFSafeSymbols
import SwiftUI

// MARK: - DisabledAppViewModel

private class DisabledAppViewModel: ObservableObject {
    // MARK: Lifecycle

    init() {
        fetchDisabledApps()
    }

    // MARK: Internal

    @Published var appModelList: [AppTriggerConfig] = []
    @Published var selectedAppModels: Set<AppTriggerConfig> = []
    @Published var isShowImportErrorAlert = false

    @Published var isImporting = false {
        didSet {
            // https://github.com/tisfeng/Easydict/issues/346
            MyConfiguration.shared.disabledAutoSelect = isImporting
        }
    }

    func fetchDisabledApps() {
        let allAppModelList = LocalStorage.shared().selectTextTypeAppModelList

        appModelList = allAppModelList.compactMap { appModel in
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: appModel.appBundleID)
            return url == nil ? nil : appModel
        }
    }

    func saveDisabledApps() {
        LocalStorage.shared().selectTextTypeAppModelList = appModelList
    }

    func removeDisabledApp() {
        appModelList = appModelList.filter { !selectedAppModels.contains($0) }
        saveDisabledApps()
        selectedAppModels = []
    }

    func newAppURLsSelected(from urls: [URL]) {
        urls.forEach { url in
            let gotAccess = url.startAccessingSecurityScopedResource()
            if !gotAccess { return }
            appendNewDisabledApp(for: url)
            url.stopAccessingSecurityScopedResource()
        }
    }

    func appendNewDisabledApp(for url: URL) {
        guard let selectAppModel = disabledAppModel(from: url) else { return }
        guard !appModelList.contains(selectAppModel) else { return }
        appModelList.append(selectAppModel)
        saveDisabledApps()
    }

    func disabledAppModel(from url: URL) -> AppTriggerConfig? {
        let appModel = AppTriggerConfig()
        guard let bundle = Bundle(url: url) else { return nil }
        appModel.appBundleID = bundle.bundleIdentifier ?? ""
        appModel.triggerType = []
        return appModel
    }
}

// MARK: - DisabledAppTab

struct DisabledAppTab: View {
    // MARK: Internal

    var body: some View {
        VStack(spacing: 14) {
            SettingPageHeader(page: .disabledApps) {
                SettingStatusChip(text: Text(verbatim: "\(disabledAppViewModel.appModelList.count)"), tint: .red)
                    .contentTransition(.numericText())
                    .animation(SettingMotion.spring, value: disabledAppViewModel.appModelList.count)
            }

            HStack(alignment: .top, spacing: 8) {
                Image(systemSymbol: .infoCircleFill)
                    .foregroundStyle(SettingTint.red.color)
                Text("disabled_title")
                    .font(.system(size: 12))
                    .lineLimit(3)
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(SettingTint.red.color.opacity(0.09))
            )

            VStack(spacing: 0) {
                appList
                ListToolbar()
            }
            .modifier(SettingCardSurface())
            .modifier(SettingEntrance(order: 1))
            .onTapGesture {
                disabledAppViewModel.selectedAppModels = []
            }
        }
        .frame(maxWidth: 760)
        .padding(.horizontal, 28)
        .padding(.top, 20)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity)
        .background(SettingPageBackground(tint: .red))
        .environmentObject(disabledAppViewModel)
        .fileImporter(
            isPresented: $disabledAppViewModel.isImporting,
            allowedContentTypes: [.application],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case let .success(urls):
                let previousCount = disabledAppViewModel.appModelList.count
                withAnimation(SettingMotion.spring) {
                    disabledAppViewModel.newAppURLsSelected(from: urls)
                }
                if disabledAppViewModel.appModelList.count > previousCount {
                    feedback?.show(.added, title: Text("disabled_app_list"))
                }
            case let .failure(error):
                logError("fileImporter error: \(error)")
                disabledAppViewModel.isShowImportErrorAlert.toggle()
            }
        }
        .alert(isPresented: $disabledAppViewModel.isShowImportErrorAlert) {
            Alert(
                title: Text(verbatim: ""),
                message: Text("setting.disabled.import_app_error.message"),
                dismissButton: .default(Text("ok"))
            )
        }
    }

    // MARK: Private

    @StateObject private var disabledAppViewModel = DisabledAppViewModel()
    @Environment(\.settingFeedback) private var feedback

    @ViewBuilder private var appList: some View {
        if disabledAppViewModel.appModelList.isEmpty {
            SettingEmptyState(glyph: .pageDisabled, tint: .red, title: "setting.disabled.empty") {
                SettingActionButton("common.add", help: "setting.disabled.add_app", role: .primary()) {
                    disabledAppViewModel.isImporting.toggle()
                }
            }
            .frame(maxHeight: .infinity)
        } else {
            List(selection: $disabledAppViewModel.selectedAppModels) {
                ForEach(disabledAppViewModel.appModelList, id: \.self) { app in
                    BlockAppItemView(with: app)
                        .tag(app)
                }
                .listRowSeparator(.hidden)
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
            .scrollIndicators(.never)
        }
    }
}

// MARK: - ListToolbar

private struct ListToolbar: View {
    // MARK: Internal

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 10) {
                SettingActionButton("common.add", help: "setting.disabled.add_app", symbol: .plus, isCompact: true) {
                    disabledAppViewModel.isImporting.toggle()
                }
                SettingActionButton(
                    "common.remove",
                    help: "setting.disabled.remove_app",
                    symbol: .minus,
                    role: .destructive,
                    isCompact: true
                ) {
                    withAnimation(SettingMotion.spring) {
                        disabledAppViewModel.removeDisabledApp()
                    }
                    feedback?.show(.removed, title: Text("disabled_app_list"))
                }
                .disabled(disabledAppViewModel.selectedAppModels.isEmpty)
                Spacer()
            }
            .padding(10)
        }
    }

    // MARK: Private

    @EnvironmentObject private var disabledAppViewModel: DisabledAppViewModel
    @Environment(\.settingFeedback) private var feedback
}

// MARK: - BlockAppItemView

private struct BlockAppItemView: View {
    // MARK: Lifecycle

    init(with appModel: AppTriggerConfig) {
        _appItemViewModel = StateObject(wrappedValue: AppItemViewModel(appModel: appModel))
    }

    // MARK: Internal

    @EnvironmentObject var disabledAppViewModel: DisabledAppViewModel

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(nsImage: appItemViewModel.appIcon)
                .resizable()
                .scaledToFit()
                .frame(width: 32, height: 32)
                .scaleEffect(isHovered ? 1.12 : 1)

            VStack(alignment: .leading, spacing: 2) {
                Text(appItemViewModel.appName)
                    .font(.system(size: 13, weight: .medium))
                Text(verbatim: appItemViewModel.appModel.appBundleID)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .padding(.vertical, 5)
        .padding(.leading, 6)
        .onHover { hovering in
            withAnimation(SettingMotion.bounce) {
                isHovered = hovering
            }
        }
    }

    // MARK: Private

    @StateObject private var appItemViewModel: AppItemViewModel
    @State private var isHovered = false
}

// MARK: - AppItemViewModel

private class AppItemViewModel: ObservableObject {
    // MARK: Lifecycle

    init(appModel: AppTriggerConfig) {
        self.appModel = appModel
        getAppBundleInfo()
    }

    // MARK: Internal

    @Published var appIcon = NSImage()

    @Published var appName = ""

    var appModel: AppTriggerConfig

    func getAppBundleInfo() {
        let appBundleId = appModel.appBundleID
        let workspace = NSWorkspace.shared
        let appURL = workspace.urlForApplication(withBundleIdentifier: appBundleId)
        guard let appURL else { return }

        let appPath = NSWorkspace.shared.urlForApplication(withBundleIdentifier: appBundleId)
        guard let appPath else { return }
        appIcon = workspace.icon(forFile: appPath.path(percentEncoded: false))

        guard let appBundle = Bundle(url: appURL) else { return }
        appName = appBundle.applicationName
    }
}

#Preview {
    DisabledAppTab()
}
