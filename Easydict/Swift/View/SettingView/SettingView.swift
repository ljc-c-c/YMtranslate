//
//  SettingView.swift
//  Easydict
//
//  Created by Kyle on 2023/12/29.
//  Copyright © 2023 izual. All rights reserved.
//

import AppKit
import SwiftUI

// MARK: - SettingView

/// Shell of the settings window. The pages are mounted only while the window is open, so closing
/// it releases their views and models, and the app shows in the Dock only while it is open.
struct SettingView: View {
    // MARK: Internal

    var body: some View {
        ZStack {
            if isContentMounted {
                SettingContentView()
            }
        }
        .frame(minWidth: 1020, idealWidth: 1080, minHeight: 640, idealHeight: 720)
        .background(
            WindowAccessor(window: $window.didSet(execute: { _ in
                configureWindow()
            }))
        )
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { notification in
            guard let window, let keyWindow = notification.object as? NSWindow else { return }
            if keyWindow === window || keyWindow.sheetParent === window {
                Self.matchQueryWindowLevel(window)
                windowDidShow()
            } else {
                window.level = .normal
            }
        }
        .onReceive(NotificationCenter.default
            .publisher(for: NSWindow.didChangeOcclusionStateNotification)) { notification in
                // Reopening through the Settings scene may show the window without making it key.
                guard let window, notification.object as? NSWindow === window, window.isVisible else { return }
                windowDidShow()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { notification in
            guard let window, notification.object as? NSWindow === window else { return }
            windowDidClose()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            window?.level = .normal
        }
    }

    @MainActor
    static func bringOpenWindowForward() -> Bool {
        guard let settingsWindow, settingsWindow.isVisible || settingsWindow.isMiniaturized else { return false }
        bringForward(settingsWindow)
        return true
    }

    // MARK: Private

    @MainActor private static weak var settingsWindow: NSWindow?

    @State private var window: NSWindow?
    @State private var isContentMounted = true

    private let defaultWindowSize = CGSize(width: 1080, height: 720)

    @MainActor
    private static func bringForward(_ window: NSWindow) {
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        matchQueryWindowLevel(window)
        // Show the Dock icon before activating, so the app comes forward as a regular app.
        AppActivationPolicy.setSettingsWindowShown(true)
        // Make settings visible before activation so an unpinned query panel can close
        // without restoring focus to the previously active app.
        window.orderFrontRegardless()
        NSRunningApplication.current.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
        NSApp.activateApp()
        window.makeKeyAndOrderFront(nil)

        // On macOS 15+, switching from .accessory to .regular activation policy can defer focus
        // until the next runloop turn; re-assert key & front once the policy transition settles.
        DispatchQueue.main.async { [weak window] in
            guard let window, window.isVisible else { return }
            matchQueryWindowLevel(window)
            NSRunningApplication.current.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
            NSApp.activateApp()
            window.orderFrontRegardless()
            window.makeKeyAndOrderFront(nil)
        }
    }

    @MainActor
    private static func matchQueryWindowLevel(_ window: NSWindow) {
        let highestQueryLevel = NSApp.windows.lazy
            .filter { $0 is EZBaseQueryWindow && $0.isVisible }
            .map(\.level.rawValue)
            .max() ?? NSWindow.Level.normal.rawValue
        let targetLevel = highestQueryLevel > NSWindow.Level.normal.rawValue
            ? highestQueryLevel + 1
            : NSWindow.Level.normal.rawValue
        window.level = NSWindow.Level(rawValue: targetLevel)
    }

    @MainActor
    private static func applyWindowChrome(_ window: NSWindow) {
        window.styleMask.insert([.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView])
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.titlebarSeparatorStyle = .none
        window.isMovableByWindowBackground = true
        window.toolbar?.isVisible = false
        // Keep the traffic lights: hiding the window toolbar must not take the window buttons with it.
        for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            guard let button = window.standardWindowButton(kind) else { continue }
            button.isHidden = false
            button.isEnabled = true
            button.superview?.isHidden = false
            button.superview?.superview?.isHidden = false
        }
    }

    private func windowDidShow() {
        if !isContentMounted {
            isContentMounted = true
        }
        if let window {
            Self.applyWindowChrome(window)
        }
        AppActivationPolicy.setSettingsWindowShown(true)
    }

    private func windowDidClose() {
        isContentMounted = false
        AppActivationPolicy.setSettingsWindowShown(false)
        // Once SwiftUI has torn the pages down, hand the freed malloc pages back to the system;
        // otherwise they keep counting toward the app's memory until something reuses them.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            _ = malloc_zone_pressure_relief(nil, 0)
        }
    }

    /// Give the window a comfortable size on first open; it stays resizable above the minimum.
    private func configureWindow() {
        guard let window else { return }
        Self.settingsWindow = window
        Self.applyWindowChrome(window)
        if window.frame.width < defaultWindowSize.width || window.frame.height < defaultWindowSize.height {
            let frame = window.frame
            let newOrigin = CGPoint(x: frame.minX, y: frame.maxY - defaultWindowSize.height)
            window.setFrame(NSRect(origin: newOrigin, size: defaultWindowSize), display: true)
        }
        Self.bringForward(window)
        // Re-apply after NavigationSplitView finishes attaching its chrome and clear search focus.
        DispatchQueue.main.async { [weak window] in
            guard let window else { return }
            Self.applyWindowChrome(window)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak window] in
            guard let window else { return }
            Self.applyWindowChrome(window)
            if window.isKeyWindow {
                window.makeFirstResponder(nil)
            }
        }
    }
}

