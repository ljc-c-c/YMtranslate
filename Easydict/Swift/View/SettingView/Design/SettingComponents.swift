//
//  SettingComponents.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import SFSafeSymbols
import SwiftUI

// MARK: - SettingPageScaffold

/// Scrollable settings page: header, then cards. Scrolls to the row picked in the search field.
struct SettingPageScaffold<Accessory: View, Content: View>: View {
    // MARK: Lifecycle

    init(
        page: SettingPage,
        @ViewBuilder accessory: @escaping () -> Accessory,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.page = page
        self.accessory = accessory
        self.content = content
    }

    // MARK: Internal

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    SettingPageHeader(page: page, accessory: accessory)
                    content()
                }
                .frame(maxWidth: 760)
                .padding(.horizontal, 28)
                .padding(.top, 20)
                .padding(.bottom, 64)
                .frame(maxWidth: .infinity)
            }
            .onAppear {
                scroll(to: focus, with: proxy)
            }
            .onChange(of: focus) { newValue in
                scroll(to: newValue, with: proxy)
            }
        }
        .background(SettingPageBackground(tint: page.tint))
    }

    // MARK: Private

    @Environment(\.settingFocus) private var focus

    private let page: SettingPage
    private let accessory: () -> Accessory
    private let content: () -> Content

    private func scroll(to glyph: SettingGlyph?, with proxy: ScrollViewProxy) {
        guard let glyph else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            withAnimation(.easeInOut(duration: 0.35)) {
                proxy.scrollTo(glyph, anchor: .center)
            }
        }
    }
}

extension SettingPageScaffold where Accessory == EmptyView {
    init(page: SettingPage, @ViewBuilder content: @escaping () -> Content) {
        self.init(page: page, accessory: { EmptyView() }, content: content)
    }
}

// MARK: - SettingPageHeader

struct SettingPageHeader<Accessory: View>: View {
    // MARK: Internal

    let page: SettingPage
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        HStack(spacing: 14) {
            SettingIconTile(glyph: page.glyph, tint: page.tint, size: 48)
                .shadow(color: page.tint.color.opacity(0.35), radius: 9, y: 4)
                .scaleEffect(isShown || reduceMotion ? 1 : 0.6)
                .rotationEffect(.degrees(isShown || reduceMotion ? 0 : -16))
            VStack(alignment: .leading, spacing: 3) {
                Text(page.titleKey)
                    .font(.system(size: 21, weight: .bold, design: .rounded))
                    .lineLimit(1)
                Text(page.subtitleKey)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 12)
            accessory()
        }
        .onAppear {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.58)) {
                isShown = true
            }
        }
    }

    // MARK: Private

    @State private var isShown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
}

extension SettingPageHeader where Accessory == EmptyView {
    init(page: SettingPage) {
        self.init(page: page, accessory: { EmptyView() })
    }
}

// MARK: - SettingStatusChip

struct SettingStatusChip: View {
    let text: Text
    let tint: SettingTint

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(tint.color)
                .frame(width: 7, height: 7)
            text
                .font(.system(size: 11.5, weight: .medium))
                .monospacedDigit()
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(tint.color.opacity(0.13)))
        .fixedSize()
    }
}

// MARK: - SettingEnabledCountChip

/// Header counter of the switches that are on, rolling as they change.
struct SettingEnabledCountChip: View {
    let switches: [Bool]
    let tint: SettingTint

    var body: some View {
        let count = switches.filter { $0 }.count
        SettingStatusChip(text: Text("setting.header.enabled_count \(count)"), tint: tint)
            .contentTransition(.numericText())
            .animation(SettingMotion.spring, value: count)
    }
}

// MARK: - SettingCard

/// A titled group of rows. `order` staggers the entrance animation.
struct SettingCard<Content: View>: View {
    var title: LocalizedStringKey?
    var footer: LocalizedStringKey?
    var order = 0
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 6)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(spacing: 0) {
                content()
            }
            .modifier(SettingCardSurface())
            if let footer {
                Text(footer)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(SettingEntrance(order: order))
    }
}

// MARK: - SettingEntrance

/// Cards rise into place one after another when a page opens.
struct SettingEntrance: ViewModifier {
    // MARK: Internal

