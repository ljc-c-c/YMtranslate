//
//  Copyright © 2026 izual. All rights reserved.
//

import AppKit
import Defaults
import SFSafeSymbols
import SwiftUI

// MARK: - OCRHistoryWindowManager

/// Shows the OCR history palette (single borderless rounded glass window, closed by Esc or ×).
@objcMembers
@MainActor
final class OCRHistoryWindowManager: NSObject {
    // MARK: Internal

    static let shared = OCRHistoryWindowManager()

    var isWindowVisible: Bool {
        window?.isVisible == true
    }

    func showWindow() {
        if let window {
            bringForward(window)
            return
        }

        let window = OCRHistoryWindow(
            contentRect: NSRect(x: 0, y: 0, width: 820, height: 540),
            styleMask: [.borderless, .resizable],
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.minSize = NSSize(width: 660, height: 420)
        window.delegate = self

        let cornerRadius: CGFloat = 12
        let glass = NSVisualEffectView(frame: window.contentLayoutRect)
        glass.autoresizingMask = [.width, .height]
        glass.material = .popover
        glass.blendingMode = .behindWindow
        glass.state = .active
        glass.maskImage = roundedMaskImage(cornerRadius: cornerRadius)

        let hosting = NSHostingView(rootView: OCRHistoryView(onClose: { [weak window] in
            window?.close()
        }))
        hosting.frame = glass.bounds
        hosting.autoresizingMask = [.width, .height]
        glass.addSubview(hosting)

        window.contentView = glass
        window.center()
        self.window = window

        resignActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.window?.level = .normal
            }
        }

        bringForward(window)
    }

    // MARK: Private

    private var window: NSWindow?
    private var resignActiveObserver: Any?

    private func bringForward(_ window: NSWindow) {
        let highestQueryLevel = NSApp.windows.lazy
            .filter { $0 is EZBaseQueryWindow && $0.isVisible }
            .map(\.level.rawValue)
            .max() ?? NSWindow.Level.normal.rawValue
        let targetLevel = highestQueryLevel > NSWindow.Level.normal.rawValue
            ? highestQueryLevel + 1
            : NSWindow.Level.floating.rawValue
        window.level = NSWindow.Level(rawValue: targetLevel)
        // Make visible before activating so closing an unpinned query panel sees isWindowVisible == true.
        window.orderFrontRegardless()
        NSRunningApplication.current.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.invalidateShadow()

        DispatchQueue.main.async { [weak window] in
            guard let window, window.isVisible else { return }
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        }
    }

    private func roundedMaskImage(cornerRadius: CGFloat) -> NSImage {
        let edge = cornerRadius * 2 + 1
        let size = NSSize(width: edge, height: edge)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(
            top: cornerRadius,
            left: cornerRadius,
            bottom: cornerRadius,
            right: cornerRadius
        )
        image.resizingMode = .stretch
        return image
    }
}

// MARK: NSWindowDelegate

extension OCRHistoryWindowManager: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        if let resignActiveObserver {
            NotificationCenter.default.removeObserver(resignActiveObserver)
            self.resignActiveObserver = nil
        }
        window = nil
    }

    func windowDidResize(_ notification: Notification) {
        window?.invalidateShadow()
    }
}

// MARK: - OCRHistoryWindow

private final class OCRHistoryWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        close()
    }
}

// MARK: - OCRHistoryView

struct OCRHistoryView: View {
    // MARK: Internal

    var onClose: () -> () = {}

    var body: some View {
        VStack(spacing: 0) {
            header
            hairlineDivider
            HStack(spacing: 0) {
                listPane
                    .frame(width: 286)
                verticalHairlineDivider
                detailPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            hairlineDivider
            footer
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.75)
                .allowsHitTesting(false)
        )
        .background(WindowAccessor(window: $hostWindow))
        .onAppear {
            selectFirstIfNeeded()
            installKeyMonitor()
            DispatchQueue.main.async {
                isSearchFocused = true
            }
        }
        .onDisappear(perform: removeKeyMonitor)
        .onChange(of: filteredRecords) { _ in
            selectFirstIfNeeded()
        }
        .onChange(of: limit) { _ in
            store.pruneToLimit()
        }
        .alert(String(localized: "ocr_history.clear_confirm"), isPresented: $showClearConfirm) {
            Button(String(localized: "ocr_history.clear_all"), role: .destructive) {
                store.deleteAll()
            }
            Button(String(localized: "ocr_history.cancel"), role: .cancel) {}
        }
    }

