//
//  EasydictApp.swift
//  Easydict
//
//  Created by Kyle on 2023/12/28.
//  Copyright © 2023 izual. All rights reserved.
//

import Combine
import Defaults
import SettingsAccess
import SwiftUI

// MARK: - EasydictCmpatibilityEntry

@main
enum EasydictCmpatibilityEntry {
    static func main() {
        AppPathMigration.prepareForLaunch()
        parseArmguments()

        // Capturing crash logs must be placed first. Logs stay on this Mac.
        MMCrash.registerHandler()

        // Workaround for macOS 26 Tahoe WindowServer high GPU load: NSWindow subclasses
        // that directly override `_cornerMask` defeat AppKit's mask cache and force the
        // compositor to re-render every frame. Must run before any window is created.
        // See https://github.com/electron/electron/issues/48311
        if #available(macOS 26, *) {
            EZPatchWindowServerCornerMask()
        }

        // Workaround for macOS 26 Tahoe: AppKit's AutoFill heuristics launch
        // a per-app "AutoFill" helper process (SafariPlatformSupport.Helper)
        // on text input. Easydict needs no system AutoFill suggestions, so
        // disable the heuristics to keep that helper from spawning.
        if #available(macOS 26, *) {
            UserDefaults.standard.register(
                defaults: ["NSAutoFillHeuristicsEnabled": false]
            )
        }

        // app launch
        EasydictApp.main()
    }
}

// MARK: - EasydictApp

struct EasydictApp: App {
    // MARK: Lifecycle

    init() {
        _ = Self.applicationLifecycleSubscriptions
    }

    // MARK: Internal

    var body: some Scene {
        MenuBarExtra(isInserted: $hideMenuBar.toggledValue) {
            MenuItemView()
                .environmentObject(languageState)
                .environment(\.locale, .init(identifier: I18nHelper.shared.localizeCode))
        } label: {
            Label {
                Text(Bundle.main.applicationName)
                    .openSettingsAccess() // trick way for open setting
                    .onReceive(
                        NotificationCenter.default.publisher(
                            for: Notification.Name.openSettings,
                            object: nil
                        )
                    ) { _ in
                        if SettingView.bringOpenWindowForward() { return }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                            // calling `openSettingsLegacy` immediately doesn't work so wait a quick moment
                            if !SettingView.bringOpenWindowForward() {
                                try? openSettingsLegacy()
                                DispatchQueue.main.async {
                                    _ = SettingView.bringOpenWindowForward()
                                }
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                                    _ = SettingView.bringOpenWindowForward()
                                }
                            }
                        }
                    }
            } icon: {
                Image(menuBarIcon.rawValue)
                    .resizable()
                    .renderingMode(BuildConfig.isDebug ? .original : .template)
                    .scaledToFit()
            }
            .help("\(Bundle.main.applicationName) 🍃")
        }
        .menuBarExtraStyle(.menu)
        .commands {
            EasydictMainMenu() // main menu
        }

        Settings {
            SettingView()
                .environmentObject(languageState)
                .environment(\.locale, .init(identifier: I18nHelper.shared.localizeCode))
        }
    }

    // MARK: Private

    /// Register once per process, independently of view visibility or App reconstruction.
    /// AppKit posts these notifications on the main thread; keep termination delivery synchronous.
    private static let applicationLifecycleSubscriptions: [AnyCancellable] = [
        NotificationCenter.default.publisher(for: NSApplication.didFinishLaunchingNotification)
            .first()
            .sink { _ in
                MainActor.assumeIsolated {
                    performPostLaunchTasks()
                }
            },
        NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
            .first()
            .sink { _ in
                MainActor.assumeIsolated {
                    performTerminationTasks()
                }
            },
    ]

    @Environment(\.openSettingsLegacy) private var openSettingsLegacy
    @Environment(\.openWindow) private var openWindow

    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    // Use `@Default` will cause a purple warning and continuously call `set` of it.
    // I'm not sure why. Just leave `AppStorage` here.
    @AppStorage(Defaults.Key<Bool>.hideMenuBarIcon.name)
    private var hideMenuBar = Defaults.Key<Bool>.hideMenuBarIcon.defaultValue

    @StateObject private var languageState = LanguageState()

    @Default(.selectedMenuBarIcon) private var menuBarIcon

    @MainActor
    private static func performPostLaunchTasks() {
        // Starts Sparkle's scheduled checks (daily, if "自动检查更新" is on).
        _ = AppUpdater.shared
        LocalOCRModel.migrateDefaultOCRServiceIfNeeded()
        GitHubCopilotModelStore.shared.startAutomaticRefresh()
        MangaDexTranslation.shared.readerPreferencesDidChange()
        // Launch builds and throws away a lot (fonts, defaults, service lists); give it back.
        MemoryRelief.schedule(after: 20)
    }

    /// Persist queued writes synchronously; an asynchronous task may not run before exit.
    @MainActor
    private static func performTerminationTasks() {
        GitHubCopilotModelStore.shared.stopAutomaticRefresh()
    }
}

extension Bool {
    var toggledValue: Bool {
        get { !self }
        mutating set { self = newValue.toggledValue }
    }
}

// MARK: - MenuBarIconType

enum MenuBarIconType: String, CaseIterable, Defaults.Serializable, Identifiable {
    case square = "square_menu_bar_icon"
    case rounded = "rounded_menu_bar_icon"

    // MARK: Internal

    var id: Self { self }
}
