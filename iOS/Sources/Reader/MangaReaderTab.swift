//
//  MangaReaderTab.swift
//  YMtranslate iOS
//
//  The Mac app drives the reader script in Chrome through AppleScript. Here the same script runs in
//  the app's own WKWebView, and every call goes through `evaluateJavaScript` with the same guards.
//

import UIKit
import WebKit

// MARK: - ReaderTheme

struct ReaderTheme: Encodable, Equatable {
    static var current: Self {
        let defaults = UserDefaults.standard
        return Self(
            theme: defaults.string(forKey: PreferenceKey.appTheme) ?? "manga-ink",
            appearance: defaults.string(forKey: PreferenceKey.appearance) ?? "system"
        )
    }

    let theme: String
    let appearance: String
}

// MARK: - ReaderButton

@MainActor
struct ReaderButton: Encodable {
    let route: String
    let pretranslationPages: Int
    let theme = ReaderTheme.current.theme
    let appearance = ReaderTheme.current.appearance
    let locate = String(localized: "mangadex.translation.button_translate")
    let autoTurn = String(localized: "mangadex.translation.auto_page_turn")
    /// The switch's remembered state, for a reader opened after a reload or in the next chapter.
    let autoTurnDefault = MangaTranslationPreferences.autoPageTurn
    let ahead = String(localized: "mangadex.translation.pretranslation_progress")
    let aheadWaiting = String(localized: "mangadex.translation.pretranslation_waiting")
    let ocrModel = String(localized: "mangadex.translation.ocr_model")
    let translationModel = String(localized: "mangadex.translation.translation_model")
    let restore = String(localized: "mangadex.translation.button_restore")
    let original = String(localized: "mangadex.review.show_original")
    let cached = String(localized: "mangadex.review.show_cached_translation")
    let add = String(localized: "mangadex.review.translate_region")
    let retry = String(localized: "mangadex.review.retry_region")
    let redoPage = String(localized: "mangadex.review.redo_page")
    let fixBubbles = String(localized: "mangadex.review.fix_bubbles")
    let edit = String(localized: "mangadex.review.adjust_region")
    let adjust = String(localized: "mangadex.review.adjust_hint")
    let submit = String(localized: "mangadex.review.submit_regions")
    let undo = String(localized: "mangadex.review.undo_region")
    let cancel = String(localized: "cancel")
    let cancelTranslation = String(localized: "mangadex.review.cancel_translation")
    let close = String(localized: "mangadex.review.close")
    let scanning = String(localized: "mangadex.review.scanning")
    let translating = String(localized: "mangadex.review.translating")
    let draw = String(localized: "mangadex.review.draw")
    let dockAutoHide = String(localized: "mangadex.review.dock_auto_hide")
    let dockDragHint = String(localized: "mangadex.review.dock_drag_hint")
    let dockSnapHint = String(localized: "mangadex.review.dock_snap_hint")
}

// MARK: - ReaderDocument

private struct ReaderDocument: Encodable, Equatable {
    // MARK: Lifecycle

    init?(url: URL) {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = components.scheme, ["http", "https"].contains(scheme),
              let host = components.host, !host.isEmpty
        else { return nil }
        let path = components.percentEncodedPath
        self.route = (path.isEmpty ? "/" : path)
            + (components.percentEncodedQuery.map { $0.isEmpty ? "" : "?" + $0 } ?? "")
            + (components.percentEncodedFragment.map { $0.isEmpty ? "" : "#" + $0 } ?? "")

        components.percentEncodedPath = ""
        components.percentEncodedQuery = nil
        components.percentEncodedFragment = nil
        components.user = nil
        components.password = nil
        if components.port == (scheme == "https" ? 443 : 80) { components.port = nil }
        guard let origin = components.string else { return nil }
        self.origin = origin
    }

    // MARK: Internal

    let origin: String
    let route: String
}

// MARK: - ReaderBrowser

/// The web view the reader lives in, and whether it is on screen (the Mac app's "Chrome is frontmost").
@MainActor
final class ReaderBrowser {
    static let shared = ReaderBrowser()

    private(set) weak var webView: WKWebView?
    private(set) var webViewID = 0
    var isOnScreen = false

    var isFrontmost: Bool {
        isOnScreen && webView != nil && UIApplication.shared.applicationState == .active
    }

    func attach(_ webView: WKWebView) {
        guard self.webView !== webView else { return }
        self.webView = webView
        webViewID += 1
    }
}

// MARK: - ReaderTab

@MainActor
struct ReaderTab: Equatable {
    // MARK: Lifecycle

    private init(tabID: Int, url: URL, document: ReaderDocument) {
        self.tabID = tabID
        self.url = url
        self.document = document
    }

    // MARK: Internal

    let tabID: Int
    let url: URL

    var origin: String { document.origin }
    var route: String { document.route }

    var mangaDexChapterID: UUID? {
        let parts = url.pathComponents
        guard url.scheme == "https", let host = url.host?.lowercased(),
              ["mangadex.org", "www.mangadex.org"].contains(host),
              parts.count >= 3, parts[1] == "chapter" else { return nil }
        return UUID(uuidString: parts[2])
    }

