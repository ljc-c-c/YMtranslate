//
//  PrivacyTab.swift
//  Easydict
//
//  Created by Kyle on 2023/10/30.
//  Copyright © 2023 izual. All rights reserved.
//

import Defaults
import SwiftUI

struct PrivacyTab: View {
    var body: some View {
        SettingPageScaffold(page: .privacy) {
            SettingCard(title: "privacy_statement", order: 1) {
                HStack(alignment: .top, spacing: 12) {
                    SettingIconTile(glyph: .statement, tint: .cyan)
                    Text("privacy_statement_content")
                        .font(.system(size: 12.5))
                        .lineSpacing(3)
                        .multilineTextAlignment(.leading)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(14)
                .modifier(SettingSearchAnchor(glyph: .statement))
            }
        }
    }
}

#Preview {
    PrivacyTab()
}