    // MARK: Private

    private struct DaySection: Identifiable {
        let id: Date
        let title: String
        let records: [OCRHistoryRecord]
    }

    @ObservedObject private var store = OCRHistoryStore.shared
    @State private var searchText = ""
    @State private var sourceFilter: OCRHistoryRecord.Source?
    @State private var selectedID: OCRHistoryRecord.ID?
    @State private var hoveredID: OCRHistoryRecord.ID?
    @State private var isCloseHovered = false
    @State private var isFilterHovered = false
    @State private var showClearConfirm = false
    @State private var showCopied = false
    @State private var hostWindow: NSWindow?
    @State private var keyMonitor: Any?
    @FocusState private var isSearchFocused: Bool

    @Default(.ocrHistoryLimit) private var limit

    private var filteredRecords: [OCRHistoryRecord] {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        return store.records.filter { record in
            if let sourceFilter, record.source != sourceFilter { return false }
            guard !query.isEmpty else { return true }
            return record.text.localizedCaseInsensitiveContains(query)
                || (record.appName?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    private var sections: [DaySection] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: filteredRecords) { calendar.startOfDay(for: $0.date) }
        return grouped.keys.sorted(by: >).map { day in
            DaySection(id: day, title: dayTitle(day), records: grouped[day] ?? [])
        }
    }

    private var selectedRecord: OCRHistoryRecord? {
        filteredRecords.first { $0.id == selectedID }
    }

    private var currentFilterTitle: String {
        sourceFilter?.title ?? String(localized: "ocr_history.all_sources")
    }

    private var hairlineDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.09))
            .frame(height: 0.75)
    }

    private var verticalHairlineDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.09))
            .frame(width: 0.75)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            Button(action: closeWindow) {
                Image(systemSymbol: .xmark)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isCloseHovered ? Color.primary : Color.secondary)
                    .frame(width: 26, height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.primary.opacity(isCloseHovered ? 0.11 : 0.06))
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { isCloseHovered = $0 }
            .help("Esc")

            HStack(spacing: 6) {
                TextField(String(localized: "ocr_history.search_placeholder"), text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15.5))
                    .focused($isSearchFocused)

                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemSymbol: .xmarkCircleFill)
                            .font(.system(size: 13))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }

            sourceFilterMenu
        }
        .padding(.horizontal, 14)
        .frame(height: 50)
    }

    private var sourceFilterMenu: some View {
        Menu {
            Button {
                sourceFilter = nil
            } label: {
                HStack {
                    Text("ocr_history.all_sources")
                    if sourceFilter == nil {
                        Image(systemSymbol: .checkmark)
                    }
                }
            }
            Divider()
            ForEach(OCRHistoryRecord.Source.allCases, id: \.self) { source in
                Button {
                    sourceFilter = source
                } label: {
                    HStack {
                        Text(source.title)
                        if sourceFilter == source {
                            Image(systemSymbol: .checkmark)
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 8) {
                Text(currentFilterTitle)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: 10)
                Image(systemSymbol: .chevronDown)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .frame(minWidth: 112, maxWidth: 156, minHeight: 28, maxHeight: 28)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(isFilterHovered ? 0.06 : 0.025))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color.primary.opacity(isFilterHovered ? 0.20 : 0.12), lineWidth: 0.75)
            )
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { isFilterHovered = $0 }
    }

    // MARK: List

    private var listPane: some View {
        Group {
            if filteredRecords.isEmpty {
                emptyState
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2, pinnedViews: []) {
                            ForEach(sections) { section in
                                Text(section.title)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 10)
                                    .padding(.top, 10)
                                    .padding(.bottom, 3)
                                ForEach(section.records) { record in
                                    row(record)
                                        .id(record.id)
                                }
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.top, 2)
                        .padding(.bottom, 10)
                    }
                    .scrollIndicators(.hidden)
                    .onChange(of: selectedID) { id in
                        guard let id else { return }
                        withAnimation(.easeOut(duration: 0.12)) {
                            proxy.scrollTo(id)
                        }
                    }
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemSymbol: .textViewfinder)
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(.tertiary)
            Text(store.records.isEmpty ? "ocr_history.empty" : "ocr_history.no_match")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Detail

    @ViewBuilder private var detailPane: some View {
        if let record = selectedRecord {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if let image = store.image(for: record) {
                            Image(nsImage: image)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(maxHeight: 185)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.75)
                                )
                        }
                        Text(record.text)
                            .font(.system(size: 13.5))
                            .lineSpacing(4)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 16)
                }
                .scrollIndicators(.hidden)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                hairlineDivider
                infoSection(record)
            }
        } else {
            Color.clear
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 10) {
            Image(systemSymbol: .textViewfinder)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(
                    RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                        .fill(Color.accentColor)
                )
            Text("ocr_history.title")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.secondary)

            Spacer()

            footerButton(
                titleKey: showCopied ? "ocr_history.copied" : "ocr_history.copy",
                keys: ["↩"],
                isEmphasized: true,
                action: copySelected
            )
            .keyboardShortcut(.defaultAction)

            footerDivider

            footerButton(
                titleKey: "ocr_history.translate_again",
                keys: ["⌘", "↩"],
                action: translateSelected
            )
            .keyboardShortcut(.return, modifiers: .command)

            footerDivider

            footerButton(
                titleKey: "ocr_history.delete",
                keys: ["⌘", "⌫"],
                action: deleteSelected
            )
            .keyboardShortcut(.delete, modifiers: .command)

            Menu {
                Picker(selection: $limit) {
                    ForEach(OCRHistoryStore.limitOptions, id: \.self) { option in
                        Text("ocr_history.keep_limit \(option)").tag(option)
                    }
                } label: {
                    Text("ocr_history.keep_limit_menu")
                }
                Divider()
                Button(String(localized: "ocr_history.clear_all"), role: .destructive) {
                    showClearConfirm = true
                }
                .disabled(store.records.isEmpty)
            } label: {
                Image(systemSymbol: .ellipsis)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 20)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(Color.primary.opacity(0.06))
                    )
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(String(localized: "ocr_history.more"))
        }
        .padding(.horizontal, 14)
        .frame(height: 40)
        .background(Color.primary.opacity(0.02))
    }

    private var footerDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.11))
            .frame(width: 0.75, height: 13)
    }

    private func row(_ record: OCRHistoryRecord) -> some View {
        let isSelected = record.id == selectedID
        return HStack(spacing: 9) {
            Image(systemSymbol: record.hasImage ? .docText : .docPlaintext)
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                .frame(width: 18)
            Text(record.text.replacingOccurrences(of: "\n", with: " "))
                .font(.system(size: 13))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(isSelected ? 0.095 : (hoveredID == record.id ? 0.045 : 0)))
        )
        .contentShape(Rectangle())
        .onTapGesture {
            selectedID = record.id
        }
        .onHover { hovering in
            hoveredID = hovering ? record.id : (hoveredID == record.id ? nil : hoveredID)
        }
        .contextMenu {
            Button(String(localized: "ocr_history.copy")) { copy(record) }
            Button(String(localized: "ocr_history.translate_again")) { translate(record) }
            Divider()
            Button(String(localized: "ocr_history.delete"), role: .destructive) { store.delete(record) }
        }
    }

    private func infoSection(_ record: OCRHistoryRecord) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("ocr_history.information")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.bottom, 6)
            infoRow("ocr_history.app") {
                HStack(spacing: 6) {
                    if let icon = appIcon(record) {
                        Image(nsImage: icon)
                            .resizable()
                            .frame(width: 15, height: 15)
                    }
                    Text(record.appName ?? String(localized: "ocr_history.unknown_app"))
                }
            }
            infoRow("ocr_history.method") { Text(record.source.title) }
            if let languageName = record.languageName {
                infoRow("ocr_history.language") { Text(languageName) }
            }
            infoRow("ocr_history.characters") { Text("\(record.text.count)") }
            infoRow("ocr_history.time", showsDivider: false) {
                Text(record.date.formatted(date: .abbreviated, time: .standard))
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    private func infoRow(
        _ titleKey: LocalizedStringKey,
        showsDivider: Bool = true,
        @ViewBuilder value: () -> some View
    )
        -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(titleKey)
                    .foregroundStyle(.secondary)
                Spacer()
                value()
                    .foregroundStyle(.primary)
            }
            .font(.system(size: 12.5))
            .padding(.vertical, 5.5)
            if showsDivider {
                Rectangle()
                    .fill(Color.primary.opacity(0.06))
                    .frame(height: 0.5)
            }
        }
    }

    private func footerButton(
        titleKey: LocalizedStringKey,
        keys: [String],
        isEmphasized: Bool = false,
        action: @escaping () -> ()
    )
        -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(titleKey)
                    .font(.system(size: 12.5, weight: isEmphasized ? .semibold : .medium))
                    .foregroundStyle(isEmphasized ? Color.primary : Color.secondary)
                HStack(spacing: 3) {
                    ForEach(keys, id: \.self) { key in
                        Text(key)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 19, minHeight: 19)
                            .padding(.horizontal, 3)
                            .background(
                                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                    .fill(Color.primary.opacity(0.075))
                            )
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(selectedRecord == nil)
    }

    private func closeWindow() {
        if let hostWindow {
            hostWindow.close()
        } else {
            onClose()
        }
    }

    private func copySelected() {
        guard let record = selectedRecord else { return }
        copy(record)
    }

    private func copy(_ record: OCRHistoryRecord) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(record.text, forType: .string)
        showCopied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            showCopied = false
        }
    }

    private func translateSelected() {
        guard let record = selectedRecord else { return }
        translate(record)
    }

    private func translate(_ record: OCRHistoryRecord) {
        hostWindow?.level = .normal
        let windowType = Defaults[.shortcutSelectTranslateWindowType]
        EZWindowManager.shared().showFloating(
            windowType,
            queryText: record.text,
            autoQuery: true,
            actionType: .inputQuery
        )
    }

    private func deleteSelected() {
        guard let record = selectedRecord else { return }
        let records = filteredRecords
        let index = records.firstIndex(of: record) ?? 0
        store.delete(record)
        let remaining = filteredRecords
        selectedID = remaining.isEmpty ? nil : remaining[min(index, remaining.count - 1)].id
    }

    // MARK: Helpers

    private func selectFirstIfNeeded() {
        if selectedRecord == nil {
            selectedID = filteredRecords.first?.id
        }
    }

    private func moveSelection(by offset: Int) {
        let records = filteredRecords
        guard !records.isEmpty else { return }
        let current = records.firstIndex { $0.id == selectedID } ?? -1
        let next = min(max(current + offset, 0), records.count - 1)
        selectedID = records[next].id
    }

    /// Handles Esc to close and up/down arrows to navigate even while the search field has focus.
    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard let hostWindow, event.window === hostWindow else { return event }
            switch event.keyCode {
            case 53: // Escape
                if !showClearConfirm {
                    closeWindow()
                    return nil
                }
                return event
            case 125:
                moveSelection(by: 1)
                return nil
            case 126:
                moveSelection(by: -1)
                return nil
            default:
                return event
            }
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
        keyMonitor = nil
    }

    private func dayTitle(_ day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) {
            return String(localized: "ocr_history.today")
        }
        if calendar.isDateInYesterday(day) {
            return String(localized: "ocr_history.yesterday")
        }
        return day.formatted(.dateTime.month().day().weekday(.wide))
    }

    private func appIcon(_ record: OCRHistoryRecord) -> NSImage? {
        guard let bundleID = record.appBundleID,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}
