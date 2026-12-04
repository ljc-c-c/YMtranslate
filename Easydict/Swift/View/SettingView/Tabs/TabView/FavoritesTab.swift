//
//  FavoritesTab.swift
//  Easydict
//
//  Created by Copilot on 2025/11/19.
//  Copyright © 2025 izual. All rights reserved.
//

import AppKit
import Defaults
import SFSafeSymbols
import SwiftUI
import UniformTypeIdentifiers

// MARK: - FavoritesTab

/// Displays favorites and history in a single segmented view.
struct FavoritesTab: View {
    // MARK: Internal

    var body: some View {
        VStack(spacing: 14) {
            SettingPageHeader(page: .favorites) {
                SettingStatusChip(text: Text(verbatim: "\(currentRecords.count)"), tint: .amber)
                    .contentTransition(.numericText())
                    .animation(SettingMotion.spring, value: currentRecords.count)
            }

            toolbar

            recordList
                .modifier(SettingCardSurface())
                .modifier(SettingEntrance(order: 1))
        }
        .frame(maxWidth: 760)
        .padding(.horizontal, 28)
        .padding(.top, 20)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity)
        .background(SettingPageBackground(tint: .amber))
        .onReceive(
            Defaults.publisher(.favorites)
                .receive(on: DispatchQueue.main)
        ) { change in
            withAnimation(SettingMotion.spring) {
                favorites = change.newValue
            }
        }
        .onReceive(
            Defaults.publisher(.queryHistory)
                .receive(on: DispatchQueue.main)
        ) { change in
            withAnimation(SettingMotion.spring) {
                history = change.newValue
            }
        }
        .onAppear {
            loadRecords()
        }
    }

    // MARK: Private

    /// Formats export file names.
    private static let exportFileNameFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH-mm-ss"
        return formatter
    }()

    /// Formats export timestamps in a stable format.
    private static let exportTimestampFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    @State private var selectedSection: FavoritesSection = .favorites
    @State private var favorites: [QueryRecord] = []
    @State private var history: [QueryRecord] = []
    @State private var searchText = ""
    @Environment(\.settingFeedback) private var feedback

    private var currentRecords: [QueryRecord] {
        selectedSection == .favorites ? favorites : history
    }

    private var visibleRecords: [QueryRecord] {
        guard !searchText.isEmpty else { return currentRecords }
        return currentRecords.filter {
            $0.queryText.localizedCaseInsensitiveContains(searchText)
                || ($0.translatedResult?.localizedCaseInsensitiveContains(searchText) ?? false)
        }
    }

    private var headerTitleKey: LocalizedStringKey {
        selectedSection == .favorites ? "favorites.title" : "history.title"
    }

    private var emptyStateTitleKey: LocalizedStringKey {
        selectedSection == .favorites ? "favorites.empty" : "history.empty"
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            SettingSegmentedBar(
                segments: [
                    SettingSegment(
                        value: FavoritesSection.history,
                        title: Text("history.tab"),
                        glyph: .history,
                        tint: .blue
                    ),
                    SettingSegment(
                        value: FavoritesSection.favorites,
                        title: Text("favorites.tab"),
                        glyph: .pageFavorites,
                        tint: .amber
                    ),
                ],
                selection: $selectedSection
            )

            SettingSearchField(prompt: "setting.favorites.search", text: $searchText)

            Button {
                clearAllRecords()
            } label: {
                Label("common.delete", systemSymbol: .trash)
                    .labelStyle(.iconOnly)
            }
            .help(Text(headerTitleKey))
            .disabled(currentRecords.isEmpty)

            Menu {
                Button("favorites.export") {
                    exportRecords(for: .favorites)
                }
                .disabled(favorites.isEmpty)
                Button("history.export") {
                    exportRecords(for: .history)
                }
                .disabled(history.isEmpty)
            } label: {
                Label("common.export", systemImage: "square.and.arrow.up")
                    .labelStyle(.iconOnly)
            }
            .frame(width: 56)
        }
    }

    @ViewBuilder private var recordList: some View {
        if currentRecords.isEmpty {
            SettingEmptyState(
                glyph: selectedSection == .favorites ? .pageFavorites : .history,
                tint: selectedSection == .favorites ? .amber : .blue,
                title: emptyStateTitleKey
            )
            .frame(maxHeight: .infinity)
            .id(selectedSection)
        } else if visibleRecords.isEmpty {
            SettingEmptyState(glyph: .search, tint: .slate, title: "setting.favorites.no_match")
                .frame(maxHeight: .infinity)
        } else {
            List {
                ForEach(visibleRecords) { record in
                    QueryRecordRow(record: record, onDelete: {
                        removeRecord(record)
                    })
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            removeRecord(record)
                        } label: {
                            Label("common.delete", systemImage: "trash")
                        }
                    }
                }
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
        }
    }

    /// Removes a record from the currently selected section.
    private func removeRecord(_ record: QueryRecord) {
        switch selectedSection {
        case .favorites:
            QueryRecordManager.shared.removeRecord(id: record.id, from: .favorites)
        case .history:
            QueryRecordManager.shared.removeRecord(id: record.id, from: .history)
        }
        feedback?.show(.removed, title: Text(verbatim: String(record.queryText.prefix(24))))
    }

    /// Clears all records from the currently selected section.
    private func clearAllRecords() {
        let alert = NSAlert()
        alert.messageText = NSLocalizedString("clear_all", comment: "")
        alert.informativeText = selectedSection == .favorites
            ? NSLocalizedString("favorites.clear_confirm", comment: "")
            : NSLocalizedString("history.clear_confirm", comment: "")
        alert.alertStyle = .warning
        alert.addButton(withTitle: NSLocalizedString("ok", comment: ""))
        alert.addButton(withTitle: NSLocalizedString("cancel", comment: ""))

        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            switch selectedSection {
            case .favorites:
                QueryRecordManager.shared.clearAllRecords(for: .favorites)
            case .history:
                QueryRecordManager.shared.clearAllRecords(for: .history)
            }
            loadRecords()
            feedback?.show(.removed, title: Text(headerTitleKey))
        }
    }

    /// Loads the favorites and history data for display.
    private func loadRecords() {
        favorites = QueryRecordManager.shared.getAllRecords(for: .favorites)
        history = QueryRecordManager.shared.getAllRecords(for: .history)
    }

    /// Exports the records for the given type to a CSV file.
    private func exportRecords(for type: QueryRecordManager.RecordType) {
        let savePanel = NSSavePanel()
        savePanel.allowedContentTypes = [UTType.commaSeparatedText]
        savePanel.canCreateDirectories = true
        savePanel.isExtensionHidden = false
        savePanel.nameFieldStringValue = suggestedExportFileName(for: type)
        savePanel.begin { response in
            guard response == .OK, let url = savePanel.url else {
                return
            }
            let records = QueryRecordManager.shared.getAllRecords(for: type)
            let csv = makeCSV(for: records)
            do {
                try csv.write(to: url, atomically: true, encoding: .utf8)
                NSWorkspace.shared.selectFile(url.path, inFileViewerRootedAtPath: "")
            } catch {
                logError("Export records failed: \(error)")
            }
        }
    }

    /// Builds a suggested export filename with a timestamp.
    private func suggestedExportFileName(for type: QueryRecordManager.RecordType) -> String {
        let typeName: String = type == .favorites ? "Favorites" : "History"
        let dateString = Self.exportFileNameFormatter.string(from: Date())
        return "\(Bundle.main.applicationName) \(typeName) \(dateString).csv"
    }

    /// Converts records to a CSV string.
    private func makeCSV(for records: [QueryRecord]) -> String {
        var rows = ["queryText,queryFromLanguage,queryToLanguage,translatedResult,timestamp"]
        rows.reserveCapacity(records.count + 1)
        for record in records {
            let timestamp = Self.exportTimestampFormatter.string(from: record.timestamp)
            let values = [
                record.queryText,
                record.queryFromLanguage.localizedName,
                record.queryToLanguage.localizedName,
                record.translatedResult ?? "",
                timestamp,
            ]
            rows.append(values.map(csvEscaped).joined(separator: ","))
        }
        return rows.joined(separator: "\n")
    }

    /// Escapes a value for CSV output.
    private func csvEscaped(_ value: String) -> String {
        let escaped = value.replacingOccurrences(of: "\"", with: "\"\"")
        if value.contains("\"")
            || value.contains(",")
            || value.contains("\n")
            || value.contains("\r") {
            return "\"\(escaped)\""
        }
        return escaped
    }
}