    let order: Int

    func body(content: Content) -> some View {
        content
            .opacity(isShown ? 1 : 0)
            .offset(y: isShown || reduceMotion ? 0 : 14)
            .onAppear {
                withAnimation(.spring(response: 0.42, dampingFraction: 0.84).delay(Double(order) * 0.05)) {
                    isShown = true
                }
            }
    }

    // MARK: Private

    @State private var isShown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
}

// MARK: - SettingDivider

struct SettingDivider: View {
    var body: some View {
        Divider()
            .opacity(0.7)
            .padding(.leading, 56)
    }
}

// MARK: - SettingRow

/// Icon, title, optional description and a trailing control.
struct SettingRow<Control: View>: View {
    // MARK: Internal

    let glyph: SettingGlyph
    var tint: SettingTint = .blue
    let title: LocalizedStringKey
    var subtitle: LocalizedStringKey?
    var isActive = true
    var onTap: (() -> ())?
    @ViewBuilder var control: () -> Control

    var body: some View {
        HStack(spacing: 12) {
            SettingIconTile(glyph: glyph, tint: tint, isActive: isActive && isEnabled)
                .scaleEffect(isHovered && isEnabled ? 1.07 : 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13))
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 16)
            control()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(minHeight: 50)
        .background(Color.primary.opacity(isHovered && isEnabled ? 0.035 : 0))
        .modifier(SettingRowTap(action: isEnabled ? onTap : nil))
        .onHover { hovering in
            withAnimation(SettingMotion.hover) {
                isHovered = hovering
            }
        }
        .opacity(isEnabled ? 1 : 0.55)
        .modifier(SettingSearchAnchor(glyph: glyph))
    }

    // MARK: Private

    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled
}

// MARK: - SettingRowTap

/// Makes the whole row clickable, only for rows that have a row action.
private struct SettingRowTap: ViewModifier {
    let action: (() -> ())?

    func body(content: Content) -> some View {
        if let action {
            content
                .contentShape(Rectangle())
                .onTapGesture(perform: action)
        } else {
            content
        }
    }
}

// MARK: - SettingSearchAnchor

/// Scroll target and highlight for a row found through the search field.
struct SettingSearchAnchor: ViewModifier {
    // MARK: Internal

    let glyph: SettingGlyph

    func body(content: Content) -> some View {
        let isFocused = focus == glyph
        content
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.accentColor.opacity(0.1))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.accentColor, lineWidth: 1.5)
                    }
                    .padding(3)
                    .opacity(isFocused ? 1 : 0)
                    .allowsHitTesting(false)
            }
            .animation(.easeInOut(duration: 0.35), value: isFocused)
            .id(glyph)
    }

    // MARK: Private

    @Environment(\.settingFocus) private var focus
}

// MARK: - SettingToggleRow

/// Switch row. Clicking anywhere on the row flips the switch.
struct SettingToggleRow: View {
    // MARK: Internal

    let glyph: SettingGlyph
    var tint: SettingTint = .blue
    let title: LocalizedStringKey
    var subtitle: LocalizedStringKey?
    @Binding var isOn: Bool

    /// Off for switches that answer with their own dialog.
    var showsFeedback = true

    var body: some View {
        let binding = $isOn.reportingChanges { on in
            if showsFeedback {
                feedback?.show(on ? .enabled : .disabled, title: Text(title))
            }
        }
        SettingRow(
            glyph: glyph,
            tint: tint,
            title: title,
            subtitle: subtitle,
            isActive: isOn,
            onTap: { binding.wrappedValue = !isOn }
        ) {
            Toggle(title, isOn: binding)
                .labelsHidden()
                .toggleStyle(.switch)
        }
    }

    // MARK: Private

    @Environment(\.settingFeedback) private var feedback
}

// MARK: - SettingPickerRow

struct SettingPickerRow<Value: Hashable, Options: View>: View {
    // MARK: Internal

    let glyph: SettingGlyph
    var tint: SettingTint = .blue
    let title: LocalizedStringKey
    var subtitle: LocalizedStringKey?
    @Binding var selection: Value

    @ViewBuilder var options: () -> Options

