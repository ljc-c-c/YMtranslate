//
//  KeyHolderRowView.swift
//  Easydict
//
//  Created by Sharker on 2024/2/6.
//  Copyright © 2024 izual. All rights reserved.
//

import SwiftUI

/// One action and its recorder. The icon turns gray while no shortcut is assigned.
struct KeyHolderRowView: View {
    // MARK: Lifecycle

    init(
        action: ShortcutAction,
        tint: SettingTint,
        confictAlterMessage: Binding<ShortcutConfictAlertMessage>,
        onChange: @escaping () -> ()
    ) {
        self.action = action
        self.tint = tint
        _confictAlterMessage = confictAlterMessage
        self.onChange = onChange
        _isAssigned = State(initialValue: action.hasAssignedShortcut)
    }

    // MARK: Internal

    var body: some View {
        let title = LocalizedStringKey(action.localizedStringKey())
        SettingRow(glyph: action.glyph, tint: tint, title: title, isActive: isAssigned) {
            KeyHolderWrapper(shortcutType: action, confictAlterMessage: $confictAlterMessage) { result in
                isAssigned = action.hasAssignedShortcut
                feedback?.show(result.feedbackKind, title: Text(title))
                onChange()
            }
            .id(action)
            .frame(width: 196, height: 32)
            .accessibilityElement()
            .accessibilityLabel(Text(title))
        }
    }

    // MARK: Private

    @Binding private var confictAlterMessage: ShortcutConfictAlertMessage
    @State private var isAssigned: Bool
    @Environment(\.settingFeedback) private var feedback

    private let action: ShortcutAction
    private let tint: SettingTint
    private let onChange: () -> ()
}
