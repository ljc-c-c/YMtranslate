//
//  StartPageView.swift
//  YMtranslate iOS
//
//  Welcoming, Apple HIG-aligned Start Page with Claude's warm editorial typography and surfaces.
//  Shows pinned favorites, recent manga visits, and current OCR/translation readiness at a glance.
//

import SwiftUI

// MARK: - StartPageView

struct StartPageView: View {
    // MARK: Internal

    @ObservedObject var bookmarkStore: BookmarkStore

    let onOpenURL: (String) -> ()
    let onOpenSettings: () -> ()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                headerSection
                favoritesSection
                if !bookmarkStore.recentVisits.isEmpty {
                    recentSection
                }
                engineStatusSection
                footerHint
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 28)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .background(AppPalette.canvas.ignoresSafeArea())
        .sheet(isPresented: $showsAddBookmark) {
            BookmarkEditorSheet(
                mode: .add,
                initialTitle: "",
                initialURL: ""
            ) { title, url in
                if bookmarkStore.addBookmark(title: title, urlString: url) {
                    Toast.show(String(localized: "start.bookmark_added"), icon: "star.fill")
                }
            }
            .appAppearance()
        }
        .sheet(item: $editingBookmark) { bookmark in
            BookmarkEditorSheet(
                mode: .edit,
                initialTitle: bookmark.title,
                initialURL: bookmark.urlString
            ) { title, url in
                bookmarkStore.updateBookmark(bookmark, title: title, urlString: url)
                Toast.show(String(localized: "start.bookmark_updated"), icon: "checkmark.circle.fill")
            }
            .appAppearance()
        }
    }

    // MARK: Private

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @AppStorage(PreferenceKey.ocrServiceID) private var ocrServiceID = MangaOCRService.general.rawValue
    @AppStorage(PreferenceKey.translationServiceID) private var translationServiceID = TranslationService
        .bilibiliPresetID

    @State private var showsAddBookmark = false
    @State private var editingBookmark: StartPageBookmark?

    private var gridColumns: [GridItem] {
        let count = horizontalSizeClass == .regular ? 3 : 2
        return Array(repeating: GridItem(.flexible(), spacing: 12), count: count)
    }

    private var currentOCRTitle: String {
        let service = MangaOCRService(rawValue: ocrServiceID) ?? .general
        return service.shortTitle
    }

    private var currentTranslator: TranslationService? {
        MangaTranslationPreferences.service(withID: translationServiceID) ?? MangaTranslationPreferences.translator()
    }

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "character.book.closed.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AppPalette.accent)
                        .frame(width: AppMetrics.Badge.row, height: AppMetrics.Badge.row)
                        .background(
                            AppPalette.accentSoft,
                            in: RoundedRectangle(
                                cornerRadius: AppMetrics.Radius.badge(AppMetrics.Badge.row),
                                style: .continuous
                            )
                        )
                    Text(String(localized: "start.badge"))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(AppPalette.textSecondary)
                }

                Spacer()

                HStack(spacing: 8) {
                    headerIconButton("plus", label: "start.add_bookmark") {
                        showsAddBookmark = true
                    }
                    headerIconButton("gearshape", label: "settings.title") {
                        onOpenSettings()
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("YMtranslate")
                    .font(.system(size: 30, weight: .semibold, design: .serif))
                    .foregroundStyle(AppPalette.textPrimary)
                Text(String(localized: "start.subtitle"))
                    .font(.subheadline)
                    .foregroundStyle(AppPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var favoritesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(String(localized: "start.favorites"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppPalette.textPrimary)
                if !bookmarkStore.bookmarks.isEmpty {
                    Text("\(bookmarkStore.bookmarks.count)")
                        .font(.caption.monospacedDigit().weight(.medium))
                        .foregroundStyle(AppPalette.textTertiary)
                }
                Spacer()
                Button {
                    showsAddBookmark = true
                } label: {
                    Text(String(localized: "add"))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AppPalette.accent)
                }
                .buttonStyle(TactileButtonStyle())
            }

            if bookmarkStore.bookmarks.isEmpty {
                emptyFavoritesCard
            } else {
                LazyVGrid(columns: gridColumns, spacing: 12) {
                    ForEach(bookmarkStore.bookmarks) { bookmark in
                        BookmarkCard(
                            bookmark: bookmark,
                            isAutoReader: isAutoReaderDomain(bookmark.host),
                            onOpen: { onOpenURL(bookmark.urlString) },
                            onEdit: { editingBookmark = bookmark },
                            onAddToReaderSites: { addDomainToAutoReader(bookmark.urlString) },
                            onRemove: {
                                withAnimation(AppMotion.smooth) {
                                    bookmarkStore.removeBookmark(bookmark)
                                }
                                Toast.show(String(localized: "start.bookmark_removed"), icon: "star.slash")
                            }
                        )
                    }
                }
            }
        }
    }

    private var emptyFavoritesCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "star")
                .font(.system(size: 22, weight: .regular))
                .foregroundStyle(AppPalette.textTertiary)
            Text(String(localized: "start.favorites_empty_title"))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(AppPalette.textPrimary)
            Text(String(localized: "start.favorites_empty_subtitle"))
                .font(.caption)
                .foregroundStyle(AppPalette.textSecondary)
                .multilineTextAlignment(.center)
            Button {
                showsAddBookmark = true
            } label: {
                Text(String(localized: "start.add_bookmark"))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(AppPalette.accent)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(AppPalette.accentSoft, in: Capsule(style: .continuous))
            }
            .buttonStyle(TactileButtonStyle())
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .padding(.horizontal, 16)
        .background {
            RoundedRectangle(cornerRadius: AppMetrics.Radius.card, style: .continuous)
                .fill(AppPalette.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: AppMetrics.Radius.card, style: .continuous)
                        .strokeBorder(AppPalette.separator, lineWidth: 0.5)
                )
        }
    }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(String(localized: "start.recent"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppPalette.textPrimary)
                Spacer()
                Button {
                    withAnimation(AppMotion.smooth) {
                        bookmarkStore.clearRecentVisits()
                    }
                } label: {
                    Text(String(localized: "start.clear"))
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(AppPalette.textSecondary)
                }
                .buttonStyle(TactileButtonStyle())
            }

            VStack(spacing: 0) {
                ForEach(Array(bookmarkStore.recentVisits.enumerated()), id: \.element.id) { index, visit in
                    let bookmarked = bookmarkStore.isBookmarked(visit.urlString)
                    HStack(spacing: 12) {
                        Button {
                            onOpenURL(visit.urlString)
                        } label: {
                            HStack(spacing: 12) {
                                Text(visit.monogram)
                                    .font(.system(size: 13, weight: .semibold, design: .serif))
                                    .foregroundStyle(visit.toneColor)
                                    .frame(width: AppMetrics.Badge.row, height: AppMetrics.Badge.row)
                                    .background(
                                        visit.toneColor.opacity(0.13),
                                        in: RoundedRectangle(
                                            cornerRadius: AppMetrics.Radius.badge(AppMetrics.Badge.row),
                                            style: .continuous
                                        )
                                    )

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(visit.displayTitle)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(AppPalette.textPrimary)
                                        .lineLimit(1)
                                    Text(visit.host)
                                        .font(.caption)
                                        .foregroundStyle(AppPalette.textSecondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 4)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            let added = bookmarkStore.toggleBookmark(
                                title: visit.displayTitle,
                                urlString: visit.urlString
                            )
                            Toast.show(
                                String(localized: added ? "start.bookmark_added" : "start.bookmark_removed"),
                                icon: added ? "star.fill" : "star.slash"
                            )
                        } label: {
                            Image(systemName: bookmarked ? "star.fill" : "star")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(bookmarked ? AppPalette.accent : AppPalette.textTertiary)
                                .appIconButton()
                        }
                        .buttonStyle(TactileButtonStyle())
                        .accessibilityLabel(String(localized: bookmarked ? "browser.unbookmark" : "browser.bookmark"))
                    }
                    .padding(.leading, 14)
                    .padding(.trailing, 6)
                    .padding(.vertical, 8)

                    if index < bookmarkStore.recentVisits.count - 1 {
                        Rectangle()
                            .fill(AppPalette.separator)
                            .frame(height: 0.5)
                            .padding(.leading, 56)
                    }
                }
            }
            .background {
                RoundedRectangle(cornerRadius: AppMetrics.Radius.card, style: .continuous)
                    .fill(AppPalette.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: AppMetrics.Radius.card, style: .continuous)
                            .strokeBorder(AppPalette.separator, lineWidth: 0.5)
                    )
            }
        }
    }

    private var engineStatusSection: some View {
        let translator = currentTranslator
        let isReady = translator?.isUsable ?? false
        let serviceTitle = translator?.title ?? String(localized: "setting.manga.none")

        return VStack(alignment: .leading, spacing: 10) {
            Text(String(localized: "start.engine_title"))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppPalette.textPrimary)

            Button(action: onOpenSettings) {
                HStack(spacing: 12) {
                    Image(systemName: "character.bubble")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AppPalette.accent)
                        .frame(width: AppMetrics.Badge.card, height: AppMetrics.Badge.card)
                        .background(
                            AppPalette.accentSoft,
                            in: RoundedRectangle(
                                cornerRadius: AppMetrics.Radius.badge(AppMetrics.Badge.card),
                                style: .continuous
                            )
                        )

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(serviceTitle)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(AppPalette.textPrimary)
                                .lineLimit(1)
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(isReady ? AppPalette.success : AppPalette.warning)
                                    .frame(width: 6, height: 6)
                                Text(String(localized: isReady ? "start.engine_ready" : "start.engine_needs_key"))
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(isReady ? AppPalette.success : AppPalette.warning)
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(
                                (isReady ? AppPalette.success : AppPalette.warning).opacity(0.11),
                                in: Capsule(style: .continuous)
                            )
                        }
                        Text(String(format: String(localized: "start.engine_ocr_format %@"), currentOCRTitle))
                            .font(.caption)
                            .foregroundStyle(AppPalette.textSecondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppPalette.textTertiary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background {
                    RoundedRectangle(cornerRadius: AppMetrics.Radius.card, style: .continuous)
                        .fill(AppPalette.surface)
                        .overlay(
                            RoundedRectangle(cornerRadius: AppMetrics.Radius.card, style: .continuous)
                                .strokeBorder(AppPalette.separator, lineWidth: 0.5)
                        )
                }
            }
            .buttonStyle(CardButtonStyle(cornerRadius: AppMetrics.Radius.card))
        }
    }

    private var footerHint: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle")
                .font(.caption)
                .foregroundStyle(AppPalette.textTertiary)
                .padding(.top, 1)
            Text(String(localized: "start.footer_hint"))
                .font(.caption)
                .foregroundStyle(AppPalette.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 2)
    }

    private func headerIconButton(
        _ symbol: String,
        label: String.LocalizationValue,
        action: @escaping () -> ()
    )
        -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(AppPalette.textPrimary)
                .frame(width: AppMetrics.Button.small, height: AppMetrics.Button.small)
                .background {
                    Circle()
                        .fill(AppPalette.surface)
                        .overlay(Circle().strokeBorder(AppPalette.separator, lineWidth: 0.5))
                }
                .appIconButton()
        }
        .buttonStyle(TactileButtonStyle())
        .accessibilityLabel(String(localized: label))
    }

    private func isAutoReaderDomain(_ host: String) -> Bool {
        let lower = host.lowercased()
        return MangaTranslationPreferences.automaticReaderDomains.contains { domain in
            lower == domain || lower.hasSuffix("." + domain)
        }
    }

    private func addDomainToAutoReader(_ urlString: String) {
        guard let domain = MangaTranslationPreferences.websiteDomain(from: urlString) else { return }
        let added = MangaTranslationPreferences.addAutomaticReaderDomain(domain)
        Toast.show(
            String(localized: added ? "mangadex.websites.added" : "mangadex.websites.already_added"),
            icon: added ? "checkmark.circle.fill" : "info.circle.fill"
        )
        MangaDexTranslation.shared.readerPreferencesDidChange()
    }
}