    var body: some View {
        SettingRow(glyph: glyph, tint: tint, title: title, subtitle: subtitle) {
            Picker(title, selection: $selection.reportingChanges { _ in
                feedback?.show(.updated, title: Text(title))
            }) {
                options()
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
        }
    }

    // MARK: Private

    @Environment(\.settingFeedback) private var feedback
}

// MARK: - LanguageOptionLabel

/// Menu item of a language picker: its badge and localized name.
struct LanguageOptionLabel: View {
    let language: Language

    var body: some View {
        Label {
            Text(verbatim: language.localizedName)
        } icon: {
            Image(nsImage: LanguageBadgeImages.shared.image(forCode: language.code))
        }
        .labelStyle(.titleAndIcon)
    }
}

// MARK: - SettingChoiceTile

/// A selectable thumbnail, for options that are easier to see than to read.
struct SettingChoiceTile<Preview: View>: View {
    // MARK: Internal

    let isSelected: Bool
    var title: Text?
    let accessibilityTitle: Text
    let action: () -> ()
    @ViewBuilder var preview: () -> Preview

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        Button(action: action) {
            VStack(spacing: 5) {
                preview()
                    .frame(width: 62, height: 40)
                    .clipShape(shape)
                    .overlay {
                        shape.strokeBorder(
                            isSelected ? Color.accentColor : Color.primary.opacity(0.14),
                            lineWidth: isSelected ? 2 : 1
                        )
                    }
                if let title {
                    title
                        .font(.system(size: 10.5, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .scaleEffect(isHovered ? 1.06 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(SettingPressButtonStyle())
        .animation(SettingMotion.spring, value: isSelected)
        .onHover { hovering in
            withAnimation(SettingMotion.hover) {
                isHovered = hovering
            }
        }
        .accessibilityLabel(accessibilityTitle)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: Private

    @State private var isHovered = false
}

// MARK: - SettingSegment

struct SettingSegment<Value: Hashable>: Identifiable {
    let value: Value
    let title: Text
    var glyph: SettingGlyph?
    var tint: SettingTint = .blue
    var badge: String?

    var id: Value { value }
}

// MARK: - SettingSegmentedBar

/// Segmented control whose highlight springs into the chosen segment.
struct SettingSegmentedBar<Value: Hashable>: View {
    // MARK: Internal

    let segments: [SettingSegment<Value>]
    @Binding var selection: Value

    var fillsWidth = false

    var body: some View {
        HStack(spacing: 3) {
            ForEach(segments) { segment in
                segmentButton(segment)
            }
        }
        .padding(3)
        .background(Capsule().fill(Color.primary.opacity(0.065)))
        // Only the bar animates. Animating the content it switches, with native views inside,
        // can loop AppKit's constraint passes until the window throws.
        .animation(SettingMotion.spring, value: selection)
        .fixedSize(horizontal: !fillsWidth, vertical: true)
    }

    // MARK: Private

    private func segmentButton(_ segment: SettingSegment<Value>) -> some View {
        let isSelected = segment.value == selection
        return Button {
            selection = segment.value
        } label: {
            HStack(spacing: 5) {
                if let glyph = segment.glyph {
                    glyph.image
                        .resizable()
                        .renderingMode(.template)
                        .frame(width: 15, height: 15)
                }
                segment.title
                    .lineLimit(1)
                if let badge = segment.badge {
                    Text(verbatim: badge)
                        .font(.system(size: 10, weight: .semibold))
                        .monospacedDigit()
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.primary.opacity(isSelected ? 0 : 0.07)))
                        .background(Capsule().fill(Color.white.opacity(isSelected ? 0.24 : 0)))
                }
            }
            // One weight for both states, so selecting never changes a segment's width.
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(isSelected ? Color.white : Color.primary.opacity(0.72))
            .padding(.horizontal, fillsWidth ? 6 : 13)
            .padding(.vertical, 6)
            .frame(maxWidth: fillsWidth ? .infinity : nil)
            // No matched geometry here: sharing a frame between segments, next to native views,
            // sends AppKit into an endless constraint pass loop on macOS 15.
            .background {
                Capsule()
                    .fill(segment.tint.gradient)
                    .shadow(color: segment.tint.color.opacity(0.35), radius: 4, y: 2)
                    .scaleEffect(isSelected ? 1 : 0.6)
                    .opacity(isSelected ? 1 : 0)
            }
            .contentShape(Capsule())
        }
        .buttonStyle(SettingPressButtonStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - SettingSearchField

struct SettingSearchField: View {
    // MARK: Internal

    let prompt: LocalizedStringKey
    @Binding var text: String

    /// Increase to move the keyboard focus into the field.
    var focusRequest = 0
    var onSubmit: () -> () = {}

    var body: some View {
        HStack(spacing: 6) {
            Image(systemSymbol: .magnifyingglass)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isFocused ? Color.accentColor : Color.secondary)
            TextField(text: $text, prompt: Text(prompt)) {
                Text(prompt)
            }
            .labelsHidden()
            .textFieldStyle(.plain)
            .font(.system(size: 12.5))
            .focused($isFocused)
            .onSubmit(onSubmit)
            .onExitCommand {
                text = ""
            }
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemSymbol: .xmarkCircleFill)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(SettingPressButtonStyle())
                .transition(.scale.combined(with: .opacity))
                .accessibilityLabel(Text("common.delete"))
            }
        }
        .padding(.horizontal, 9)
        .frame(height: 28)
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.accentColor.opacity(isFocused ? 0.75 : 0), lineWidth: 1.5)
                .allowsHitTesting(false)
        }
        .animation(SettingMotion.hover, value: isFocused)
        .animation(SettingMotion.spring, value: text.isEmpty)
        .onChange(of: focusRequest) { _ in
            isFocused = true
        }
    }

    // MARK: Private

    @FocusState private var isFocused: Bool
}

// MARK: - SettingEmptyState

struct SettingEmptyState<Actions: View>: View {
    // MARK: Internal

    let glyph: SettingGlyph
    let tint: SettingTint
    let title: LocalizedStringKey
    var message: LocalizedStringKey?
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        VStack(spacing: 12) {
            SettingIconTile(glyph: glyph, tint: tint, size: 64)
                .shadow(color: tint.color.opacity(0.35), radius: 14, y: 6)
                .scaleEffect(isShown || reduceMotion ? 1 : 0.5)
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .multilineTextAlignment(.center)
            if let message {
                Text(message)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            actions()
        }
        .padding(28)
        .frame(maxWidth: .infinity)
        .onAppear {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.55)) {
                isShown = true
            }
        }
    }

