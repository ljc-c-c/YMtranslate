//
//  DesignSystem.swift
//  YMtranslate iOS
//
//  Implements docs/design-docs/ui-standard.md for iOS: system blue accent on system grouped
//  surfaces (UIKit semantic colors, so light/dark and accessibility contrast come from the system),
//  fixed button sizes (S 36, M 44, L 50; text buttons are capsules, icon buttons circles) and the
//  standard radii. No gradients.
//

import SwiftUI
import UIKit

// MARK: - AppPalette

enum AppPalette {
    // MARK: Internal

    // MARK: Surfaces

    /// Page background (system grouped background).
    static let canvas = Color(uiColor: canvasUI)
    static let canvasUI = UIColor.systemGroupedBackground

    /// Cards and grouped rows.
    static let surface = Color(uiColor: surfaceUI)
    static let surfaceUI = UIColor.secondarySystemGroupedBackground

    /// Recessed control fill (address pill, icon badges, subtle chips).
    static let surfaceSecondary = Color(uiColor: .tertiarySystemFill)

    /// Pressed state fill.
    static let surfacePressed = Color(uiColor: .systemFill)

    /// Tint for the docked bottom chrome.
    static let chromeTint = Color(uiColor: .systemBackground)

    // MARK: Ink & Hairlines

    static let textPrimary = Color(uiColor: .label)
    static let textSecondary = Color(uiColor: .secondaryLabel)
    static let textTertiary = Color(uiColor: .tertiaryLabel)

    static let separator = Color(uiColor: .separator)

    // MARK: Accent (system blue)

    static let accent = Color(uiColor: .systemBlue)
    static let accentSoft = Color(uiColor: UIColor { traits in
        UIColor.systemBlue.resolvedColor(with: traits)
            .withAlphaComponent(traits.userInterfaceStyle == .dark ? 0.22 : 0.12)
    })

    // MARK: Semantic

    static let success = Color(uiColor: .systemGreen)
    static let warning = Color(uiColor: .systemOrange)
    static let destructive = Color(uiColor: .systemRed)

    // MARK: Muted Editorial Badge Tones (for Start Page site monograms)

    static let monogramTones: [Color] = [
        Color(uiColor: adaptive(light: 0xC96442, dark: 0xD97757)), // Terracotta
        Color(uiColor: adaptive(light: 0x4E6B7E, dark: 0x6F93AB)), // Warm Slate
        Color(uiColor: adaptive(light: 0x3E7458, dark: 0x5A9B78)), // Sage
        Color(uiColor: adaptive(light: 0x9C6B30, dark: 0xC78F4A)), // Ochre
        Color(uiColor: adaptive(light: 0x6E5D7A, dark: 0x9480A3)), // Muted Plum
        Color(uiColor: adaptive(light: 0x6B6F47, dark: 0x8F9463)), // Olive
    ]

    static func monogramTone(for seed: String) -> Color {
        var hash: UInt64 = 5381
        for byte in seed.utf8 {
            hash = ((hash << 5) &+ hash) &+ UInt64(byte)
        }
        return monogramTones[Int(hash % UInt64(monogramTones.count))]
    }

    // MARK: Private

    private static func adaptive(light: UInt32, dark: UInt32) -> UIColor {
        UIColor { traits in
            color(hex: traits.userInterfaceStyle == .dark ? dark : light)
        }
    }

