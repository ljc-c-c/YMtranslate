//
//  AboutSettingsPage.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import AppKit
import SwiftUI

// MARK: - AboutSettingsPage

/// About page of the settings window. The standalone About window keeps `AboutTab`.
struct AboutSettingsPage: View {
    // MARK: Internal

    var body: some View {
        SettingPageScaffold(page: .about) {
            hero
                .modifier(SettingEntrance(order: 1))
            SettingCard(order: 2) {
                linkRow(
                    glyph: .pageFavorites,
                    tint: .amber,
                    title: "setting.about.github_link"
                ) {
                    open("https://github.com/tisfeng/Easydict")
                }
                SettingDivider()
                linkRow(
                    glyph: .pageAbout,
                    tint: .peach,
                    title: "setting.about.contributor_link"
                ) {
                    open("https://github.com/tisfeng/Easydict/graphs/contributors")
                }
                SettingDivider()
                linkRow(
                    glyph: .statement,
                    tint: .blue,
                    title: "setting.about.acknowledgements"
                ) {
                    HostWindowManager.shared.showAcknowWindow()
                }
            }
        }
    }

    // MARK: Private

    @State private var isWaving = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    }

    private var copyrightInfo: String {
        Bundle.main.localizedString(
            forKey: "NSHumanReadableCopyright",
            value: "Copyright © 2023-2025 tisfeng. All rights reserved.",
            table: "InfoPlist"
        )
    }

    private var hero: some View {
        VStack(spacing: 10) {
            Button(action: wave) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 128, height: 128)
                    .rotationEffect(.degrees(isWaving ? 11 : 0), anchor: .bottom)
            }
            .buttonStyle(SettingPressButtonStyle())
            .accessibilityLabel(Text(verbatim: Bundle.main.applicationName))
            .onAppear(perform: wave)

            Text(verbatim: Bundle.main.applicationName)
                .font(.system(size: 30, weight: .heavy, design: .rounded))
                .foregroundStyle(
                    LinearGradient(
                        colors: [SettingTint.blue.color, SettingTint.purple.color],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
            Text("setting.about.tagline")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
            SettingStatusChip(text: Text("current_version \(version)"), tint: .green)
            Text(verbatim: copyrightInfo)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26)
        .modifier(SettingCardSurface(radius: 18))
    }

    private func linkRow(
        glyph: SettingGlyph,
        tint: SettingTint,
        title: LocalizedStringKey,
        action: @escaping () -> ()
    )
        -> some View {
        Button(action: action) {
            SettingRow(glyph: glyph, tint: tint, title: title) {
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(SettingPressButtonStyle())
    }

    private func open(_ address: String) {
        guard let url = URL(string: address) else { return }
        NSWorkspace.shared.open(url)
    }

    /// One short wiggle of the mascot, on arrival and on click.
    private func wave() {
        guard !reduceMotion else { return }
        withAnimation(.spring(response: 0.18, dampingFraction: 0.5)) {
            isWaving = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.3)) {
                isWaving = false
            }
        }
    }
}

#Preview {
    AboutSettingsPage()
}
