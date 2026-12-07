//
//  SettingSidebar.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import AppKit
import Defaults
import SwiftUI

// MARK: - SettingSidebar

/// App badge, search field and the grouped page list.
struct SettingSidebar: View {
    // MARK: Internal

    let selection: SettingPage
    let revealRevision: Int?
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
            if appTheme == .mangaInk {
                MangaInkPalette.sidebarBackground(for: colorScheme)
                    .ignoresSafeArea()
                    .overlay(alignment: .trailing) {
                        Rectangle()
                            .fill(MangaInkPalette.border(for: colorScheme).opacity(0.28))
                            .frame(width: 1.5)
                            .ignoresSafeArea()
                    }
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
    @Environment(\.colorScheme) private var colorScheme

    @Default(.appTheme) private var appTheme

    /// Pure SwiftUI sidebar list driven directly by `selection` so AppKit's NSOutlineView
    /// can never hold a second selection state that desyncs from the detail column on rapid clicks.
    private var pageList: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(SettingPageGroup.sidebar) { group in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(group.titleKey)
                                .font(.system(
                                    size: 11,
                                    weight: appTheme == .mangaInk ? .bold : .semibold,
                                    design: appTheme == .mangaInk ? .rounded : .default
                                ))
                                .foregroundStyle(appTheme == .mangaInk ? MangaInkPalette
                                    .secondaryInk(for: colorScheme) : Color.secondary)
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
                .mangaSettingsScroller(
                    enabled: appTheme == .mangaInk,
                    colorScheme: colorScheme,
                    backdrop: MangaInkPalette.sidebarBackground(for: colorScheme)
                )
            }
            .task(id: revealRevision) {
                guard revealRevision != nil else { return }
                // Search replaces its results with this list. Wait for the rows to be laid out.
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
                proxy.scrollTo(selection)
            }
        }
    }

    @ViewBuilder private var resultList: some View {
        if matches.isEmpty {
            SettingEmptyState(glyph: .search, tint: .slate, title: "setting.search.empty")
            Spacer()
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 2) {
                    ForEach(matches) { match in
                        SettingSearchResultRow(match: match) {
                            pick(match)
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .mangaSettingsScroller(
                    enabled: appTheme == .mangaInk,
                    colorScheme: colorScheme,
                    backdrop: MangaInkPalette.sidebarBackground(for: colorScheme)
                )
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
        let isMangaInk = appTheme == .mangaInk
        Button(action: action) {
            HStack(spacing: 8) {
                SettingIconTile(glyph: page.glyph, tint: page.tint, size: 23)
                    .scaleEffect(isSelected ? 1.08 : 1)
                    .animation(SettingMotion.bounce, value: isSelected)
                Text(page.titleKey)
                    .font(.system(
                        size: 13,
                        weight: isSelected ? (isMangaInk ? .bold : .semibold) : (isMangaInk ? .medium : .regular),
                        design: isMangaInk ? .rounded : .default
                    ))
                    .foregroundStyle(
                        isSelected
                            ? (isMangaInk ? MangaInkPalette.invertedInk(for: colorScheme) : Color.white)
                            : (isMangaInk ? MangaInkPalette.ink(for: colorScheme) : Color.primary)
                    )
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                let shape = RoundedRectangle(cornerRadius: isMangaInk ? 8 : 7, style: .continuous)
                if isMangaInk {
                    ZStack {
                        if isSelected {
                            shape
                                .fill(MangaInkPalette.accent(for: colorScheme))
                                .offset(x: 2.5, y: 2.5)
                        }
                        shape
                            .fill(
                                isSelected
                                    ? MangaInkPalette.ink(for: colorScheme)
                                    : (isHovered ? MangaInkPalette.cardPaper(for: colorScheme) : Color.clear)
                            )
                    }
                } else {
                    shape
                        .fill(
                            isSelected
                                ? Color.accentColor
                                : (isHovered ? Color.primary.opacity(0.06) : Color.clear)
                        )
                }
            }
            .overlay {
                if isMangaInk, isSelected || isHovered {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(
                            MangaInkPalette.border(for: colorScheme),
                            lineWidth: isSelected ? 1.5 : 1.25
                        )
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .onHover { hovering in
            isHovered = hovering
        }
    }

    // MARK: Private

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    @Default(.appTheme) private var appTheme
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
                let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
                if appTheme == .mangaInk {
                    ZStack {
                        if isHovered {
                            shape
                                .fill(MangaInkPalette.hardShadow(for: colorScheme))
                                .offset(x: 2, y: 2)
                            shape
                                .fill(MangaInkPalette.cardPaper(for: colorScheme))
                            shape
                                .strokeBorder(MangaInkPalette.border(for: colorScheme), lineWidth: 1.25)
                        }
                    }
                } else {
                    shape
                        .fill(Color.primary.opacity(isHovered ? 0.08 : 0))
                }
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
    @Environment(\.colorScheme) private var colorScheme

    @Default(.appTheme) private var appTheme
}