// MARK: - FavoritesSection

/// Represents the section shown in the favorites tab.
private enum FavoritesSection: String, CaseIterable, Identifiable {
    case favorites
    case history

    // MARK: Internal

    var id: String { rawValue }
}

// MARK: - QueryRecordRow

/// Displays a query record with quick actions.
struct QueryRecordRow: View {
    // MARK: Internal

    let record: QueryRecord
    let onDelete: () -> ()

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(record.queryText)
                    .font(.system(size: 13.5, weight: .semibold))
                    .lineLimit(1)
                if let translatedResult = record.translatedResult,
                   !translatedResult.isEmpty {
                    Text(translatedResult)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Text(Self.timestampFormatter.string(from: record.timestamp))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            Spacer()
            HStack(spacing: 12) {
                Button {
                    performQuery()
                } label: {
                    Label("common.query", systemImage: "magnifyingglass")
                        .labelStyle(.titleAndIcon)
                }

                Button(role: .destructive) {
                    onDelete()
                } label: {
                    Label("common.delete", systemImage: "trash")
                        .labelStyle(.iconOnly)
                        .foregroundStyle(isHovered ? Color.red : Color.secondary)
                }
                .buttonStyle(.borderless)
            }
            .opacity(isHovered ? 1 : 0.65)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 6)
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(isHovered ? 0.045 : 0))
        }
        .onHover { hovering in
            withAnimation(SettingMotion.hover) {
                isHovered = hovering
            }
        }
    }

    // MARK: Private

    /// Formats timestamps without relative updates.
    private static let timestampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    @State private var isHovered = false

    /// Replays the query stored in this record.
    private func performQuery() {
        let windowType = Defaults[.shortcutSelectTranslateWindowType]

        // Trigger a new query with the stored text and languages
        let windowManager = EZWindowManager.shared()
        windowManager.showFloating(windowType, queryText: record.queryText, autoQuery: true, actionType: .inputQuery)
    }
}
