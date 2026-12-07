//
//  MainMenuCommand.swift
//  Easydict
//
//  Created by Sharker on 2024/2/4.
//  Copyright © 2024 izual. All rights reserved.
//

import SwiftUI

struct EasydictMainMenu: Commands {
    // MARK: Internal

    var body: some Commands {
        // Shortcuts
        MainMenuShortcutCommand()

        // No online help or feedback page; drop the default Help item.
        CommandGroup(replacing: .help) {}

        // Override About
        CommandGroup(replacing: .appInfo) {
            Button {
                HostWindowManager.shared.showAboutWindow()
            } label: {
                Text("menubar.about")
            }
            if AppUpdater.shared.isAvailable {
                Button {
                    AppUpdater.shared.checkForUpdates()
                } label: {
                    Text("update.check_now_menu")
                }
            }
        }
    }

    // MARK: Private

    @Environment(\.openWindow) private var openWindow
}