// MARK: - BookmarkCard

private struct BookmarkCard: View {
    let bookmark: StartPageBookmark
    let isAutoReader: Bool
    let onOpen: () -> ()
    let onEdit: () -> ()
    let onAddToReaderSites: () -> ()
    let onRemove: () -> ()

    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onOpen()
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    Text(bookmark.monogram)
                        .font(.system(size: 16, weight: .semibold, design: .serif))
                        .foregroundStyle(bookmark.toneColor)
                        .frame(width: AppMetrics.Badge.card, height: AppMetrics.Badge.card)
                        .background(
                            bookmark.toneColor.opacity(0.13),
                            in: RoundedRectangle(
                                cornerRadius: AppMetrics.Radius.badge(AppMetrics.Badge.card),
                                style: .continuous
                            )
                        )

                    Spacer()

                    if isAutoReader {
                        Image(systemName: "character.bubble")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(AppPalette.textTertiary)
                            .padding(.top, 2)
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(bookmark.displayTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppPalette.textPrimary)
                        .lineLimit(1)
                    Text(bookmark.host)
                        .font(.caption)
                        .foregroundStyle(AppPalette.textSecondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background {
                RoundedRectangle(cornerRadius: AppMetrics.Radius.card, style: .continuous)
                    .fill(AppPalette.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: AppMetrics.Radius.card, style: .continuous)
                            .strokeBorder(AppPalette.separator, lineWidth: 0.5)
                    )
                    .shadow(color: .black.opacity(0.03), radius: 8, y: 2)
            }
        }
        .buttonStyle(CardButtonStyle(cornerRadius: AppMetrics.Radius.card))
        .contextMenu {
            Button { onOpen() } label: {
                Label(String(localized: "start.context.open"), systemImage: "safari")
            }
            Button { onEdit() } label: {
                Label(String(localized: "start.context.edit"), systemImage: "pencil")
            }
            if !isAutoReader {
                Button { onAddToReaderSites() } label: {
                    Label(
                        String(localized: "mangadex.websites.add_current"),
                        systemImage: "plus.rectangle.on.rectangle"
                    )
                }
            }
            Divider()
            Button(role: .destructive) { onRemove() } label: {
                Label(String(localized: "start.context.remove"), systemImage: "trash")
            }
        }
    }
}

