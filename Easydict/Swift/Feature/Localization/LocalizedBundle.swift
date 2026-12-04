//
//  LocalizedBundle.swift
//  Easydict
//
//  Created by choykarl on 2024/3/23.
//  Copyright © 2024 izual. All rights reserved.
//

import Foundation

@objc(EZLocalizedBundle)
class LocalizedBundle: Bundle, @unchecked Sendable {
    override func localizedString(forKey key: String, value: String?, table tableName: String?) -> String {
        I18nHelper.shared.localizedBundle.localizedString(forKey: key, value: value, table: tableName)
    }

    /// `String(localized:)` looks strings up through this Foundation method instead of the one above, so
    /// without it those strings would follow the system language rather than the chosen interface language.
    @objc(_localizedStringForKey:value:table:localizations:)
    func localizedStringIgnoringLocalizations(
        forKey key: String,
        value: String?,
        table tableName: String?,
        localizations: [String]?
    )
        -> String {
        I18nHelper.shared.localizedBundle.localizedString(forKey: key, value: value, table: tableName)
    }
}
