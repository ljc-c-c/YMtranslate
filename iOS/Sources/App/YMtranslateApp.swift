//
//  YMtranslateApp.swift
//  YMtranslate iOS
//
//  A manga reader browser: open MangaDex (or another manga site) and translate pages in place with
//  the same detectors, OCR models, translation services and prompts as YMtranslate for Mac.
//

import SwiftUI
import UIKit

// MARK: - YMtranslateApp

@main
struct YMtranslateApp: App {
    // MARK: Lifecycle

    init() {
        MangaTranslationPreferences.registerDefaults()
    }

    // MARK: Internal

    var body: some Scene {
        WindowGroup {
            BrowserScreen()
                .appAppearance()
        }
    }
}

// MARK: - StatusBarState

/// The status bar follows the page: light text over a dark page top, dark text over a light one,
/// hidden on reading pages. The app sets it directly (`UIViewControllerBasedStatusBarAppearance` is
/// off), which keeps the SwiftUI app lifecycle.
@MainActor
final class StatusBarState {
    // MARK: Internal

    static let shared = StatusBarState()

    var style: UIStatusBarStyle = .default {
        didSet { if style != oldValue { apply() } }
    }

    var hidden = false {
        didSet { if hidden != oldValue { apply() } }
    }

    // MARK: Private

    @available(iOS, deprecated: 13.0)
    private func applyDeprecated() {
        let application = UIApplication.shared
        application.setStatusBarStyle(style, animated: true)
        application.setStatusBarHidden(hidden, with: .fade)
    }

    private func apply() {
        applyDeprecated()
    }
}
