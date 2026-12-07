//
//  SettingTheme.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import AppKit
import Defaults
import SwiftUI

// MARK: - MangaInkPalette

/// Shared Manga Ink palette modeled after the browser manga reader toolbar
/// (warm manga paper, sumi ink borders, halftone screentone dots, hard offset shadows, vermilion accent).
enum MangaInkPalette {
    static func pageBackground(for scheme: ColorScheme) -> Color {
        scheme == .dark ? color(hex: 0x151412) : color(hex: 0xF4EFE2)
    }

    static func sidebarBackground(for scheme: ColorScheme) -> Color {
        scheme == .dark ? color(hex: 0x1B1A17) : color(hex: 0xECE5D5)
    }

    static func cardPaper(for scheme: ColorScheme) -> Color {
        scheme == .dark ? color(hex: 0x201F1C) : color(hex: 0xFFFDF6)
    }

    static func tone(for scheme: ColorScheme) -> Color {
        scheme == .dark ? color(hex: 0x2A2824) : color(hex: 0xEFE9D9)
    }

    static func ink(for scheme: ColorScheme) -> Color {
        scheme == .dark ? color(hex: 0xF0EAE0) : color(hex: 0x121212)
    }

    static func invertedInk(for scheme: ColorScheme) -> Color {
        scheme == .dark ? color(hex: 0x151412) : color(hex: 0xFFFDF6)
    }

    static func border(for scheme: ColorScheme) -> Color {
        scheme == .dark ? color(hex: 0xE5DEC9).opacity(0.78) : color(hex: 0x121212)
    }

    static func hardShadow(for scheme: ColorScheme) -> Color {
        scheme == .dark ? color(hex: 0x060606) : color(hex: 0x121212)
    }

    static func accent(for scheme: ColorScheme) -> Color {
        scheme == .dark ? color(hex: 0xFF5A36) : color(hex: 0xFF4A24)
    }

    static func manualAccent(for scheme: ColorScheme) -> Color {
        scheme == .dark ? color(hex: 0x5B8CFF) : color(hex: 0x2A63FF)
    }

    static func secondaryInk(for scheme: ColorScheme) -> Color {
        scheme == .dark ? color(hex: 0xA8A092) : color(hex: 0x544F45)
    }

    static func divider(for scheme: ColorScheme) -> Color {
        scheme == .dark ? color(hex: 0xF0EAE0).opacity(0.14) : color(hex: 0x121212).opacity(0.14)
    }

    static func rowHover(for scheme: ColorScheme) -> Color {
        scheme == .dark ? color(hex: 0xF0EAE0).opacity(0.06) : color(hex: 0x121212).opacity(0.045)
    }

    static func halftoneDot(for scheme: ColorScheme) -> Color {
        scheme == .dark ? color(hex: 0xF0EAE0).opacity(0.09) : color(hex: 0x121212).opacity(0.13)
    }

    static func color(hex: UInt32) -> Color {
        Color(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

// MARK: - MangaHalftoneCorner

/// Static manga screentone halftone dot pattern fading softly out from the top-right corner.
struct MangaHalftoneCorner: View {
    var dotColor: Color
    var spacing: CGFloat = 6
    var dotRadius: CGFloat = 1.05

    var body: some View {
        Canvas { context, size in
            let step = max(spacing, 3)
            let diameter = dotRadius * 2
            var y: CGFloat = step * 0.5
            while y < size.height {
                var x: CGFloat = step * 0.5
                while x < size.width {
                    let rect = CGRect(x: x - dotRadius, y: y - dotRadius, width: diameter, height: diameter)
                    context.fill(Path(ellipseIn: rect), with: .color(dotColor))
                    x += step
                }
                y += step
            }
        }
        .mask {
            RadialGradient(
                stops: [
                    .init(color: .black, location: 0.08),
                    .init(color: .black.opacity(0.45), location: 0.42),
                    .init(color: .clear, location: 0.78),
                ],
                center: .topTrailing,
                startRadius: 2,
                endRadius: 210
            )
        }
        .allowsHitTesting(false)
    }
}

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
        if appTheme == .mangaInk {
            content
                .clipShape(shape)
                .background {
                    ZStack {
                        shape
                            .fill(MangaInkPalette.hardShadow(for: colorScheme))
                            .offset(x: 4, y: 4)
                        // The halftone sits in an overlay so it never sizes the card: a fixed
                        // frame in the stack stretched small surfaces (icon tiles) to 130 x 74.
                        shape
                            .fill(MangaInkPalette.cardPaper(for: colorScheme))
                            .overlay(alignment: .topTrailing) {
                                MangaHalftoneCorner(
                                    dotColor: MangaInkPalette.halftoneDot(for: colorScheme).opacity(0.65),
                                    spacing: 6,
                                    dotRadius: 1.0
                                )
                                .frame(width: 130, height: 74)
                            }
                            .clipShape(shape)
                    }
                }
                .overlay {
                    shape
                        .strokeBorder(MangaInkPalette.border(for: colorScheme), lineWidth: 1.75)
                        .allowsHitTesting(false)
                }
        } else {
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
    }

    // MARK: Private

    @Environment(\.colorScheme) private var colorScheme

    @Default(.appTheme) private var appTheme
}

// MARK: - SettingPageBackground

/// Window colored page background with a soft wash of the page tint at the top.
struct SettingPageBackground: View {
    // MARK: Internal

    let tint: SettingTint

    var body: some View {
        if appTheme == .mangaInk {
            ZStack(alignment: .topTrailing) {
                MangaInkPalette.pageBackground(for: colorScheme)
                LinearGradient(
                    colors: [tint.color.opacity(colorScheme == .dark ? 0.1 : 0.065), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 180)
                MangaHalftoneCorner(
                    dotColor: MangaInkPalette.halftoneDot(for: colorScheme),
                    spacing: 7,
                    dotRadius: 1.15
                )
                .frame(width: 280, height: 200)
            }
            .ignoresSafeArea()
        } else {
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

    // MARK: Private

    @Environment(\.colorScheme) private var colorScheme

    @Default(.appTheme) private var appTheme
}

// MARK: - SettingPressButtonStyle

/// Plain button that dips slightly while pressed.
struct SettingPressButtonStyle: ButtonStyle {
    // MARK: Internal

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .offset(
                x: appTheme == .mangaInk && configuration.isPressed ? 1.5 : 0,
                y: appTheme == .mangaInk && configuration.isPressed ? 1.5 : 0
            )
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }

    // MARK: Private

    @Default(.appTheme) private var appTheme
}
