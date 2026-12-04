//
//  AdvancedTabItemView.swift
//  Easydict
//
//  Created by Jerry on 2024-05-06.
//  Copyright © 2024 izual. All rights reserved.
//

import SwiftUI

/// Icon, label and optional subtitle for toggles and pickers inside grouped forms.
struct AdvancedTabItemView: View {
    let tint: SettingTint
    let glyph: SettingGlyph
    let labelText: LocalizedStringKey
    var subtitleText: LocalizedStringKey?

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            SettingIconTile(glyph: glyph, tint: tint, size: 26)

            VStack(alignment: .leading, spacing: 4) {
                Text(labelText)
                if let subtitleText {
                    Text(subtitleText)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        // FIXME: It seems that Toggle does not align with the AdvancedTabItemView. We need to fix this.
        .alignmentGuide(.firstTextBaseline) { context in
            if subtitleText != nil {
                context[VerticalAlignment.center]
            } else {
                context[.firstTextBaseline]
            }
        }
    }
}
