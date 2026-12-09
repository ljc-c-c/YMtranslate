//
//  Copyright © 2026 izual. All rights reserved.
//

import AppKit
import Defaults

// MARK: - ReaderTheme

struct ReaderTheme: Encodable, Equatable {
    static var current: Self {
        let appearance = switch Defaults[.appearanceType] {
        case .followSystem: "system"
        case .light: "light"
        case .dark: "dark"
        }
        return Self(theme: Defaults[.appTheme].jsIdentifier, appearance: appearance)
    }

    let theme: String
    let appearance: String
}

// MARK: - ReaderButton

struct ReaderButton: Encodable {
    let route: String
    let pretranslationPages: Int
    let theme = ReaderTheme.current.theme
    let appearance = ReaderTheme.current.appearance
    let locate = String(localized: "mangadex.translation.button_translate")
    let autoTurn = String(localized: "mangadex.translation.auto_page_turn")
    /// The switch's remembered state, for a reader opened after a reload or in the next chapter.
    let autoTurnDefault = Defaults[.mangaAutoPageTurn]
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
    let dockDragHint = String(localized: "mangadex.review.dock_drag_hint")
    let dockSnapHint = String(localized: "mangadex.review.dock_snap_hint")
    let dockAutoHide = String(localized: "mangadex.review.dock_auto_hide")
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

// MARK: - ReaderTab

struct ReaderTab: Equatable {
    // MARK: Internal

    /// Chromium browsers that share Chrome's AppleScript dictionary (`execute tab javascript`).
    static let supportedBrowserIDs = [AppBundleIDs.googleChrome, AppBundleIDs.microsoftEdge]

    /// The browser used most recently, for "return to browser" after a setup alert.
    @MainActor static var lastBrowserID = AppBundleIDs.googleChrome

    /// The supported browser in front, if any.
    static var frontmostBrowserID: String? {
        guard let identifier = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
              supportedBrowserIDs.contains(identifier) else { return nil }
        return identifier
    }

    static var isAnyBrowserRunning: Bool {
        supportedBrowserIDs.contains(where: isRunning)
    }

    let browserID: String
    let windowID: Int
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

    var isBrowserRunning: Bool { Self.isRunning(browserID) }

    var isBrowserFrontmost: Bool { Self.frontmostBrowserID == browserID }

    /// Returns once Chrome or Edge comes to the front, the closure handed to `register` is called,
    /// or `limit` passes. The reader watcher parks here instead of polling while there is no
    /// reader and no browser in front, so an idle app stops waking up every couple of seconds.
    @MainActor
    static func waitForBrowserInFront(limit: TimeInterval, register: (@escaping () -> ()) -> ()) async {
        let center = NSWorkspace.shared.notificationCenter
        await withCheckedContinuation { (continuation: CheckedContinuation<(), Never>) in
            var observer: NSObjectProtocol?
            var finished = false
            let finish = {
                guard !finished else { return }
                finished = true
                if let observer { center.removeObserver(observer) }
                continuation.resume()
            }
            register(finish)
            observer = center.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
            ) { notification in
                let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard supportedBrowserIDs.contains(app?.bundleIdentifier ?? "") else { return }
                MainActor.assumeIsolated { finish() }
            }
            // The browser may have come forward while the observer was being set up.
            if frontmostBrowserID != nil { finish() }
            DispatchQueue.main.asyncAfter(deadline: .now() + limit) { MainActor.assumeIsolated { finish() } }
        }
    }

    /// The active tab of the browser in front, or of the first supported browser that is running.
    @MainActor
    static func activeInBrowser() async throws -> Self {
        guard let browser = frontmostBrowserID ?? supportedBrowserIDs.first(where: isRunning) else {
            throw ReaderError.wrongPage
        }
        lastBrowserID = browser
        let script = """
        tell application id "\(browser)"
            if (count of windows) is 0 then return ""
            set readerWindow to front window
            set readerTab to active tab of readerWindow
            return (id of readerWindow as text) & linefeed & (id of readerTab as text) & linefeed & (URL of readerTab)
        end tell
        """
        let result = try await runBrowserScript(script)
        let parts = result?.split(whereSeparator: \.isNewline) ?? []
        guard parts.count == 3, let window = Int(parts[0]), let tab = Int(parts[1]),
              let url = URL(string: String(parts[2])), let document = ReaderDocument(url: url)
        else { throw ReaderError.wrongPage }
        return Self(browserID: browser, windowID: window, tabID: tab, url: url, document: document)
    }

    /// The same tab for background work that keeps running when the reader turns pages and updates
    /// its address. Calls still need the reader's own script and the job's token.
    func followingReaderRoute() -> Self {
        var tab = self
        tab.followsRoute = true
        return tab
    }

    func isInSameTab(as other: Self) -> Bool {
        browserID == other.browserID && windowID == other.windowID && tabID == other.tabID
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
        let tab = Self(browserID: browserID, windowID: windowID, tabID: tabID, url: event.url, document: document)
        return (tab, event.action, event.autoTurn)
    }

    func closeReader(preservingCache: Bool) async throws {
        let method = preservingCache ? "suspendReader" : "dispose"
        _ = try await evaluateInReader("bridge.\(method)?.();")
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

    /// Preserve native Apple event error numbers before NSAppleScript formats them for display.
    private static func isRunning(_ browserID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: browserID).isEmpty
    }

    private static func runBrowserScript(_ script: String) async throws -> String? {
        let guarded = """
        try
            \(script)
        on error browserMessage number browserError
            if browserError is -1743 then return "ymtranslate.automation.denied"
            if browserError is 12 then return "ymtranslate.chrome.javascript.disabled"
            error browserMessage number browserError
        end try
        """
        switch try await AppleScriptTask.runAppleScript(guarded) {
        case "ymtranslate.automation.denied": throw ReaderError.automationDenied
        case "ymtranslate.chrome.javascript.disabled": throw ReaderError.chromeJavaScriptDisabled
        case let response: return response
        }
    }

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
        guard isBrowserRunning else { throw ReaderError.pageChanged }
        let escaped = javascript.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
        let script = """
        tell application id "\(browserID)"
            set readerWindow to first window whose id is "\(windowID)"
            set readerTab to first tab of readerWindow whose id is "\(tabID)"
            return execute readerTab javascript "\(escaped)"
        end tell
        """
        return try await Self.runBrowserScript(script) ?? ""
    }
}
