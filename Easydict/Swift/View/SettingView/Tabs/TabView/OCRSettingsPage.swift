//
//  OCRSettingsPage.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import Defaults
import SFSafeSymbols
import SwiftUI

// MARK: - OCRSettingsPage

/// Screenshot text recognition. The recognition service itself is chosen in Services.
struct OCRSettingsPage: View {
    // MARK: Internal

    let openServices: () -> ()

    var body: some View {
        SettingPageScaffold(page: .ocr) {
            SettingEnabledCountChip(
                switches: [
                    enableYoudaoOCR, enableOCRTextNormalization, showOCRMenuItems, isScreenshotTipLayerHidden,
                ],
                tint: .green
            )
        } content: {
            servicesLink
            SettingCard(title: "setting.ocr.card.recognition", order: 2) {
                SettingToggleRow(
                    glyph: .youdaoOCR,
                    tint: .red,
                    title: "setting.advance.enable_youdao_ocr",
                    subtitle: "setting.advance.enable_youdao_ocr_desc",
                    isOn: $enableYoudaoOCR
                )
                SettingDivider()
                SettingToggleRow(
                    glyph: .ocrNormalize,
                    tint: .green,
                    title: "setting.advance.enable_ocr_text_normalization",
                    subtitle: "setting.advance.enable_ocr_text_normalization_desc",
                    isOn: $enableOCRTextNormalization
                )
            }
            SettingCard(title: "setting.ocr.card.interface", order: 3) {
                SettingToggleRow(
                    glyph: .ocrMenu,
                    tint: .peach,
                    title: "setting.advance.show_ocr_menu_items",
                    subtitle: "setting.advance.show_ocr_menu_items_desc",
                    isOn: $showOCRMenuItems
                )
                SettingDivider()
                SettingRow(
                    glyph: .appearance,
                    tint: .pink,
                    title: "setting.ocr.screenshot_color",
                    subtitle: "setting.ocr.screenshot_color_desc"
                ) {
                    ColorPicker("setting.ocr.screenshot_color", selection: accentColor, supportsOpacity: false)
                        .labelsHidden()
                }
                SettingDivider()
                SettingToggleRow(
                    glyph: .tipLayer,
                    tint: .amber,
                    title: "setting.advance.hide_screenshot_tip_layer",
                    subtitle: "setting.advance.hide_screenshot_tip_layer_desc",
                    isOn: $isScreenshotTipLayerHidden
                )
            }
        }
    }

    // MARK: Private

    @Default(.enableYoudaoOCR) private var enableYoudaoOCR
    @Default(.enableOCRTextNormalization) private var enableOCRTextNormalization
    @Default(.showOCRMenuItems) private var showOCRMenuItems
    @Default(.isScreenshotTipLayerHidden) private var isScreenshotTipLayerHidden
    @Default(.screenshotAccentColor) private var screenshotAccentColor

    private var accentColor: Binding<Color> {
        Binding(
            get: { Color(nsColor: NSColor(screenshotHex: screenshotAccentColor) ?? .systemRed) },
            set: { screenshotAccentColor = NSColor($0).screenshotHex }
        )
    }

    private var servicesLink: some View {
        SettingCard(order: 1) {
            Button(action: openServices) {
                SettingRow(glyph: .textScan, tint: .blue, title: "setting.ocr.services_link") {
                    Image(systemSymbol: .chevronRight)
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(SettingPressButtonStyle())
        }
    }
}