// MARK: - SettingContentView

/// Sidebar and pages of the settings window; rebuilt each time the window opens.
private struct SettingContentView: View {
    // MARK: Internal

    var body: some View {
        NavigationSplitView {
            SettingSidebar(
                selection: route.page,
                revealRevision: route.revealsSelection ? route.revision : nil,
                allowsSearchShortcut: route.page != .shortcut,
                onSelect: select,
                onPick: open
            )
            .frame(minWidth: 216, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .navigationSplitViewColumnWidth(min: 216, ideal: 226, max: 260)
            .removingSidebarToggle()
        } detail: {
            detail
                .id(route.revision)
                // Constant size bounds: if a column's limits follow its animating content,
                // AppKit's constraint passes can loop until the window throws.
                .frame(
                    minWidth: 640, idealWidth: 840, maxWidth: .infinity,
                    minHeight: 480, idealHeight: 660, maxHeight: .infinity
                )
                .environment(\.settingFocus, route.focus)
                .environment(\.settingAnimatesEntrance, route.animatesEntrance)
                .overlay(alignment: .bottom) {
                    SettingToastOverlay(center: feedback)
                }
        }
        .scrollIndicators(.hidden)
        // Only the toolbar's background is hidden: hiding the whole window toolbar also removes
        // the traffic lights on macOS 15+.
        .toolbarBackground(.hidden, for: .windowToolbar)
        .environment(\.settingFeedback, feedback)
    }

    // MARK: Private

    @State private var route = SettingRoute(animatesEntrance: true)
    /// Held without observation: only the toast overlay re-renders when a message appears.
    @State private var feedback = SettingFeedbackCenter()

    @ViewBuilder private var detail: some View {
        switch route.page {
        case .general:
            GeneralTab()
        case .service:
            ServiceTab(initialPage: route.servicePage ?? .translation)
        case .plugins:
            PluginsSettingsPage()
        case .shortcut:
            ShortcutTab(initialScope: route.shortcutScope ?? .translate)
        case .query:
            QuerySettingsPage()
        case .selection:
            SelectionSettingsPage()
        case .ocr:
            OCRSettingsPage {
                route = SettingRoute(
                    page: .service,
                    servicePage: .ocr,
                    revision: route.revision + 1,
                    revealsSelection: true
                )
            }
        case .mangaTranslation:
            MangaTranslationSettingsPage()
        case .window:
            WindowSettingsPage()
        case .favorites:
            FavoritesTab()
        case .vocabulary:
            VocabularySettingsPage()
        case .disabledApps:
            DisabledAppTab()
        case .privacy:
            PrivacyTab()
        case .advanced:
            AdvancedTab()
        case .about:
            AboutSettingsPage()
        }
    }

    private func select(_ page: SettingPage) {
        // Let the click finish before replacing a detail view that may own AppKit controls.
        DispatchQueue.main.async {
            guard page != route.page else { return }
            route = SettingRoute(page: page, revision: route.revision)
        }
    }

    /// Jumps to a search result and highlights its row for a moment.
    private func open(_ entry: SettingSearchEntry) {
        let revision = route.revision + 1
        route = SettingRoute(
            page: entry.page,
            servicePage: entry.servicePage,
            shortcutScope: entry.shortcutScope,
            focus: entry.isPage ? nil : entry.glyph,
            revision: revision,
            revealsSelection: true
        )
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            if route.revision == revision {
                route.focus = nil
            }
        }
    }
}

// MARK: - AppActivationPolicy

/// Keeps the Dock icon in step with visible windows: the app is a regular app while the settings
/// window or the main window is shown, and a menu bar (accessory) app otherwise.
@objc(EZAppActivationPolicy)
@MainActor
final class AppActivationPolicy: NSObject {
    // MARK: Internal

    static func setSettingsWindowShown(_ shown: Bool) {
        guard isSettingsWindowShown != shown else { return }
        isSettingsWindowShown = shown
        update()
    }

    /// Applies the policy for the current main window setting and settings window state.
    @objc
    static func update() {
        let showsInDock = !MyConfiguration.shared.hideMainWindow || isSettingsWindowShown
        let policy: NSApplication.ActivationPolicy = showsInDock ? .regular : .accessory
        if NSApp.activationPolicy() != policy {
            NSApp.setActivationPolicy(policy)
        }
    }

    // MARK: Private

    private static var isSettingsWindowShown = false
}

extension View {
    /// The settings sidebar is always visible, so hide its collapse button where supported.
    @ViewBuilder
    fileprivate func removingSidebarToggle() -> some View {
        if #available(macOS 14.0, *) {
            toolbar(removing: .sidebarToggle)
        } else {
            self
        }
    }
}

#Preview {
    SettingView()
}
