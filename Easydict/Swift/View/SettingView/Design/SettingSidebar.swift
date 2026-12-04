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
    }

    // MARK: Private

    @State private var query = ""
    @State private var matches: [SettingSearchIndex.Match] = []
    @State private var index = SettingSearchIndex()
    @State private var focusRequest = 0

    /// Pure SwiftUI sidebar list driven directly by `selection` so AppKit's NSOutlineView
    /// can never hold a second selection state that desyncs from the detail column on rapid clicks.
    private var pageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(SettingPageGroup.sidebar) { group in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(group.titleKey)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 10)
                                .padding(.bottom, 2)

                            ForEach(group.pages) { page in
                                SettingSidebarRow(page: page, isSelected: page == selection) {
                                    onSelect(page)
                                }
                                .id(page)
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 4)
                .padding(.bottom, 12)
            }
            .onChange(of: selection) { newPage in
                withAnimation(.easeInOut(duration: 0.16)) {
                    proxy.scrollTo(newPage, anchor: .center)
                }
            }
        }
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
    // MARK: Internal

    let page: SettingPage
    let isSelected: Bool
    let action: () -> ()

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                SettingIconTile(glyph: page.glyph, tint: page.tint, size: 23)
                    .scaleEffect(isSelected ? 1.08 : 1)
                    .animation(SettingMotion.bounce, value: isSelected)
                Text(page.titleKey)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(
                        isSelected
                            ? Color.accentColor
                            : (isHovered ? Color.primary.opacity(0.06) : Color.clear)
                    )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
    }

    // MARK: Private

    @State private var isHovered = false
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
