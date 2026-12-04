//
//  AdvancedTabAnkiSection.swift
//  Easydict
//
//  Created by leexiaobu on 2026/7/9.
//  Copyright © 2026 izual. All rights reserved.
//

import Defaults
import SwiftUI

/// Presents the compact entry to Anki Connect settings.
struct AdvancedTabAnkiSection: View {
    // MARK: Internal

    var body: some View {
        SettingCard(order: 1) {
            SheetChevronRow {
                SettingRow(
                    glyph: .anki,
                    tint: enableAnkiConnect ? .green : .red,
                    title: "setting.advance.header.anki_connect",
                    isActive: enableAnkiConnect
                ) {
                    SettingStatusChip(
                        text: Text(enableAnkiConnect ? "setting.sheet.enabled" : "setting.sheet.disabled"),
                        tint: enableAnkiConnect ? .green : .slate
                    )
                }
            } content: {
                AnkiConnectSettingsView()
            }
        }
    }

    // MARK: Private

    @Default(.enableAnkiConnect) private var enableAnkiConnect
}
