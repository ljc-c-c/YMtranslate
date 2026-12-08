//
//  SettingComponents.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import AppKit
import Defaults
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
            ScrollView(.vertical, showsIndicators: appTheme == .mangaInk) {
                VStack(alignment: .leading, spacing: 20) {
                    SettingPageHeader(page: page, accessory: accessory)
                    content()
                }
                .frame(maxWidth: 760)
                .padding(.horizontal, 28)
                .padding(.top, 20)
                .padding(.bottom, 64)
                .frame(maxWidth: .infinity)
                .mangaSettingsScroller(
                    enabled: appTheme == .mangaInk,
                    colorScheme: colorScheme,
                    backdrop: MangaInkPalette.pageBackground(for: colorScheme)
                )
            }
            .scrollIndicators(appTheme == .mangaInk ? .visible : .hidden, axes: .vertical)
            .task(id: focus) {
                guard let focus else { return }
                // Wait for the scroll view to lay out its target. A new route cancels the old jump.
                try? await Task.sleep(for: .milliseconds(200))
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.35)) {
                    proxy.scrollTo(focus, anchor: .center)
                }
            }
        }
        .background(SettingPageBackground(tint: page.tint))
    }

    // MARK: Private

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.settingFocus) private var focus

    @Default(.appTheme) private var appTheme

    private let page: SettingPage
    private let accessory: () -> Accessory
    private let content: () -> Content
}

extension SettingPageScaffold where Accessory == EmptyView {
    init(page: SettingPage, @ViewBuilder content: @escaping () -> Content) {
        self.init(page: page, accessory: { EmptyView() }, content: content)
    }
}

// MARK: - MangaSettingsScrollerStyle