    // MARK: Private

    @State private var isShown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
}

extension SettingEmptyState where Actions == EmptyView {
    init(glyph: SettingGlyph, tint: SettingTint, title: LocalizedStringKey, message: LocalizedStringKey? = nil) {
        self.init(glyph: glyph, tint: tint, title: title, message: message, actions: { EmptyView() })
    }
}

// MARK: - SettingActionButtonRole

enum SettingActionButtonRole {
    case primary(SettingTint = .blue)
    case tinted(SettingTint = .blue)
    case secondary
    case destructive
}

// MARK: - SettingActionPillLabel

/// Capsule label matching YMtranslate's settings design language (used by both Button and Menu).
struct SettingActionPillLabel: View {
    // MARK: Internal

    let title: Text
    var symbol: SFSymbol?
    var trailingSymbol: SFSymbol?
    var role: SettingActionButtonRole = .secondary
    var isCompact = false
    var isLoading = false

    var body: some View {
        HStack(spacing: isCompact ? 4 : 5) {
            if isLoading {
                ProgressView()
                    .controlSize(.mini)
                    .scaleEffect(0.8)
            } else if let symbol {
                Image(systemSymbol: symbol)
                    .font(.system(size: isCompact ? 10.5 : 11.5, weight: .semibold))
            }
            title
                .font(.system(size: isCompact ? 11.5 : 12, weight: fontWeight))
                .lineLimit(1)
            if let trailingSymbol {
                Image(systemSymbol: trailingSymbol)
                    .font(.system(size: 9, weight: .semibold))
                    .opacity(0.75)
            }
        }
        .foregroundStyle(foregroundColor)
        .padding(.horizontal, isCompact ? 10 : 12)
        .padding(.vertical, isCompact ? 4.5 : 5.5)
        .background(backgroundView)
        .overlay {
            Capsule()
                .strokeBorder(borderColor, lineWidth: 0.75)
                .allowsHitTesting(false)
        }
        .contentShape(Capsule())
        .opacity(isEnabled ? 1 : 0.48)
        .onHover { hovering in
            withAnimation(SettingMotion.hover) {
                isHovered = hovering
            }
        }
    }

