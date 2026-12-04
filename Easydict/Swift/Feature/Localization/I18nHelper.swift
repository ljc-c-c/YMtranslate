//
//  I18nHelper.swift
//  Easydict
//
//  Created by choykarl on 2024/3/4.
//  Copyright © 2024 izual. All rights reserved.
//

import SwiftUI

// MARK: - I18nHelper

@objcMembers
@objc(EZI18nHelper)
class I18nHelper: NSObject {
    static let languagePreferenceChangedNotification = "LanguagePreferenceChangedNotification"
    static let shared: I18nHelper = {
        let helper = I18nHelper()
        helper.normalizeSavedLanguage()
        return helper
    }()

    var localizedBundle: Bundle {
        // zh-Hans.lproj, zh-Hant.lproj, en.lproj, en-CA.lproj
        guard let path = Bundle.main.path(forResource: localizeCode, ofType: "lproj"),
              let bundle = Bundle(path: path) else {
            return .main
        }
        return bundle
    }

    /// The chosen interface language: Simplified Chinese unless English was picked in settings.
    var localizeCode: String {
        if let code = UserDefaults.standard.string(forKey: languagePreferenceLocalKey),
           let type = LanguageState.LanguageType(rawValue: code),
           LanguageState.LanguageType.selectable.contains(type) {
            return code
        }
        return LanguageState.LanguageType.simplifiedChinese.rawValue
    }

    var languageType: LanguageState.LanguageType {
        LanguageState.LanguageType(rawValue: localizeCode) ?? .simplifiedChinese
    }

    var isSimplifiedChineseLocalize: Bool {
        localizeCode == LanguageState.LanguageType.simplifiedChinese.rawValue
    }

    /// Replaces a saved language that is no longer offered, so the settings picker shows a valid choice.
    func normalizeSavedLanguage() {
        let defaults = UserDefaults.standard
        guard let code = defaults.string(forKey: languagePreferenceLocalKey) else { return }
        if LanguageState.LanguageType(rawValue: code).map(LanguageState.LanguageType.selectable.contains) != true {
            defaults.set(LanguageState.LanguageType.simplifiedChinese.rawValue, forKey: languagePreferenceLocalKey)
        }
    }
}