extension View {
    func mangaSettingsScroller(enabled: Bool, colorScheme: ColorScheme, backdrop: Color) -> some View {
        background {
            if enabled {
                MangaSettingsScrollerStyle(colorScheme: colorScheme, backdrop: backdrop)
                    .frame(width: 0, height: 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
}

// MARK: - MangaSettingsScrollerStyle

/// Skins AppKit's own scroller so dragging, paging, accessibility and system visibility still work.
private struct MangaSettingsScrollerStyle: NSViewRepresentable {
    final class InstallerView: NSView {
        // MARK: Internal

        var colorScheme: ColorScheme = .light
        var backdrop = NSColor.clear

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil {
                restoreScroller()
            } else {
                installStyle()
            }
        }

        override func layout() {
            super.layout()
            installStyle()
        }

        func installStyle() {
            guard window != nil,
                  let scrollView = enclosingScrollView,
                  let currentScroller = scrollView.verticalScroller else { return }
            if let themedScroller, currentScroller === themedScroller {
                themedScroller.colorScheme = colorScheme
                themedScroller.backdrop = backdrop
                return
            }

            restoreScroller()
            let scroller = MangaSettingsScroller(frame: currentScroller.frame)
            scroller.controlSize = currentScroller.controlSize
            scroller.colorScheme = colorScheme
            scroller.backdrop = backdrop
            originalScroller = currentScroller
            themedScroller = scroller
            styledScrollView = scrollView
            scrollView.verticalScroller = scroller
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }

        func restoreScroller() {
            if let styledScrollView, let themedScroller, styledScrollView.verticalScroller === themedScroller {
                styledScrollView.verticalScroller = originalScroller
                styledScrollView.reflectScrolledClipView(styledScrollView.contentView)
            }
            originalScroller = nil
            themedScroller = nil
            styledScrollView = nil
        }

        // MARK: Private

        private weak var styledScrollView: NSScrollView?
        private weak var themedScroller: MangaSettingsScroller?
        private var originalScroller: NSScroller?
    }

    let colorScheme: ColorScheme
    let backdrop: Color

    static func dismantleNSView(_ view: InstallerView, coordinator: ()) {
        view.restoreScroller()
    }

    func makeNSView(context: Context) -> InstallerView {
        InstallerView()
    }

    func updateNSView(_ view: InstallerView, context: Context) {
        view.colorScheme = colorScheme
        view.backdrop = NSColor(backdrop)
        view.installStyle()
    }
}

// MARK: - MangaSettingsScroller

private final class MangaSettingsScroller: NSScroller {
    override class var isCompatibleWithOverlayScrollers: Bool { true }

    var colorScheme: ColorScheme = .light {
        didSet {
            if colorScheme != oldValue {
                needsDisplay = true
            }
        }
    }

    var backdrop = NSColor.clear {
        didSet {
            if backdrop != oldValue {
                needsDisplay = true
            }
        }
    }

    override func drawKnobSlot(in slotRect: NSRect, highlight: Bool) {
        // The inset rail sits on the same paper as the page, including with legacy scrollers.
        if scrollerStyle == .legacy {
            backdrop.setFill()
            bounds.fill()
        }
        let rail = slotRect.insetBy(dx: max(2, (slotRect.width - 7) / 2), dy: 3)
        guard rail.width > 0, rail.height > 0 else { return }
        let path = NSBezierPath(roundedRect: rail, xRadius: 4, yRadius: 4)
        NSColor(MangaInkPalette.tone(for: colorScheme)).setFill()
        path.fill()
        NSColor(MangaInkPalette.divider(for: colorScheme)).setStroke()
        path.lineWidth = 1
        path.stroke()
    }

    override func drawKnob() {
        let knob = rect(for: .knob)
        let thumb = knob.insetBy(dx: max(1, (knob.width - 7) / 2), dy: 2)
        guard thumb.width > 0, thumb.height > 0 else { return }
        let path = NSBezierPath(roundedRect: thumb, xRadius: 3, yRadius: 3)
        NSColor(MangaInkPalette.secondaryInk(for: colorScheme)).setFill()
        path.fill()
    }
}

// MARK: - SettingPageHeader

struct SettingPageHeader<Accessory: View>: View {
    // MARK: Internal

    let page: SettingPage
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        let isMangaInk = appTheme == .mangaInk
        let animateIcon = animatesEntrance && !reduceMotion
        HStack(spacing: 14) {
            SettingIconTile(glyph: page.glyph, tint: page.tint, size: 48)
                .shadow(color: isMangaInk ? .clear : page.tint.color.opacity(0.35), radius: 9, y: 4)
                .scaleEffect(animateIcon && !isShown ? 0.6 : 1)
                .rotationEffect(.degrees(animateIcon && !isShown ? -16 : 0))
            VStack(alignment: .leading, spacing: 3) {
                Text(page.titleKey)
                    .font(.system(size: 21, weight: isMangaInk ? .heavy : .bold, design: .rounded))
                    .lineLimit(1)
                Text(page.subtitleKey)
                    .font(.system(size: 12))
                    .foregroundStyle(isMangaInk ? MangaInkPalette.secondaryInk(for: colorScheme) : Color.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 12)
            accessory()
        }
        .onAppear {
            guard animateIcon else { return }
            withAnimation(.spring(response: 0.45, dampingFraction: 0.58)) {
                isShown = true
            }
        }
    }

    // MARK: Private

    @State private var isShown = false
    @Environment(\.settingAnimatesEntrance) private var animatesEntrance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    @Default(.appTheme) private var appTheme
}

extension SettingPageHeader where Accessory == EmptyView {
    init(page: SettingPage) {
        self.init(page: page, accessory: { EmptyView() })
    }
}

// MARK: - SettingStatusChip

struct SettingStatusChip: View {
    // MARK: Internal

    let text: Text
    let tint: SettingTint

    var body: some View {
        let isMangaInk = appTheme == .mangaInk
        HStack(spacing: 6) {
            Circle()
                .fill(tint.color)
                .overlay {
                    if isMangaInk {
                        Circle().strokeBorder(MangaInkPalette.border(for: colorScheme), lineWidth: 1)
                    }
                }
                .frame(width: 7, height: 7)
            text
                .font(.system(
                    size: 11.5,
                    weight: isMangaInk ? .bold : .medium,
                    design: isMangaInk ? .rounded : .default
                ))
                .monospacedDigit()
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background {
            if isMangaInk {
                ZStack {
                    Capsule()
                        .fill(MangaInkPalette.hardShadow(for: colorScheme))
                        .offset(x: 2, y: 2)
                    Capsule()
                        .fill(MangaInkPalette.cardPaper(for: colorScheme))
                }
            } else {
                Capsule().fill(tint.color.opacity(0.13))
            }
        }
        .overlay {
            if isMangaInk {
                Capsule()
                    .strokeBorder(MangaInkPalette.border(for: colorScheme), lineWidth: 1.5)
                    .allowsHitTesting(false)
            }
        }
        .fixedSize()
    }

    // MARK: Private

    @Environment(\.colorScheme) private var colorScheme

    @Default(.appTheme) private var appTheme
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
    // MARK: Internal

    var title: LocalizedStringKey?
    var footer: LocalizedStringKey?
    var order = 0
    @ViewBuilder var content: () -> Content

    var body: some View {
        let isMangaInk = appTheme == .mangaInk
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title)
                    .font(.system(
                        size: 12,
                        weight: isMangaInk ? .bold : .semibold,
                        design: isMangaInk ? .rounded : .default
                    ))
                    .foregroundStyle(isMangaInk ? MangaInkPalette.secondaryInk(for: colorScheme) : Color.secondary)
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
                    .foregroundStyle(isMangaInk ? MangaInkPalette.secondaryInk(for: colorScheme) : Color.secondary)
                    .padding(.horizontal, 6)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(SettingEntrance(order: order))
    }

    // MARK: Private

    @Environment(\.colorScheme) private var colorScheme

    @Default(.appTheme) private var appTheme
}

// MARK: - SettingEntrance

/// Staggers cards on initial window presentation. Navigation shows content immediately.
struct SettingEntrance: ViewModifier {
    // MARK: Internal

    let order: Int

    func body(content: Content) -> some View {
        if animatesEntrance, !reduceMotion {
            content
                .opacity(isShown ? 1 : 0)
                .offset(y: isShown ? 0 : 14)
                .onAppear {
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.84).delay(Double(order) * 0.05)) {
                        isShown = true
                    }
                }
        } else {
            content
        }
    }

    // MARK: Private

    @State private var isShown = false
    @Environment(\.settingAnimatesEntrance) private var animatesEntrance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
}

// MARK: - SettingDivider

struct SettingDivider: View {
    // MARK: Internal

