//
//  SettingSidebar.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import AppKit
import SwiftUI

// MARK: - SettingSidebar

/// App badge, search field and the grouped page list.
struct SettingSidebar: View {
    // MARK: Lifecycle

    init(
        selection: SettingPage,
        allowsSearchShortcut: Bool = true,
        onSelect: @escaping (SettingPage) -> (),
        onPick: @escaping (SettingSearchEntry) -> ()
    ) {
        self.selection = selection
        self.allowsSearchShortcut = allowsSearchShortcut
        self.onSelect = onSelect
        self.onPick = onPick
        _listSelection = State(initialValue: selection)
    }

    // MARK: Internal

    let selection: SettingPage
    /// Off while shortcuts can be recorded, so ⌘F stays available to the recorder.
    var allowsSearchShortcut = true
    let onSelect: (SettingPage) -> ()
    let onPick: (SettingSearchEntry) -> ()

    var body: some View {
        VStack(spacing: 0) {
            SettingBrandBadge()
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .padding(.bottom, 10)

            SettingSearchField(
                prompt: "setting.search.placeholder",
                text: $query,
                focusRequest: focusRequest
            ) {
                if let first = matches.first {
                    pick(first)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 6)

            if query.isEmpty {
                pageList
            } else {
                resultList
            }
        }
        .background {
            if allowsSearchShortcut {
                Button("setting.search.placeholder") {
                    focusRequest += 1
                }
                .keyboardShortcut("f", modifiers: .command)
                .opacity(0)
                .accessibilityHidden(true)
            }
        }
        .onChange(of: query) { newValue in
            matches = index.matches(for: newValue)
        }
        .onChange(of: selection) { newSelection in
            // Only pull external route jumps (e.g. search or deep link) when no sidebar click is pending.
            if pendingPage == nil, listSelection != newSelection {
                listSelection = newSelection
            }
        }
    }

    // MARK: Private

    @State private var query = ""
    @State private var matches: [SettingSearchIndex.Match] = []
    @State private var index = SettingSearchIndex()
    @State private var focusRequest = 0
    @State private var listSelection: SettingPage
    @State private var pendingPage: SettingPage?
    @State private var selectionRevision = 0

    private var listSelectionBinding: Binding<SettingPage?> {
        Binding(
            get: { listSelection },
            set: { page in
                guard let page, page != listSelection else { return }
                listSelection = page
                selectionRevision += 1
                let revision = selectionRevision
                pendingPage = page
                // Swap pages after the table finishes handling the click: rebuilding the detail
                // column from inside the selection callback re-enters AppKit layout.
                DispatchQueue.main.async {
                    guard revision == selectionRevision else { return }
                    pendingPage = nil
                    onSelect(page)
                }
            }
        )
    }

    private var pageList: some View {
        List(selection: listSelectionBinding) {
            ForEach(SettingPageGroup.sidebar) { group in
                Section {
                    ForEach(group.pages) { page in
                        SettingSidebarRow(page: page, isSelected: page == listSelection)
                            .tag(page)
                    }
                } header: {
                    Text(group.titleKey)
                }
            }
        }
        .listStyle(.sidebar)
    }

    @ViewBuilder private var resultList: some View {
        if matches.isEmpty {
            SettingEmptyState(glyph: .search, tint: .slate, title: "setting.search.empty")
            Spacer()
        } else {
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(matches) { match in
                        SettingSearchResultRow(match: match) {
                            pick(match)
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
            }
        }
    }

    private func pick(_ match: SettingSearchIndex.Match) {
        query = ""
        selectionRevision += 1
        pendingPage = nil
        listSelection = match.entry.page
        onPick(match.entry)
    }
}

// MARK: - SettingBrandBadge

private struct SettingBrandBadge: View {
    // MARK: Internal

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 42, height: 42)
                .rotationEffect(.degrees(isHovered && !reduceMotion ? -9 : 0))
                .scaleEffect(isHovered && !reduceMotion ? 1.1 : 1)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: Bundle.main.applicationName)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .lineLimit(1)
                Text(verbatim: "v\(version)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(SettingMotion.bounce) {
                isHovered = hovering
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Private

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    }
}

// MARK: - SettingSidebarRow

private struct SettingSidebarRow: View {
    let page: SettingPage
    let isSelected: Bool

    var body: some View {
        Label {
            Text(page.titleKey)
                .fontWeight(isSelected ? .semibold : .regular)
        } icon: {
            SettingIconTile(glyph: page.glyph, tint: page.tint, size: 23)
                .scaleEffect(isSelected ? 1.1 : 1)
                .animation(SettingMotion.bounce, value: isSelected)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - SettingSearchResultRow

private struct SettingSearchResultRow: View {
    // MARK: Internal

    let match: SettingSearchIndex.Match
    let action: () -> ()

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                SettingIconTile(glyph: match.entry.glyph, tint: match.entry.page.tint, size: 23)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: match.title)
                        .font(.system(size: 12))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if !match.entry.isPage {
                        Text(match.entry.page.titleKey)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .background {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(isHovered ? 0.08 : 0))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(SettingPressButtonStyle())
        .onHover { hovering in
            isHovered = hovering
        }
    }

    // MARK: Private

    @State private var isHovered = false
}
