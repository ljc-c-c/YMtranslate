//
//  AdvancedTab.swift
//  Easydict
//
//  Created by tisfeng on 2024/1/23.
//  Copyright © 2024 izual. All rights reserved.
//

import Defaults
import SwiftUI

// MARK: - AdvancedTab

/// Experimental features and the local HTTP server.
struct AdvancedTab: View {
    // MARK: Internal

    var body: some View {
        SettingPageScaffold(page: .advanced) {
            SettingCard(title: "setting.advanced.card.experimental", order: 1) {
                SettingToggleRow(
                    glyph: .beta,
                    tint: .blue,
                    title: "setting.advance.enable_beta_feature",
                    isOn: $enableBetaFeature
                )
            }
            SettingCard(title: "setting.advance.header.http_server", order: 2) {
                SettingToggleRow(
                    glyph: .httpServer,
                    tint: httpTint,
                    title: "setting.advance.enable_http_server",
                    isOn: $enableHTTPServer
                )
                SettingDivider()
                SettingRow(
                    glyph: .httpPort,
                    tint: httpTint,
                    title: "setting.advance.http_port",
                    subtitle: "setting.advance.http_port_desc"
                ) {
                    TextField(text: $httpPort, prompt: Text(verbatim: "8080")) {
                        Text("setting.advance.http_port")
                    }
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.center)
                    .frame(width: 90)
                    // Add onChange modifier to filter input
                    .onChange(of: httpPort) { newValue in
                        httpPort = newValue.filter { $0.isNumber }
                    }
                }
            }
        }
    }

    // MARK: Private

    @Default(.enableBetaFeature) private var enableBetaFeature
    @Default(.enableHTTPServer) private var enableHTTPServer
    @Default(.httpPort) private var httpPort

    /// Green while the server is enabled, red otherwise.
    private var httpTint: SettingTint {
        enableHTTPServer ? .green : .red
    }
}

#Preview {
    AdvancedTab()
}
