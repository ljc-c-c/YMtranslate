//
//  Bundle+AppInfo.swift
//  Easydict
//
//  Created by phlpsong on 2024/1/18.
//  Copyright © 2024 izual. All rights reserved.
//

import Foundation

extension Bundle {
    /// False when the app's Info.plist sets `EZUpdatesDisabled`, e.g. for a locally renamed build
    /// whose updates must not come from the official Easydict release feed.
    var isUpdateCheckEnabled: Bool {
        !(object(forInfoDictionaryKey: "EZUpdatesDisabled") as? Bool ?? false)
    }

    var applicationName: String {
        if let displayName: String = object(forInfoDictionaryKey: "CFBundleDisplayName") as? String {
            return displayName
        } else if let name: String = object(forInfoDictionaryKey: "CFBundleName") as? String {
            return name
        }
        if let executableURL {
            return executableURL.deletingLastPathComponent().lastPathComponent
        }
        return ""
    }
}
