//
//  DesignSystem.swift
//  YMtranslate iOS
//
//  Warm editorial palette (inspired by Claude) paired with native Apple HIG materials, typography,
//  spacing and critically-damped spring motion. No gradients or neon accents.
//

import SwiftUI
import UIKit

// MARK: - AppPalette

enum AppPalette {
    // MARK: Internal

    // MARK: Surfaces

    /// Warm alabaster paper in light mode; warm obsidian charcoal in dark mode.
    static let canvas = Color(uiColor: canvasUI)
    static let canvasUI = adaptive(light: 0xFAF9F5, dark: 0x191917)

    /// Elevated card and grouped row surface.
    static let surface = Color(uiColor: surfaceUI)
    static let surfaceUI = adaptive(light: 0xFFFFFF, dark: 0x242320)

    /// Recessed control fill (address pill, icon badges, subtle chips).
    static let surfaceSecondary = Color(uiColor: adaptive(light: 0xF0EEE6, dark: 0x2E2D29))

    /// Subtle pressed state fill.
    static let surfacePressed = Color(uiColor: adaptive(light: 0xE6E2D8, dark: 0x3A3833))

    /// Translucent tint for the docked bottom chrome.
    static let chromeTint = Color(uiColor: adaptive(light: 0xFAF9F5, dark: 0x1E1D1A))

    // MARK: Ink & Hairlines

    static let textPrimary = Color(uiColor: adaptive(light: 0x141413, dark: 0xF4F3EE))
    static let textSecondary = Color(uiColor: adaptive(light: 0x5E5C56, dark: 0xA8A59D))
    static let textTertiary = Color(uiColor: adaptive(light: 0x8D8A81, dark: 0x76736B))

    static let separator = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.96, green: 0.95, blue: 0.93, alpha: 0.11)
            : UIColor(red: 0.08, green: 0.08, blue: 0.07, alpha: 0.09)
    })

    // MARK: Signature Accent (Claude Terracotta)

    /// Solid warm terracotta accent — never a gradient.
    static let accent = Color(uiColor: adaptive(light: 0xC96442, dark: 0xD97757))
    static let accentSoft = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.851, green: 0.467, blue: 0.341, alpha: 0.18)
            : UIColor(red: 0.788, green: 0.392, blue: 0.259, alpha: 0.11)
    })

    // MARK: Semantic

    static let success = Color(uiColor: adaptive(light: 0x2E7D5B, dark: 0x4EA97F))
    static let warning = Color(uiColor: adaptive(light: 0xB56A14, dark: 0xE39B3E))
    static let destructive = Color(uiColor: adaptive(light: 0xC93B34, dark: 0xE35D56))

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
    var cornerRadius: CGFloat = 16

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
