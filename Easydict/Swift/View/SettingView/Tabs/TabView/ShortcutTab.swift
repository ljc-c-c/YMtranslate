//
//  ShortcutTab.swift
//  Easydict
//
//  Created by Sharker on 2024/1/21.
//  Copyright © 2024 izual. All rights reserved.
//

import AppKit
import SFSafeSymbols
import SwiftUI

// MARK: - ShortcutTab

/// Shortcuts split by purpose, so only the recorders of the visible tab exist.
struct ShortcutTab: View {
    // MARK: Lifecycle

    init(initialScope: ShortcutScope = .translate) {
        _scope = State(initialValue: initialScope)
    }

    // MARK: Internal

    var body: some View {
        let showAlter = Binding<Bool>(
            get: { !confictAlterMessage.message.isEmpty },
            set: { _ in }
        )

        SettingPageScaffold(page: .shortcut) {
            let total = ShortcutAction.allCases.count
            HStack(spacing: 8) {
                Button {
                    MouseRecognitionWindowManager.shared.show(from: NSApp.keyWindow)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemSymbol: .computermouse)
                            .font(.system(size: 11.5, weight: .semibold))
                        Text("setting.shortcut.bind_mouse")
                            .font(.system(size: 11.5, weight: .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(SettingTint.indigo.color)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(SettingTint.indigo.color.opacity(0.13)))
                    .overlay(
                        Capsule()
                            .strokeBorder(SettingTint.indigo.color.opacity(0.24), lineWidth: 0.8)
                    )
                }
                .buttonStyle(.plain)
                .fixedSize()

                SettingStatusChip(text: Text("setting.shortcut.summary \(assigned.count) \(total)"), tint: .indigo)
                    .contentTransition(.numericText())
                    .animation(SettingMotion.spring, value: assigned.count)
            }
        } content: {
            scopeBar
            ForEach(Array(scope.groups.enumerated()), id: \.element.id) { index, group in
                SettingCard(title: group.titleKey, order: index + 1) {
                    ForEach(group.actions) { action in
                        KeyHolderRowView(
                            action: action,
                            tint: group.tint,
                            confictAlterMessage: $confictAlterMessage,
                            onChange: refreshAssigned
                        )
                        if action != group.actions.last {
                            SettingDivider()
                        }
                    }
                }
                .id("\(scope.rawValue).\(group.id)")
            }
        }
        .keyHolderConfictAlter(showAlter, $confictAlterMessage)
        .onAppear(perform: refreshAssigned)
    }

    // MARK: Private

    @State private var scope: ShortcutScope
    @State private var assigned: Set<ShortcutAction> = []
    @State private var confictAlterMessage: ShortcutConfictAlertMessage = .init(title: "", message: "")

    private var scopeBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingSegmentedBar(
                segments: ShortcutScope.allCases.map { item in
                    let actions = item.groups.flatMap(\.actions)
                    return SettingSegment(
                        value: item,
                        title: Text(item.titleKey),
                        glyph: item.glyph,
                        tint: item.tint,
                        badge: "\(actions.filter(assigned.contains).count)/\(actions.count)"
                    )
                },
                selection: Binding(
                    get: { scope },
                    set: { newValue in
                        // End any recording before its row goes away.
                        NSApp.keyWindow?.makeFirstResponder(nil)
                        scope = newValue
                    }
                ),
                fillsWidth: true
            )
            HStack(spacing: 6) {
                Image(systemSymbol: .lightbulb)
                Text(scope.hintKey)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.system(size: 11.5))
            .foregroundStyle(.secondary)
            .padding(.leading, 6)
        }
        .modifier(SettingEntrance(order: 0))
    }

    private func refreshAssigned() {
        assigned = Set(ShortcutAction.allCases.filter(\.hasAssignedShortcut))
    }
}

#Preview {
    ShortcutTab()
}