    // MARK: Private

    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme

    private var fontWeight: Font.Weight {
        switch role {
        case .primary:
            .semibold
        default:
            .medium
        }
    }

    private var foregroundColor: Color {
        switch role {
        case .primary:
            .white
        case let .tinted(tint):
            tint.color
        case .secondary:
            .primary.opacity(0.88)
        case .destructive:
            SettingTint.red.color
        }
    }

    private var borderColor: Color {
        switch role {
        case .primary:
            Color.white.opacity(0.18)
        case let .tinted(tint):
            tint.color.opacity(isHovered && isEnabled ? 0.36 : 0.22)
        case .secondary:
            Color.primary.opacity(isHovered && isEnabled ? 0.16 : 0.1)
        case .destructive:
            SettingTint.red.color.opacity(isHovered && isEnabled ? 0.36 : 0.22)
        }
    }

    @ViewBuilder private var backgroundView: some View {
        switch role {
        case let .primary(tint):
            Capsule()
                .fill(tint.gradient)
                .brightness(isHovered && isEnabled ? 0.04 : 0)
                .shadow(
                    color: tint.color.opacity(isEnabled ? (isHovered ? 0.36 : 0.24) : 0),
                    radius: isHovered ? 6 : 4,
                    y: 2
                )
        case let .tinted(tint):
            Capsule()
                .fill(tint.color.opacity(isHovered && isEnabled ? 0.2 : 0.12))
        case .secondary:
            Capsule()
                .fill(
                    colorScheme == .dark
                        ? Color.white.opacity(isHovered && isEnabled ? 0.12 : 0.07)
                        : Color.primary.opacity(isHovered && isEnabled ? 0.085 : 0.045)
                )
        case .destructive:
            Capsule()
                .fill(SettingTint.red.color.opacity(isHovered && isEnabled ? 0.19 : 0.11))
        }
    }
}

// MARK: - SettingActionButton

/// Styled settings capsule button with press bounce and hover feedback.
struct SettingActionButton: View {
    // MARK: Lifecycle

    init(
        _ titleKey: LocalizedStringKey,
        symbol: SFSymbol? = nil,
        role: SettingActionButtonRole = .secondary,
        isCompact: Bool = false,
        isLoading: Bool = false,
        action: @escaping () -> ()
    ) {
        self.title = Text(titleKey)
        self.symbol = symbol
        self.role = role
        self.isCompact = isCompact
        self.isLoading = isLoading
        self.action = action
    }

    init(
        title: Text,
        symbol: SFSymbol? = nil,
        role: SettingActionButtonRole = .secondary,
        isCompact: Bool = false,
        isLoading: Bool = false,
        action: @escaping () -> ()
    ) {
        self.title = title
        self.symbol = symbol
        self.role = role
        self.isCompact = isCompact
        self.isLoading = isLoading
        self.action = action
    }

    // MARK: Internal

    let title: Text
    var symbol: SFSymbol?
    var role: SettingActionButtonRole = .secondary
    var isCompact = false
    var isLoading = false
    let action: () -> ()

    var body: some View {
        Button(action: action) {
            SettingActionPillLabel(
                title: title,
                symbol: symbol,
                role: role,
                isCompact: isCompact,
                isLoading: isLoading
            )
        }
        .buttonStyle(SettingPressButtonStyle())
    }
}

// MARK: - SettingFocusKey

private struct SettingFocusKey: EnvironmentKey {
    static let defaultValue: SettingGlyph? = nil
}

extension EnvironmentValues {
    /// Row to scroll to and highlight, set after picking a search result.
    var settingFocus: SettingGlyph? {
        get { self[SettingFocusKey.self] }
        set { self[SettingFocusKey.self] = newValue }
    }
}
