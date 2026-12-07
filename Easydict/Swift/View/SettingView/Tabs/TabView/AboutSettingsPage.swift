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
                if updater.isAvailable {
                    Button {
                        updater.checkForUpdates()
                    } label: {
                        SettingRow(
                            glyph: .checkUpdate,
                            tint: .green,
                            title: "update.check_now",
                            subtitle: LocalizedStringKey("v\(version)")
                        ) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(SettingPressButtonStyle())
                    .disabled(!updater.canCheckForUpdates)
                    SettingDivider()
                    // Same switch as in General: checks once a day, asks before installing.
                    SettingToggleRow(
                        glyph: .autoUpdate,
                        tint: .blue,
                        title: "update.auto_check",
                        subtitle: "update.auto_check.subtitle",
                        isOn: Binding(
                            get: { updater.automaticallyChecksForUpdates },
                            set: { updater.automaticallyChecksForUpdates = $0 }
                        )
                    )
                    SettingDivider()
                }
                linkRow(
                    glyph: .statement,
                    tint: .blue,
                    title: "setting.about.acknowledgements"
                ) {
                    HostWindowManager.shared.showAcknowWindow()
                }
                SettingDivider()
                linkRow(
                    glyph: .pageAbout,
                    tint: .slate,
                    title: "setting.about.license"
                ) {
                    openLicense()
                }
            }
        }
    }

    // MARK: Private

    @ObservedObject private var updater = AppUpdater.shared
    @State private var isWaving = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    }

    private var copyrightInfo: String {
        Bundle.main.localizedString(
            forKey: "NSHumanReadableCopyright",
            value: "Copyright © 2023-2025 tisfeng · © 2026 YMtranslate contributors",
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
            // GPL-3.0 section 5(d): origin, license and the absence of warranty.
            Text("setting.about.license_notice")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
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

    /// Opens the bundled GPL-3.0 text in TextEdit.
    private func openLicense() {
        guard let url = Bundle.main.url(forResource: "LICENSE", withExtension: nil) else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        if let textEdit = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.TextEdit") {
            NSWorkspace.shared.open([url], withApplicationAt: textEdit, configuration: configuration)
        } else {
            NSWorkspace.shared.open(url)
        }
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