    var body: some View {
        if appTheme == .mangaInk {
            Rectangle()
                .fill(MangaInkPalette.divider(for: colorScheme))
                .frame(height: 1)
                .padding(.leading, 56)
        } else {
            Divider()
                .opacity(0.7)
                .padding(.leading, 56)
        }
    }

    // MARK: Private

    @Environment(\.colorScheme) private var colorScheme

    @Default(.appTheme) private var appTheme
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
        .background(
            appTheme == .mangaInk
                ? (isHovered && isEnabled ? MangaInkPalette.rowHover(for: colorScheme) : Color.clear)
                : Color.primary.opacity(isHovered && isEnabled ? 0.035 : 0)
        )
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
    @Environment(\.colorScheme) private var colorScheme

    @Default(.appTheme) private var appTheme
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
        let highlightColor = appTheme == .mangaInk ? MangaInkPalette.accent(for: colorScheme) : Color.accentColor
        content
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(highlightColor.opacity(0.1))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(highlightColor, lineWidth: appTheme == .mangaInk ? 2 : 1.5)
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
    @Environment(\.colorScheme) private var colorScheme

    @Default(.appTheme) private var appTheme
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
        let isMangaInk = appTheme == .mangaInk
        Button(action: action) {
            VStack(spacing: 5) {
                preview()
                    .frame(width: 62, height: 40)
                    .clipShape(shape)
                    .background {
                        if isMangaInk {
                            shape
                                .fill(
                                    isSelected
                                        ? MangaInkPalette.accent(for: colorScheme)
                                        : MangaInkPalette.hardShadow(for: colorScheme).opacity(isHovered ? 0.9 : 0.45)
                                )
                                .offset(x: isSelected ? 3 : 2, y: isSelected ? 3 : 2)
                        }
                    }
                    .overlay {
                        shape.strokeBorder(
                            isMangaInk
                                ? (isSelected
                                    ? MangaInkPalette.ink(for: colorScheme)
                                    : MangaInkPalette.border(for: colorScheme).opacity(0.65))
                                : (isSelected ? Color.accentColor : Color.primary.opacity(0.14)),
                            lineWidth: isMangaInk ? (isSelected ? 2 : 1.5) : (isSelected ? 2 : 1)
                        )
                    }
                if let title {
                    title
                        .font(.system(
                            size: 10.5,
                            weight: isSelected ? (isMangaInk ? .bold : .semibold) : (isMangaInk ? .medium : .regular),
                            design: isMangaInk ? .rounded : .default
                        ))
                        .foregroundStyle(
                            isSelected
                                ? (isMangaInk ? MangaInkPalette.ink(for: colorScheme) : Color.primary)
                                : (isMangaInk ? MangaInkPalette.secondaryInk(for: colorScheme) : Color.secondary)
                        )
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
    @Environment(\.colorScheme) private var colorScheme

    @Default(.appTheme) private var appTheme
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
        let isMangaInk = appTheme == .mangaInk
        HStack(spacing: 3) {
            ForEach(segments) { segment in
                segmentButton(segment)
            }
        }
        .padding(3)
        .background {
            if isMangaInk {
                ZStack {
                    Capsule()
                        .fill(MangaInkPalette.hardShadow(for: colorScheme))
                        .offset(x: 2.5, y: 2.5)
                    Capsule()
                        .fill(MangaInkPalette.tone(for: colorScheme))
                }
            } else {
                Capsule().fill(Color.primary.opacity(0.065))
            }
        }
        .overlay {
            if isMangaInk {
                Capsule()
                    .strokeBorder(MangaInkPalette.border(for: colorScheme), lineWidth: 1.5)
                    .allowsHitTesting(false)
            }
        }
        // Only the bar animates. Animating the content it switches, with native views inside,
        // can loop AppKit's constraint passes until the window throws.
        .animation(SettingMotion.spring, value: selection)
        .fixedSize(horizontal: !fillsWidth, vertical: true)
    }

    // MARK: Private

    @Environment(\.colorScheme) private var colorScheme

    @Default(.appTheme) private var appTheme

    private func segmentButton(_ segment: SettingSegment<Value>) -> some View {
        let isSelected = segment.value == selection
        let isMangaInk = appTheme == .mangaInk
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
            .font(.system(size: 12, weight: isMangaInk ? .bold : .semibold, design: isMangaInk ? .rounded : .default))
            .foregroundStyle(
                isSelected
                    ? (isMangaInk ? MangaInkPalette.invertedInk(for: colorScheme) : Color.white)
                    : (isMangaInk ? MangaInkPalette.ink(for: colorScheme).opacity(0.78) : Color.primary.opacity(0.72))
            )
            .padding(.horizontal, fillsWidth ? 6 : 13)
            .padding(.vertical, 6)
            .frame(maxWidth: fillsWidth ? .infinity : nil)
            // No matched geometry here: sharing a frame between segments, next to native views,
            // sends AppKit into an endless constraint pass loop on macOS 15.
            .background {
                if isMangaInk {
                    ZStack {
                        Capsule()
                            .fill(MangaInkPalette.accent(for: colorScheme))
                            .offset(x: 2, y: 2)
                        Capsule()
                            .fill(MangaInkPalette.ink(for: colorScheme))
                    }
                    .scaleEffect(isSelected ? 1 : 0.6)
                    .opacity(isSelected ? 1 : 0)
                } else {
                    Capsule()
                        .fill(segment.tint.gradient)
                        .shadow(color: segment.tint.color.opacity(0.35), radius: 4, y: 2)
                        .scaleEffect(isSelected ? 1 : 0.6)
                        .opacity(isSelected ? 1 : 0)
                }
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
        let isMangaInk = appTheme == .mangaInk
        HStack(spacing: 6) {
            Image(systemSymbol: .magnifyingglass)
                .font(.system(size: 11, weight: isMangaInk ? .bold : .semibold))
                .foregroundStyle(
                    isFocused
                        ? (isMangaInk ? MangaInkPalette.accent(for: colorScheme) : Color.accentColor)
                        : (isMangaInk ? MangaInkPalette.secondaryInk(for: colorScheme) : Color.secondary)
                )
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
            let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
            if isMangaInk {
                ZStack {
                    shape
                        .fill(isFocused ? MangaInkPalette.accent(for: colorScheme) : MangaInkPalette
                            .hardShadow(for: colorScheme))
                        .offset(x: 2, y: 2)
                    shape
                        .fill(MangaInkPalette.cardPaper(for: colorScheme))
                }
            } else {
                shape
                    .fill(Color.primary.opacity(0.06))
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    isMangaInk
                        ?
                        (isFocused ? MangaInkPalette.accent(for: colorScheme) : MangaInkPalette
                            .border(for: colorScheme))
                        : Color.accentColor.opacity(isFocused ? 0.75 : 0),
                    lineWidth: isMangaInk ? 1.5 : 1.5
                )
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
    @Environment(\.colorScheme) private var colorScheme

    @Default(.appTheme) private var appTheme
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

// MARK: - SettingButtonSize

/// Button sizes from docs/design-docs/ui-standard.md §4 (desktop): S 24, M 28, L 36.
enum SettingButtonSize {
    case small, medium, large

    // MARK: Internal

    var height: CGFloat { self == .small ? 24 : self == .medium ? 28 : 36 }
    var horizontalPadding: CGFloat { self == .small ? 10 : self == .medium ? 14 : 16 }
    var fontSize: CGFloat { self == .small ? 12 : 13 }
    var symbolSize: CGFloat { self == .small ? 12 : self == .medium ? 13 : 14 }
    var spacing: CGFloat { self == .small ? 4 : self == .medium ? 6 : 7 }
}

// MARK: - SettingActionPillLabel

/// Capsule label matching YMtranslate's settings design language (used by both Button and Menu).
/// Sizes and the capsule shape are the same in both themes (ui-standard §1); Manga Ink only changes
/// colors, the ink outline and the hard shadow.
struct SettingActionPillLabel: View {
    // MARK: Internal

    let title: Text
    var symbol: SFSymbol?
    var trailingSymbol: SFSymbol?
    var role: SettingActionButtonRole = .secondary
    var isCompact = false
    var isLoading = false

    var body: some View {
        let isMangaInk = appTheme == .mangaInk
        let size: SettingButtonSize = isCompact ? .small : .medium
        HStack(spacing: size.spacing) {
            if isLoading {
                ProgressView()
                    .controlSize(.mini)
                    .scaleEffect(0.8)
            } else if let symbol {
                Image(systemSymbol: symbol)
                    .font(.system(size: size.symbolSize, weight: isMangaInk ? .bold : .semibold))
            }
            title
                .font(.system(
                    size: size.fontSize,
                    weight: isMangaInk ? .bold : fontWeight,
                    design: isMangaInk ? .rounded : .default
                ))
                .lineLimit(1)
            if let trailingSymbol {
                Image(systemSymbol: trailingSymbol)
                    .font(.system(size: 9, weight: .semibold))
                    .opacity(0.75)
            }
        }
        .foregroundStyle(isMangaInk ? mangaForegroundColor : foregroundColor)
        .padding(.horizontal, size.horizontalPadding)
        .frame(minWidth: size.height * 2, minHeight: size.height, maxHeight: size.height)
        .background {
            if isMangaInk {
                mangaBackgroundView(shape: Capsule())
            } else {
                backgroundView
            }
        }
        .overlay {
            if isMangaInk {
                Capsule()
                    .strokeBorder(mangaBorderColor, lineWidth: 1.5)
                    .allowsHitTesting(false)
            } else if let borderColor {
                Capsule()
                    .strokeBorder(borderColor, lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .contentShape(Capsule())
        .opacity(isEnabled ? 1 : 0.45)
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

    @Default(.appTheme) private var appTheme

    private var mangaForegroundColor: Color {
        switch role {
        case .primary:
            MangaInkPalette.invertedInk(for: colorScheme)
        case .tinted:
            MangaInkPalette.accent(for: colorScheme)
        case .secondary:
            MangaInkPalette.ink(for: colorScheme)
        case .destructive:
            isHovered && isEnabled
                ? MangaInkPalette.invertedInk(for: colorScheme)
                : MangaInkPalette.accent(for: colorScheme)
        }
    }

    private var mangaBorderColor: Color {
        switch role {
        case .destructive:
            isHovered && isEnabled
                ? MangaInkPalette.border(for: colorScheme)
                : MangaInkPalette.accent(for: colorScheme)
        default:
            MangaInkPalette.border(for: colorScheme)
        }
    }

    private var fontWeight: Font.Weight {
        switch role {
        case .primary:
            .semibold
        default:
            .medium
        }
    }

    /// ui-standard §2: system blue accent, system red for destructive actions, solid fills only.
    private var accent: Color { Color(nsColor: .systemBlue) }
    private var danger: Color { Color(nsColor: .systemRed) }

    private var foregroundColor: Color {
        switch role {
        case .primary:
            .white
        case .tinted:
            accent
        case .secondary:
            .primary.opacity(0.88)
        case .destructive:
            danger
        }
    }

    /// Only the secondary variant is outlined (ui-standard §4.2).
    private var borderColor: Color? {
        switch role {
        case .secondary:
            Color.primary.opacity(isHovered && isEnabled ? 0.18 : 0.12)
        default:
            nil
        }
    }

    @ViewBuilder private var backgroundView: some View {
        switch role {
        case .primary:
            Capsule()
                .fill(accent)
                .brightness(isHovered && isEnabled ? 0.04 : 0)
        case .tinted:
            Capsule()
                .fill(accent.opacity(isHovered && isEnabled ? 0.18 : 0.12))
        case .secondary:
            Capsule()
                .fill(
                    colorScheme == .dark
                        ? Color.white.opacity(isHovered && isEnabled ? 0.12 : 0.08)
                        : Color.white
                )
                .overlay(Capsule()
                    .fill(Color.black.opacity(colorScheme == .light && isHovered && isEnabled ? 0.04 : 0)))
        case .destructive:
            Capsule()
                .fill(danger.opacity(isHovered && isEnabled ? 0.18 : 0.12))
        }
    }

    @ViewBuilder
    private func mangaBackgroundView(shape: Capsule) -> some View {
        let shadowOffset: CGFloat = isHovered && isEnabled ? 3 : 2
        switch role {
        case .primary:
            ZStack {
                shape
                    .fill(MangaInkPalette.accent(for: colorScheme))
                    .offset(x: shadowOffset, y: shadowOffset)
                shape
                    .fill(MangaInkPalette.ink(for: colorScheme))
            }
        case .tinted:
            ZStack {
                shape
                    .fill(MangaInkPalette.accent(for: colorScheme))
                    .offset(x: shadowOffset, y: shadowOffset)
                shape
                    .fill(MangaInkPalette.cardPaper(for: colorScheme))
                shape
                    .fill(MangaInkPalette.accent(for: colorScheme).opacity(isHovered && isEnabled ? 0.16 : 0.08))
            }
        case .secondary:
            ZStack {
                shape
                    .fill(MangaInkPalette.hardShadow(for: colorScheme))
                    .offset(x: shadowOffset, y: shadowOffset)
                shape
                    .fill(
                        isHovered && isEnabled
                            ? MangaInkPalette.tone(for: colorScheme)
                            : MangaInkPalette.cardPaper(for: colorScheme)
                    )
            }
        case .destructive:
            ZStack {
                shape
                    .fill(MangaInkPalette.accent(for: colorScheme))
                    .offset(x: shadowOffset, y: shadowOffset)
                shape
                    .fill(
                        isHovered && isEnabled
                            ? MangaInkPalette.accent(for: colorScheme)
                            : MangaInkPalette.cardPaper(for: colorScheme)
                    )
            }
        }
    }
}

// MARK: - SettingActionButton

/// Styled settings capsule button with press bounce and hover feedback.
struct SettingActionButton: View {
    // MARK: Lifecycle

    /// `help`: the full description shown on hover, when the label is the short verb (ui-standard
    /// §4.4: two to four characters on the button, the rest in the tooltip).
    init(
        _ titleKey: LocalizedStringKey,
        help: LocalizedStringKey? = nil,
        symbol: SFSymbol? = nil,
        role: SettingActionButtonRole = .secondary,
        isCompact: Bool = false,
        isLoading: Bool = false,
        action: @escaping () -> ()
    ) {
        self.title = Text(titleKey)
        self.help = help
        self.symbol = symbol
        self.role = role
        self.isCompact = isCompact
        self.isLoading = isLoading
        self.action = action
    }

    init(
        title: Text,
        help: LocalizedStringKey? = nil,
        symbol: SFSymbol? = nil,
        role: SettingActionButtonRole = .secondary,
        isCompact: Bool = false,
        isLoading: Bool = false,
        action: @escaping () -> ()
    ) {
        self.title = title
        self.help = help
        self.symbol = symbol
        self.role = role
        self.isCompact = isCompact
        self.isLoading = isLoading
        self.action = action
    }

    // MARK: Internal

    let title: Text
    var help: LocalizedStringKey?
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
        .help(help.map { Text($0) } ?? Text(verbatim: ""))
    }
}

// MARK: - SettingIconButton

/// Icon-only button (ui-standard §4.1): a circle of the button height, transparent until hovered,
/// always with a tooltip and an accessibility label.
struct SettingIconButton: View {
    // MARK: Lifecycle

    init(
        _ symbol: SFSymbol,
        help: LocalizedStringKey,
        size: SettingButtonSize = .small,
        isDestructive: Bool = false,
        action: @escaping () -> ()
    ) {
        self.symbol = symbol
        self.help = help
        self.size = size
        self.isDestructive = isDestructive
        self.action = action
    }

    // MARK: Internal

    let symbol: SFSymbol
    let help: LocalizedStringKey
    var size: SettingButtonSize = .small
    var isDestructive = false
    let action: () -> ()

    var body: some View {
        Button(action: action) {
            Image(systemSymbol: symbol)
                .font(.system(size: size.symbolSize, weight: .medium))
                .foregroundStyle(foreground)
                .frame(width: size.height, height: size.height)
                .background(Circle().fill(Color.primary.opacity(isHovered && isEnabled ? 0.08 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(SettingPressButtonStyle())
        .opacity(isEnabled ? 1 : 0.45)
        .help(Text(help))
        .accessibilityLabel(Text(help))
        .onHover { hovering in
            withAnimation(SettingMotion.hover) { isHovered = hovering }
        }
    }

    // MARK: Private

    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled

    private var foreground: Color {
        if isDestructive, isHovered { return Color(nsColor: .systemRed) }
        return isHovered && isEnabled ? .primary : .secondary
    }
}

// MARK: - SettingFocusKey

private struct SettingFocusKey: EnvironmentKey {
    static let defaultValue: SettingGlyph? = nil
}

// MARK: - SettingAnimatesEntranceKey

private struct SettingAnimatesEntranceKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    /// Row to scroll to and highlight, set after picking a search result.
    var settingFocus: SettingGlyph? {
        get { self[SettingFocusKey.self] }
        set { self[SettingFocusKey.self] = newValue }
    }

    var settingAnimatesEntrance: Bool {
        get { self[SettingAnimatesEntranceKey.self] }
        set { self[SettingAnimatesEntranceKey.self] = newValue }
    }
}
