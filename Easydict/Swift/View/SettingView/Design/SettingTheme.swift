//
//  SettingTheme.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import AppKit
import SwiftUI

// MARK: - SettingTint

/// Palette of the settings window, drawn from the app icon.
enum SettingTint {
    case blue
    case purple
    case amber
    case peach
    case pink
    case teal
    case green
    case cocoa
    case slate
    case red
    case cyan
    case indigo

    // MARK: Internal

    var color: Color {
        Self.color(hex: stops.end)
    }

    /// The gradient stops, for drawing outside SwiftUI.
    var nsColors: (start: NSColor, end: NSColor) {
        (NSColor(Self.color(hex: stops.start)), NSColor(Self.color(hex: stops.end)))
    }

    var gradient: LinearGradient {
        LinearGradient(
            colors: [Self.color(hex: stops.start), Self.color(hex: stops.end)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    // MARK: Private

    private var stops: (start: UInt32, end: UInt32) {
        switch self {
        case .blue: (0x46B0FF, 0x0A74F0)
        case .purple: (0xA684FF, 0x6B3FE4)
        case .amber: (0xFFC64F, 0xEE9408)
        case .peach: (0xFFB47C, 0xEE7A36)
        case .pink: (0xFF95AE, 0xEA5681)
        case .teal: (0x45D6C4, 0x0E9F90)
        case .green: (0x66D67C, 0x25A346)
        case .cocoa: (0xB98970, 0x7A4A33)
        case .slate: (0x9DA7B8, 0x636D81)
        case .red: (0xFF857A, 0xE4433C)
        case .cyan: (0x55CCF4, 0x1492C8)
        case .indigo: (0x8791FF, 0x4B53DD)
        }
    }

    private static func color(hex: UInt32) -> Color {
        Color(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

// MARK: - SettingMotion

/// Shared timing so every control in the settings window moves the same way.
/// All animations are one-shot; nothing loops while the window is idle.
enum SettingMotion {
    static let spring = Animation.spring(response: 0.34, dampingFraction: 0.76)
    static let bounce = Animation.spring(response: 0.26, dampingFraction: 0.5)
    static let hover = Animation.easeOut(duration: 0.14)
}

// MARK: - SettingCardSurface

/// Rounded card background shared by every settings group.
struct SettingCardSurface: ViewModifier {
    // MARK: Internal

    var radius: CGFloat = 14

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .clipShape(shape)
            .background {
                shape
                    .fill(colorScheme == .dark ? Color.white.opacity(0.055) : Color.white)
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.2 : 0.05), radius: 5, y: 2)
            }
            .overlay {
                shape
                    .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }

    // MARK: Private

    @Environment(\.colorScheme) private var colorScheme
}

// MARK: - SettingPageBackground

/// Window colored page background with a soft wash of the page tint at the top.
struct SettingPageBackground: View {
    let tint: SettingTint

    var body: some View {
        ZStack(alignment: .top) {
            Color(nsColor: .windowBackgroundColor)
            LinearGradient(
                colors: [tint.color.opacity(0.12), .clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 200)
        }
        .ignoresSafeArea()
    }
}

// MARK: - SettingPressButtonStyle

/// Plain button that dips slightly while pressed.
struct SettingPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}
