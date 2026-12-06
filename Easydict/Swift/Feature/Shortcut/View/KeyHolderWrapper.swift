//
//  KeyHolderWrapper.swift
//  Easydict
//
//  Created by Sharker on 2024/1/2.
//  Copyright © 2024 izual. All rights reserved.
//

import AppKit
import Defaults
import KeyHolder
import Magnet
import SwiftUI

// MARK: - KeyHolderWrapper

struct KeyHolderWrapper: NSViewRepresentable {
    // MARK: Lifecycle

    init(
        shortcutType: ShortcutAction,
        confictAlterMessage: Binding<ShortcutConfictAlertMessage>,
        onResult: @escaping (ShortcutRecordResult) -> () = { _ in }
    ) {
        self.type = shortcutType
        _confictAlterMessage = confictAlterMessage
        self.onResult = onResult
    }

    // MARK: Internal

    @Binding var confictAlterMessage: ShortcutConfictAlertMessage

    static func dismantleNSView(_ nsView: KeycapRecordView, coordinator _: Coordinator) {
        // A view removed mid-recording may never be asked to resign.
        if nsView.isRecording {
            MyConfiguration.shared.isRecordingSelectTextShortcutKey = false
        }
    }

    func makeCoordinator() -> Coordinator {
        .init(shortcutType: type, confictAlterMessage: $confictAlterMessage)
    }

    func makeNSView(context: Context) -> KeycapRecordView {
        let recordView = KeycapRecordView(frame: CGRect.zero)
        recordView.delegate = context.coordinator
        context.coordinator.onResult = onResult

        context.coordinator.restoreKeyCombo(recordView)
        return recordView
    }

    func updateNSView(_: KeycapRecordView, context: Context) {
        context.coordinator.onResult = onResult
    }

    // MARK: Private

    private let onResult: (ShortcutRecordResult) -> ()

    private var type: ShortcutAction
}

// MARK: KeyHolderWrapper.Coordinator

extension KeyHolderWrapper {
    class Coordinator: NSObject, RecordViewDelegate {
        // MARK: Lifecycle

        init(
            shortcutType: ShortcutAction, confictAlterMessage: Binding<ShortcutConfictAlertMessage>
        ) {
            self.action = shortcutType
            _confictAlterMessage = confictAlterMessage
        }

        // MARK: Internal

        @Binding var confictAlterMessage: ShortcutConfictAlertMessage

        var onResult: (ShortcutRecordResult) -> () = { _ in }

        func recordViewShouldBeginRecording(_: KeyHolder.RecordView) -> Bool {
            MyConfiguration.shared.isRecordingSelectTextShortcutKey = true
            return true
        }

        func recordView(_: KeyHolder.RecordView, canRecordKeyCombo _: Magnet.KeyCombo) -> Bool {
            true
        }

        func recordViewDidEndRecording(_: RecordView) {
            MyConfiguration.shared.isRecordingSelectTextShortcutKey = false
        }

        func recordView(_ recordView: RecordView, didChangeKeyCombo keyCombo: KeyCombo?) {
            if let key = keyCombo {
                // shortcut validate confict
                if ShortcutManager.validateShortcut(key, excluding: action) {
                    let title =
                        String(
                            localized:
                            "shortcut_confict_title \(key.keyEquivalentModifierMaskString + key.characters)"
                        )
                    let message =
                        String(
                            localized:
                            "shortcut_confict_message \(ShortcutManager.shared.confictShortcutTitle)"
                        )
                    confictAlterMessage = ShortcutConfictAlertMessage(
                        title: title,
                        message: message
                    )
                    isResolvingConflict = true
                    recordView.clear()
                    isResolvingConflict = false
                    HotKeyCenter.shared.unregisterHotKey(with: action.rawValue)
                    report(.conflict, on: recordView)
                    return
                }
            } else {
                // clear shortcut
                ShortcutManager.shared.updateMenu(action)
            }
            storeKeyCombo(with: keyCombo)
            ShortcutManager.shared.bindingGlobalShortcutAction(keyCombo: keyCombo, action: action)
            if !isResolvingConflict {
                report(keyCombo == nil ? .cleared : .recorded, on: recordView)
            }
        }