    private static func color(hex: UInt32) -> UIColor {
        UIColor(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

// MARK: - AppMotion

/// Natural, critically-damped Apple HIG motion curves — no cartoonish bounce or harsh snapping.
enum AppMotion {
    static let press = Animation.snappy(duration: 0.18, extraBounce: 0)
    static let smooth = Animation.smooth(duration: 0.28)
    static let chrome = Animation.spring(response: 0.34, dampingFraction: 0.90)
    static let toast = Animation.spring(response: 0.36, dampingFraction: 0.88)
}

// MARK: - AppMetrics

/// Sizes from ui-standard §3–§5 (iOS column). Use these instead of literal numbers.
enum AppMetrics {
    enum Button {
        /// S: floating toolbars and accessories inside a field (keep 44 pt of tap room around it).
        static let small: CGFloat = 36
        /// M: every other tappable control (the HIG minimum tap target).
        static let medium: CGFloat = 44
        /// L: the one main action of a screen.
        static let large: CGFloat = 50
    }

    enum Radius {
        static let card: CGFloat = 16
        static let input: CGFloat = 10
        static let menu: CGFloat = 10

        /// Icon badges: 28% of the badge size.
        static func badge(_ size: CGFloat) -> CGFloat { (size * 0.28).rounded() }
    }

    enum Spacing {
        static let screen: CGFloat = 16
        static let section: CGFloat = 24
    }

    /// Icon badge sizes: list rows and cards.
    enum Badge {
        static let row: CGFloat = 28
        static let card: CGFloat = 36
    }
}

// MARK: - AppButtonStyle

/// Text buttons (ui-standard §4): capsule, fixed height, one of the standard variants.
struct AppButtonStyle: ButtonStyle {
    enum Variant { case primary, secondary, tinted, plain, destructive }

    var variant: Variant = .secondary
    var height: CGFloat = AppMetrics.Button.medium

    func makeBody(configuration: Configuration) -> some View {
        AppButtonBody(configuration: configuration, variant: variant, height: height)
    }
}

// MARK: - AppButtonBody

private struct AppButtonBody: View {
    // MARK: Internal

    let configuration: ButtonStyleConfiguration
    let variant: AppButtonStyle.Variant
    let height: CGFloat

    var body: some View {
        configuration.label
            .font(height >= AppMetrics.Button.large ? .body.weight(.semibold) : .callout.weight(.medium))
            .lineLimit(1)
            .foregroundStyle(foreground)
            .padding(.horizontal, height >= AppMetrics.Button.large ? 20 : 16)
            .frame(minWidth: height * 2, minHeight: height, maxHeight: height)
            .background(Capsule().fill(background))
            .overlay {
                if variant == .secondary { Capsule().strokeBorder(AppPalette.separator, lineWidth: 1) }
            }
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(isEnabled ? 1 : 0.45)
            .animation(AppMotion.press, value: configuration.isPressed)
    }

    // MARK: Private

    @Environment(\.isEnabled) private var isEnabled

    private var foreground: Color {
        switch variant {
        case .primary: .white
        case .secondary: AppPalette.textPrimary
        case .plain, .tinted: AppPalette.accent
        case .destructive: AppPalette.destructive
        }
    }

    private var background: Color {
        switch variant {
        case .primary: AppPalette.accent
        case .secondary: AppPalette.surface
        case .tinted: AppPalette.accentSoft
        case .plain: configuration.isPressed ? AppPalette.surfacePressed : .clear
        case .destructive: AppPalette.destructive.opacity(0.12)
        }
    }
}

// MARK: - AppIconButtonLabel

extension View {
    /// Lays out an icon-only button label (ui-standard §4.1): a circle of the given button size,
    /// whole circle tappable. Pair it with `TactileButtonStyle` and an accessibility label.
    func appIconButton(_ size: CGFloat = AppMetrics.Button.medium) -> some View {
        frame(width: size, height: size)
            .contentShape(Circle())
    }
}

// MARK: - TactileButtonStyle

/// Subtle Apple-grade press feedback for toolbar and action buttons.
struct TactileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .opacity(configuration.isPressed ? 0.70 : 1)
            .animation(AppMotion.press, value: configuration.isPressed)
    }
}

// MARK: - CardButtonStyle

/// Restrained tactile press for Start Page cards and list rows.
struct CardButtonStyle: ButtonStyle {
    var cornerRadius: CGFloat = AppMetrics.Radius.card

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(AppPalette.textPrimary.opacity(configuration.isPressed ? 0.04 : 0))
            )
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(AppMotion.press, value: configuration.isPressed)
    }
}

// MARK: - AppAppearanceModifier

/// Applies the user's light / dark / system setting consistently across the native SwiftUI views.
struct AppAppearanceModifier: ViewModifier {
    // MARK: Internal

    func body(content: Content) -> some View {
        content.preferredColorScheme(resolvedScheme)
    }

    // MARK: Private

    @AppStorage(PreferenceKey.appearance) private var appearance = "system"

    private var resolvedScheme: ColorScheme? {
        switch appearance {
        case "light": .light
        case "dark": .dark
        default: nil
        }
    }
}

extension View {
    func appAppearance() -> some View {
        modifier(AppAppearanceModifier())
    }
}