// MARK: - BookmarkEditorSheet

struct BookmarkEditorSheet: View {
    // MARK: Lifecycle

    init(
        mode: Mode,
        initialTitle: String,
        initialURL: String,
        onSave: @escaping (String, String) -> ()
    ) {
        self.mode = mode
        self.onSave = onSave
        _title = State(initialValue: initialTitle)
        _urlString = State(initialValue: initialURL)
    }

    // MARK: Internal

    enum Mode {
        case add
        case edit

        // MARK: Internal

        var title: String {
            switch self {
            case .add: String(localized: "start.add_bookmark")
            case .edit: String(localized: "start.edit_bookmark")
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(String(localized: "start.bookmark_name_placeholder"), text: $title)
                        .textInputAutocapitalization(.words)
                    TextField(String(localized: "start.bookmark_url_placeholder"), text: $urlString)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .focused($urlFocused)
                } footer: {
                    Text(String(localized: "start.bookmark_editor_footer"))
                }
                .listRowBackground(AppPalette.surface)
            }
            .scrollContentBackground(.hidden)
            .background(AppPalette.canvas)
            .navigationTitle(mode.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "save")) {
                        onSave(title, urlString)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(BookmarkStore.sanitizedURLString(from: urlString) == nil)
                }
            }
            .onAppear {
                if mode == .add, urlString.isEmpty {
                    urlFocused = true
                }
            }
        }
        .tint(AppPalette.accent)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var urlString: String
    @FocusState private var urlFocused: Bool

    private let mode: Mode
    private let onSave: (String, String) -> ()
}