        /// Restore the key combo for the given record view based on the shortcut type.
        func restoreKeyCombo(_ recordView: RecordView) {
            let keyCombo = getKeyCombo()
            recordView.keyCombo = keyCombo
            ShortcutManager.shared.bindingGlobalShortcutAction(keyCombo: keyCombo, action: action)
        }

        /// Store the key combo for the shortcut type.
        func storeKeyCombo(with keyCombo: KeyCombo?) {
            setKeyCombo(keyCombo)
        }

        // MARK: Private

        private var action: ShortcutAction
        private var isResolvingConflict = false

        /// Mapping from ShortcutType to corresponding Defaults.Key
        private var shortcutTypeToDefaultsKey: [ShortcutAction: DefaultsKeyWrapper] {
            [
                .inputTranslate: DefaultsKeyWrapper(.inputShortcut),
                .snipTranslate: DefaultsKeyWrapper(.snipShortcut),
                .mangaTranslation: DefaultsKeyWrapper(.mangaTranslationShortcut),
                .selectTranslate: DefaultsKeyWrapper(.selectionShortcut),
                .toggleAutoSelectText: DefaultsKeyWrapper(.toggleAutoSelectTextShortcut),
                .silentScreenshotOCR: DefaultsKeyWrapper(.silentScreenshotOCRShortcut),
                .showMiniWindow: DefaultsKeyWrapper(.showMiniWindowShortcut),
                .pasteboardTranslate: DefaultsKeyWrapper(.pasteboardTranslateShortcut),
                .translateAndReplace: DefaultsKeyWrapper(.translateAndReplaceShortcut),
                .polishAndReplace: DefaultsKeyWrapper(.polishAndReplaceShortcut),
                .screenshotOCR: DefaultsKeyWrapper(.screenshotOCRShortcut),
                .pasteboardOCR: DefaultsKeyWrapper(.pasteboardOCRShortcut),
                .showOCRWindow: DefaultsKeyWrapper(.showOCRWindowShortcut),
                .clearInput: DefaultsKeyWrapper(.clearInputShortcut),
                .clearAll: DefaultsKeyWrapper(.clearAllShortcut),
                .copy: DefaultsKeyWrapper(.copyShortcut),
                .copyFirstResult: DefaultsKeyWrapper(.copyFirstResultShortcut),
                .focus: DefaultsKeyWrapper(.focusShortcut),
                .play: DefaultsKeyWrapper(.playShortcut),
                .retry: DefaultsKeyWrapper(.retryShortcut),
                .toggle: DefaultsKeyWrapper(.toggleShortcut),
                .pin: DefaultsKeyWrapper(.pinShortcut),
                .hide: DefaultsKeyWrapper(.hideShortcut),
                .increaseFontSize: DefaultsKeyWrapper(.increaseFontSize),
                .decreaseFontSize: DefaultsKeyWrapper(.decreaseFontSize),
                .google: DefaultsKeyWrapper(.googleShortcut),
                .eudic: DefaultsKeyWrapper(.eudicShortcut),
                .appleDic: DefaultsKeyWrapper(.appleDictionaryShortcut),
            ]
        }

        // MARK: - Private Helper Methods

        private func report(_ result: ShortcutRecordResult, on recordView: RecordView) {
            (recordView as? KeycapRecordView)?.flash(result)
            onResult(result)
        }

        /// Get the current key combo for the shortcut type.
        private func getKeyCombo() -> KeyCombo? {
            guard let defaultsKey = shortcutTypeToDefaultsKey[action] else { return nil }
            return defaultsKey.getValue()
        }

        /// Set the key combo for the shortcut type.
        private func setKeyCombo(_ keyCombo: KeyCombo?) {
            guard let defaultsKey = shortcutTypeToDefaultsKey[action] else { return }
            defaultsKey.setValue(keyCombo)
        }
    }
}

// MARK: - DefaultsKeyWrapper

/// A wrapper to handle type-erased access to Defaults.Key<KeyCombo?>
private struct DefaultsKeyWrapper {
    // MARK: Lifecycle

    init(_ key: Defaults.Key<KeyCombo?>) {
        self.getter = { Defaults[key] }
        self.setter = { Defaults[key] = $0 }
    }

    // MARK: Internal

    func getValue() -> KeyCombo? {
        getter()
    }

    func setValue(_ value: KeyCombo?) {
        setter(value)
    }

    // MARK: Private

    private let getter: () -> KeyCombo?
    private let setter: (KeyCombo?) -> ()
}
