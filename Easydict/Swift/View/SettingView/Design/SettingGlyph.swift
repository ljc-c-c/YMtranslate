//
//  SettingGlyph.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import Defaults
import SwiftUI

// MARK: - SettingGlyph

/// Duotone vector icons of the settings window, stored in `Assets.xcassets/setting-glyph`.
enum SettingGlyph: String {
    // Sidebar pages
    case pageGeneral, pageService, pagePlugins, pageShortcut, pageQuery, pageSelection, pageOCR
    case pageWindow, pageFavorites, pageVocabulary, pageDisabled, pagePrivacy, pageAdvanced, pageAbout

    // Service categories
    case translate, textScan, speech

    // General
    case firstLanguage, secondLanguage, detectLanguage, markdown, globe, appearance
    case beta, launch, menuBarHide, menuBarIcon, fontSize

    // Query
    case autoQuerySelected, autoQueryOCR, autoQueryPasted, autoQueryTyping, autoPlay, pronunciation
    case clearInput, keepResult, selectOnActivate, autoCopySelected, autoCopyOCR, autoCopyResult
    case newline, codeComment, splitWords, classical

    // Selection
    case queryIcon, excludedLanguage, textLength, clickQuery, forceGetText, forceGetType
    case appleScript, compatReplace, selectAll, booksInfo

    // OCR
    case youdaoOCR, ocrNormalize, ocrMenu, tipLayer

    // Window
    case mouseWindow, keyboardWindow, fixedPosition, followMouse, miniPosition, pinWindow
    case fadeHover, hideMain, maxHeight, linkGoogle, linkEudic, linkDictionary, linkSettings

    // Vocabulary
    case anki, notebook, folder, endpoint, deck, cardModel, fieldMapping, preview

    // Advanced, privacy and lists
    case httpServer, httpPort, localSave, statement, youdaoVoice, history, search

    // Updates
    case autoUpdate, checkUpdate

    // Shortcut actions
    case scInputTranslate, scSnipTranslate, scSelectTranslate, scMiniWindow, scPasteTranslate
    case scPolishReplace, scTranslateReplace, scSilentOCR, scScreenshotOCR, scPasteOCR, scOCRWindow
    case scClearAll, scCopy, scCopyResult, scFocus, scPlay, scRetry, scToggleLang, scFontUp, scFontDown

    // MARK: Internal

    var image: Image {
        Image("sg-\(rawValue)")
    }
}

// MARK: - SettingIconTile

/// Gradient tile holding a glyph. Inactive tiles turn gray, and pop when they become active,
/// so the state of a switch or shortcut can be read from the icon alone.
struct SettingIconTile: View {
    // MARK: Internal

    let glyph: SettingGlyph
    let tint: SettingTint
    var size: CGFloat = 30
    var isActive = true

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
        let isMangaInk = appTheme == .mangaInk
        ZStack {
            if isMangaInk, isActive {
                shape
                    .fill(MangaInkPalette.hardShadow(for: colorScheme))
                    .offset(x: size >= 40 ? 3 : 1.5, y: size >= 40 ? 3 : 1.5)
            }
            shape
                .fill(isMangaInk ? MangaInkPalette.tone(for: colorScheme) : Color.primary.opacity(0.08))
                .opacity(isActive ? 0 : 1)
            shape
                .fill(tint.gradient)
                .opacity(isActive ? 1 : 0)
            shape
                .strokeBorder(
                    isMangaInk
                        ? (isActive
                            ? MangaInkPalette.border(for: colorScheme)
                            : MangaInkPalette.border(for: colorScheme).opacity(0.35))
                        : Color.white.opacity(isActive ? 0.22 : 0),
                    lineWidth: isMangaInk ? (size >= 40 ? 1.8 : 1.25) : 0.8
                )
            glyph.image
                .resizable()
                .renderingMode(.template)
                .scaledToFit()
                .frame(width: size * 0.68, height: size * 0.68)
                .foregroundStyle(isActive ? Color.white : Color.secondary)
        }
        .frame(width: size, height: size)
        .scaleEffect(isPopping ? 1.16 : 1)
        .animation(SettingMotion.spring, value: isActive)
        .onChange(of: isActive) { active in
            if active, !reduceMotion {
                pop()
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: Private

    @State private var isPopping = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    @Default(.appTheme) private var appTheme

    private func pop() {
        withAnimation(SettingMotion.bounce) {
            isPopping = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            withAnimation(SettingMotion.spring) {
                isPopping = false
            }
        }
    }
}
