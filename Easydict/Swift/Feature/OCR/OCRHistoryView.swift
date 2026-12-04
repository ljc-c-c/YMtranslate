//
//  Copyright © 2026 izual. All rights reserved.
//

import AppKit
import Defaults
import SwiftUI

// MARK: - OCRHistoryWindowManager

/// Shows the OCR history window (one instance, glass background reaching under the titlebar).
@objcMembers
@MainActor
final class OCRHistoryWindowManager: NSObject {
    // MARK: Internal

    static let shared = OCRHistoryWindowManager()

    func showWindow() {
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 880, height: 580),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = String(localized: "ocr_history.title")
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 680, height: 420)
        window.contentView = NSHostingView(rootView: OCRHistoryView())
        window.center()
        window.delegate = self
        self.window = window

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: Private

    private var window: NSWindow?
}

// MARK: NSWindowDelegate

extension OCRHistoryWindowManager: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        window = nil
    }
}

// MARK: - OCRHistoryView

struct OCRHistoryView: View {
    // MARK: Internal

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            HStack(spacing: 0) {
                listPane
                    .frame(width: 300)
                Divider()
                detailPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            footer
        }
        .background(
            VisualEffectView(material: .sidebar, blendingMode: .behindWindow)
                .ignoresSafeArea()
        )
        .background(WindowAccessor(window: $hostWindow))
        .onAppear {
            selectFirstIfNeeded()
            installArrowKeyMonitor()
        }
        .onDisappear(perform: removeArrowKeyMonitor)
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
    @State private var showClearConfirm = false
    @State private var showCopied = false
    @State private var hostWindow: NSWindow?
    @State private var keyMonitor: Any?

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

    // MARK: Header

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.secondary)
            TextField(String(localized: "ocr_history.search_placeholder"), text: $searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 17))
            Picker(selection: $sourceFilter) {
                Text("ocr_history.all_sources").tag(OCRHistoryRecord.Source?.none)
                Divider()
                ForEach(OCRHistoryRecord.Source.allCases, id: \.self) { source in
                    Text(source.title).tag(OCRHistoryRecord.Source?.some(source))
                }
            } label: {
                EmptyView()
            }
            .labelsHidden()
            .fixedSize()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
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
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 10)
                                    .padding(.top, 10)
                                    .padding(.bottom, 4)
                                ForEach(section.records) { record in
                                    row(record)
                                        .id(record.id)
                                }
                            }
                        }
                        .padding(8)
                    }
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
            Image(systemName: "text.viewfinder")
                .font(.system(size: 34, weight: .light))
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
                    VStack(alignment: .leading, spacing: 16) {
                        if let image = store.image(for: record) {
                            Image(nsImage: image)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: .infinity, maxHeight: 200, alignment: .leading)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(Color.primary.opacity(0.08))
                                )
                        }
                        Text(record.text)
                            .font(.system(size: 14))
                            .lineSpacing(3)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(20)
                }
                Divider()
                infoSection(record)
            }
        } else {
            Color.clear
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 10) {
            Image(systemName: "text.viewfinder")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.accentColor)
                )
            Text("ocr_history.title")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)

            Spacer()

            footerButton(
                titleKey: showCopied ? "ocr_history.copied" : "ocr_history.copy",
                keys: "↩",
                action: copySelected
            )
            .keyboardShortcut(.defaultAction)

            footerDivider

            footerButton(titleKey: "ocr_history.translate_again", keys: "⌘↩", action: translateSelected)
                .keyboardShortcut(.return, modifiers: .command)

            footerDivider

            footerButton(titleKey: "ocr_history.delete", keys: "⌘⌫", action: deleteSelected)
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
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(String(localized: "ocr_history.more"))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    private var footerDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.12))
            .frame(width: 1, height: 14)
    }

    private func row(_ record: OCRHistoryRecord) -> some View {
        let isSelected = record.id == selectedID
        return HStack(spacing: 10) {
            Image(systemName: record.hasImage ? "text.viewfinder" : "doc.text")
                .font(.system(size: 15))
                .foregroundStyle(.secondary)
                .frame(width: 20)
            Text(record.text.replacingOccurrences(of: "\n", with: " "))
                .font(.system(size: 13.5))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(isSelected ? 0.1 : (hoveredID == record.id ? 0.05 : 0)))
        )
        .contentShape(Rectangle())
        .onTapGesture { selectedID = record.id }
        .onHover { hovering in hoveredID = hovering ? record.id : (hoveredID == record.id ? nil : hoveredID) }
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
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.bottom, 8)
            infoRow("ocr_history.app") {
                HStack(spacing: 6) {
                    if let icon = appIcon(record) {
                        Image(nsImage: icon)
                            .resizable()
                            .frame(width: 16, height: 16)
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
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private func infoRow(
        _ titleKey: LocalizedStringKey,
        showsDivider: Bool = true,
        @ViewBuilder value: () -> some View
    )
        -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(titleKey).foregroundStyle(.secondary)
                Spacer()
                value()
            }
            .font(.system(size: 13))
            .padding(.vertical, 6)
            if showsDivider {
                Divider()
            }
        }
    }

    private func footerButton(
        titleKey: LocalizedStringKey,
        keys: String,
        action: @escaping () -> ()
    )
        -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(titleKey)
                    .font(.system(size: 13, weight: .medium))
                Text(keys)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(Color.primary.opacity(0.08))
                    )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(selectedRecord == nil)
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

    /// Up / down arrows move the selection even while the search field has focus.
    private func installArrowKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard let hostWindow, event.window === hostWindow else { return event }
            switch event.keyCode {
            case 125: moveSelection(by: 1)
            case 126: moveSelection(by: -1)
            default: return event
            }
            return nil
        }
    }

    private func removeArrowKeyMonitor() {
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