    /// The page shown in the app's browser.
    static func active() throws -> Self {
        let browser = ReaderBrowser.shared
        guard let webView = browser.webView, let url = webView.url, let document = ReaderDocument(url: url)
        else { throw ReaderError.wrongPage }
        return Self(tabID: browser.webViewID, url: url, document: document)
    }

    /// The same tab for background work that keeps running when the reader turns pages and updates
    /// its address. Calls still need the reader's own script and the job's token.
    func followingReaderRoute() -> Self {
        var tab = self
        tab.followsRoute = true
        return tab
    }

    func isInSameTab(as other: Self) -> Bool {
        tabID == other.tabID
    }

    func install(_ javascript: String) async throws -> String {
        try await evaluateOnDocument("(\(javascript))(scope)")
    }

    func readerEvent(pretranslationPages: Int) async throws -> (Self, String, Bool?)? {
        let labels = try encoded(ReaderButton(route: route, pretranslationPages: pretranslationPages))
        let response = try await evaluateInReader("""
        const labels = \(labels);
        labels.route = route;
        const action = bridge.readerActionV5(labels);
        return JSON.stringify({url: location.href, action, autoTurn: bridge.autoTurnState?.()});
        """)
        guard response != "null" else { return nil }
        let event = try JSONDecoder().decode(ReaderEvent.self, from: Data(response.utf8))
        guard let document = ReaderDocument(url: event.url), document.origin == self.document.origin else { return nil }
        let tab = Self(tabID: tabID, url: event.url, document: document)
        return (tab, event.action, event.autoTurn)
    }

    func suspendReader() async throws {
        _ = try await evaluateInReader("bridge.suspendReader?.(); return 'null';")
    }

    func setTheme(_ theme: ReaderTheme) async throws {
        let payload = try encoded(theme)
        _ = try await evaluateInReader("return bridge.setTheme?.(\(payload)) ?? 'null';")
    }

    func publishMangaDexPages(_ index: MangaDexChapterPages.Index) async throws {
        let payload = try encoded(index)
        _ = try await evaluateInReader("return bridge.setMangaDexPages?.(\(payload)) ?? 'null';")
    }

    func call(_ method: String, _ argument: some Encodable) async throws -> String {
        let json = try encoded(argument)
        return try await evaluateOnDocument("""
        (() => {
            const bridge = window.__ymMangaDex;
            if (bridge?.document?.origin !== scope.origin || bridge.document.route !== scope.route) return 'null';
            const value = bridge.\(method)?.(\(json));
            return typeof value === 'string' ? value : JSON.stringify(value ?? null);
        })()
        """)
    }

    func decode<Result: Decodable>(_ method: String, _ argument: some Encodable) async throws -> Result {
        let response = try await call(method, argument)
        guard response != "null" else { throw ReaderError.pageChanged }
        return try JSONDecoder().decode(Result.self, from: Data(response.utf8))
    }

    func status(_ text: String, transient: Bool = false) async {
        _ = try? await call("status", Notice(text: text, transient: transient, route: route))
    }

    // MARK: Private

    private struct ReaderEvent: Decodable {
        let url: URL
        let action: String
        let autoTurn: Bool?
    }

    private struct Notice: Encodable {
        let text: String
        let transient: Bool
        let route: String
    }

    private let document: ReaderDocument
    private var followsRoute = false

    private func encoded(_ value: some Encodable) throws -> String {
        guard let json = String(data: try JSONEncoder().encode(value), encoding: .utf8) else {
            throw ReaderError.browser
        }
        return json
    }

    private func evaluateOnDocument(_ expression: String) async throws -> String {
        let descriptor = try encoded(document)
        let scope = followsRoute
            ? "{...\(descriptor), route: location.pathname + location.search + location.hash}"
            : descriptor
        return try await evaluate("""
        (() => {
            const scope = \(scope);
            if (location.origin !== scope.origin ||
                location.pathname + location.search + location.hash !== scope.route) return 'null';
            return (\(expression));
        })()
        """)
    }

    /// Reads controls on the same tab after a same-reader route change. Work requests still use the exact document.
    private func evaluateInReader(_ body: String) async throws -> String {
        let origin = try encoded(document.origin)
        return try await evaluate("""
        (() => {
            const bridge = window.__ymMangaDex;
            const route = location.pathname + location.search + location.hash;
            if (location.origin !== \(origin) || bridge?.document?.origin !== location.origin ||
                bridge.document.route !== route || typeof bridge.readerActionV5 !== 'function') return 'null';
            \(body)
        })()
        """)
    }

    private func evaluate(_ javascript: String) async throws -> String {
        let browser = ReaderBrowser.shared
        guard let webView = browser.webView, browser.webViewID == tabID else { throw ReaderError.wrongPage }
        return try await withCheckedThrowingContinuation { continuation in
            webView.evaluateJavaScript(javascript) { value, error in
                if let error {
                    logInfo("Reader script error: \(error.localizedDescription)")
                    continuation.resume(throwing: ReaderError.browser)
                } else if let text = value as? String {
                    continuation.resume(returning: text)
                } else if let number = value as? NSNumber {
                    continuation.resume(returning: number.stringValue)
                } else {
                    continuation.resume(returning: "")
                }
            }
        }
    }
}
