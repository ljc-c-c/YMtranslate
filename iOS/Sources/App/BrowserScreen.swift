//
//  BrowserScreen.swift
//  YMtranslate iOS
//
//  Single-WebView manga reader browser built directly on the original WebKit/reader lifecycle,
//  paired with a warm Claude × Apple HIG Start Page and bottom bar.
//  - Start Page: bottom bar stays visible.
//  - Webpages: bottom bar hides completely (no bottom pill); quick 0.30s long-press anywhere
//    toggles it cleanly, and scrolling down tucks it away.
//

import SwiftUI
import WebKit

// MARK: - LoadingProgressModel

@MainActor
final class LoadingProgressModel: ObservableObject {
    @Published var isLoading = false
    @Published var progress = 0.0
}

// MARK: - BrowserModel

@MainActor
final class BrowserModel: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler,
    UIGestureRecognizerDelegate {
    // MARK: Lifecycle

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.websiteDataStore = .default()
        // Phones get the mobile site; iPads the full one.
        configuration.defaultWebpagePreferences.preferredContentMode = .recommended
        configuration.userContentController.addUserScript(Self.touchScript)
        configuration.userContentController.addUserScript(Self.mobileReaderScript)
        self.webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        configuration.userContentController.add(
            WeakMessageHandler(self),
            contentWorld: Self.mobileDockWorld,
            name: "ymApp"
        )
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        #if DEBUG
        webView.isInspectable = true
        #endif
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.backgroundColor = .systemBackground
        ReaderBrowser.shared.attach(webView)
        observe()

        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(pageLongPressed(_:)))
        longPress.minimumPressDuration = 0.30
        longPress.delegate = self
        webView.addGestureRecognizer(longPress)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(pagePanned(_:)))
        pan.delegate = self
        webView.scrollView.addGestureRecognizer(pan)

        #if DEBUG
        if let script = UserDefaults.standard.string(forKey: "YMDebugJS") {
            let delay = max(1, UserDefaults.standard.double(forKey: "YMDebugJSDelay"))
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.webView.evaluateJavaScript(script) { value, error in
                    logInfo("Debug script: \(String(describing: value)) \(error?.localizedDescription ?? "")")
                }
            }
        }
        #endif

        if let startURL = UserDefaults.standard.string(forKey: "YMStartURL"),
           !startURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            load(startURL)
        }
    }

    // MARK: Internal

    static var homePage: String {
        let page = UserDefaults.standard.string(forKey: PreferenceKey.homePage)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return page.isEmpty ? "https://www.google.com" : page
    }

    let webView: WKWebView
    let loadingState = LoadingProgressModel()

    @Published var isShowingStartPage = true
    @Published var address = ""
    @Published var pageTitle = ""
    @Published var canGoBack = false
    @Published var canGoForward = false
    /// The reader toolbar is open across the bottom of the page.
    @Published var readerDockExpanded = false
    /// The browser bar is visible. Always true on Start Page; on webpages revealed via long-press.
    @Published var chromeVisible = true
    /// The color at the top edge of the page, used to fill the band beside the camera.
    @Published var topColor = AppPalette.canvasUI

    var hasLoadedPage: Bool {
        !address.isEmpty && webView.url != nil && webView.url?.absoluteString != "about:blank"
    }

    var isReadingPage: Bool {
        guard !isShowingStartPage else { return false }
        return URL(string: address).map(MangaTranslationPreferences.showsReaderAutomatically) ?? false
    }

    var isEditingAddress = false {
        didSet {
            if isEditingAddress {
                chromeHideWork?.cancel()
                setChrome(true)
            }
        }
    }

    func load(_ input: String) {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let url: URL?
        if text.contains("://") {
            url = URL(string: text) ?? text.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed)
                .flatMap(URL.init(string:))
        } else if text.contains("."), !text.contains(" ") {
            let candidate = "https://" + text
            url = URL(string: candidate) ?? candidate.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed)
                .flatMap(URL.init(string:))
        } else {
            // Plain words search the web; manga sites are the user's own (Settings → websites).
            var components = URLComponents(string: "https://www.google.com/search")
            components?.queryItems = [URLQueryItem(name: "q", value: text)]
            url = components?.url
        }
        guard let url else { return }
        webView.stopLoading()
        readerDockExpanded = false
        withAnimation(AppMotion.smooth) {
            isShowingStartPage = false
        }
        holdChrome(for: 1.8)
        webView.load(URLRequest(url: url))
    }

    func showStartPage() {
        chromeHideWork?.cancel()
        readerDockExpanded = false
        withAnimation(AppMotion.smooth) {
            isShowingStartPage = true
            chromeVisible = true
        }
        applyBottomInset()
    }

    /// Stops loading, clears the current webpage back to blank, releases cached models, and returns to Start Page.
    func clearPageAndBackground() {
        chromeHideWork?.cancel()
        webView.stopLoading()
        webView.loadHTMLString("", baseURL: nil)
        address = ""
        pageTitle = ""
        readerDockExpanded = false
        MangaDexTranslation.shared.releaseCachedModels()
        withAnimation(AppMotion.smooth) {
            isShowingStartPage = true
            chromeVisible = true
        }
        applyBottomInset()
        Toast.show(String(localized: "tabs.cleared_toast"), icon: "checkmark.circle.fill")
    }

    func navigateBack() {
        guard !isShowingStartPage else { return }
        if webView.canGoBack {
            webView.goBack()
        } else {
            showStartPage()
        }
    }

    func navigateForward() {
        if isShowingStartPage {
            guard hasLoadedPage else { return }
            withAnimation(AppMotion.smooth) {
                isShowingStartPage = false
            }
            holdChrome(for: 1.8)
        } else if webView.canGoForward {
            webView.goForward()
        }
    }

    func reloadOrStop() {
        guard !isShowingStartPage else { return }
        if loadingState.isLoading {
            webView.stopLoading()
        } else if webView.url != nil {
            webView.reload()
        } else if !address.isEmpty {
            load(address)
        }
    }

    func persistSessionCookies(force: Bool = false) {
        if !force, Date().timeIntervalSince(lastCookiePersist) < 60 { return }
        lastCookiePersist = Date()
        let store = webView.configuration.websiteDataStore.httpCookieStore
        store.getAllCookies { cookies in
            let sessionCookies = cookies.filter(\.isSessionOnly)
            guard !sessionCookies.isEmpty else { return }
            let expiry = Date().addingTimeInterval(30 * 24 * 60 * 60)
            for cookie in sessionCookies {
                var properties = cookie.properties ?? [:]
                properties[.expires] = expiry
                properties.removeValue(forKey: .discard)
                properties.removeValue(forKey: .maximumAge)
                if let persistent = HTTPCookie(properties: properties) { store.setCookie(persistent) }
            }
        }
    }

    // MARK: Browser bar

    func holdChrome(for seconds: TimeInterval = 5.0) {
        chromeHideWork?.cancel()
        setChrome(true)
        guard !isShowingStartPage, !isEditingAddress, seconds.isFinite else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.isShowingStartPage, !self.isEditingAddress else { return }
            setChrome(false)
        }
        chromeHideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    func hideChrome(after seconds: TimeInterval = 0) {
        chromeHideWork?.cancel()
        guard !isShowingStartPage, !isEditingAddress else { return }
        if seconds <= 0 {
            setChrome(false)
        } else {
            let work = DispatchWorkItem { [weak self] in
                guard let self, !self.isShowingStartPage, !self.isEditingAddress else { return }
                setChrome(false)
            }
            chromeHideWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
        }
    }

    func setBottomInset(_ inset: CGFloat) {
        bottomInset = inset
        applyBottomInset()
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish _: WKNavigation!) {
        applyBottomInset(forceJS: true)
        persistSessionCookies()
        sampleTopColor()
        MangaDexTranslation.shared.pageDidLoad()
        if let url = webView.url?.absoluteString, !url.isEmpty, url != "about:blank" {
            BookmarkStore.shared.recordVisit(title: webView.title ?? "", urlString: url)
        }
    }

    func webView(_: WKWebView, didCommit _: WKNavigation!) {
        readerDockExpanded = false
        MangaDexTranslation.shared.pageDidLoad()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        readerDockExpanded = false
        if !isShowingStartPage { webView.reload() }
    }

    // MARK: WKUIDelegate

    func webView(
        _ webView: WKWebView, createWebViewWith _: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction, windowFeatures _: WKWindowFeatures
    )
        -> WKWebView? {
        if navigationAction.targetFrame == nil { webView.load(navigationAction.request) }
        return nil
    }

    // MARK: UIGestureRecognizerDelegate

    nonisolated func gestureRecognizer(
        _: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith _: UIGestureRecognizer
    )
        -> Bool {
        true
    }

    // MARK: WKScriptMessageHandler

    func userContentController(_: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame,
              let body = message.body as? [String: Any] else { return }
        if let haptic = body["haptic"] as? String {
            switch haptic {
            case "selection": selectionHaptic.selectionChanged()
            case "medium": mediumHaptic.impactOccurred()
            default: lightHaptic.impactOccurred()
            }
            return
        }
        guard let dock = body["dock"] as? String else { return }
        withAnimation(AppMotion.chrome) { readerDockExpanded = dock == "expanded" }
    }

    func sampleTopColor() {
        guard !isShowingStartPage else { return }
        if let themeColor = webView.themeColor {
            if !themeColor.isEqual(topColor) { topColor = themeColor }
            return
        }
        let width = webView.bounds.width
        guard width > 0 else { return }
        let configuration = WKSnapshotConfiguration()
        configuration.rect = CGRect(x: 0, y: 0, width: width, height: 3)
        configuration.snapshotWidth = 32
        configuration.afterScreenUpdates = false
        webView.takeSnapshot(with: configuration) { [weak self] image, _ in
            guard let self, !self.isShowingStartPage, let color = image?.averageColor else { return }
            if !color.isEqual(topColor) { topColor = color }
        }
    }

    // MARK: Private

    private static let mobileDockWorld = WKContentWorld.world(name: "YMtranslate mobile dock")

    private static let touchScript: WKUserScript = {
        let source = Bundle.main.url(forResource: "MangaReaderTouch", withExtension: "js")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        return WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true)
    }()

    private static let mobileReaderScript: WKUserScript = {
        func resource(_ name: String, _ type: String) -> String {
            Bundle.main.url(forResource: name, withExtension: type)
                .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        }
        let css = resource("MangaReaderMobile", "css")
        let literal = (try? String(data: JSONEncoder().encode(css), encoding: .utf8)) ?? "\"\""
        let source = resource("MangaReaderMobile", "js").replacingOccurrences(of: "__YM_MOBILE_CSS__", with: literal)
        return WKUserScript(source: source, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: mobileDockWorld)
    }()

    private var observers: [NSKeyValueObservation] = []
    private var bottomInset: CGFloat = 0
    private var lastAppliedInset: Int = -1
    private var chromeHideWork: DispatchWorkItem?
    private var lastCookiePersist = Date.distantPast

    private let lightHaptic = UIImpactFeedbackGenerator(style: .light)
    private let mediumHaptic = UIImpactFeedbackGenerator(style: .medium)
    private let softHaptic = UIImpactFeedbackGenerator(style: .soft)
    private let selectionHaptic = UISelectionFeedbackGenerator()

    private func setChrome(_ visible: Bool) {
        let target = (isShowingStartPage || isEditingAddress) ? true : visible
        guard chromeVisible != target else { return }
        withAnimation(AppMotion.chrome) {
            chromeVisible = target
        }
    }

    @objc
    private func pageLongPressed(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began, !isShowingStartPage, !isEditingAddress, !readerDockExpanded else { return }
        softHaptic.impactOccurred()
        if chromeVisible {
            hideChrome()
        } else {
            holdChrome(for: .infinity)
        }
    }

    @objc
    private func pagePanned(_ recognizer: UIPanGestureRecognizer) {
        guard recognizer.state == .changed, !isShowingStartPage, !isEditingAddress, chromeVisible else { return }
        if recognizer.translation(in: webView).y < -36 {
            hideChrome()
        }
    }

    private func applyBottomInset(forceJS: Bool = false) {
        let value = Int(bottomInset.rounded())
        guard forceJS || value != lastAppliedInset else { return }
        lastAppliedInset = value
        webView.evaluateJavaScript(
            "document.documentElement.style.setProperty('--ym-safe-bottom', '\(value)px')",
            completionHandler: nil
        )
    }

    private func observe() {
        observers = [
            webView.observe(\.url, options: [.initial, .new]) { [weak self] webView, _ in
                Task { @MainActor in
                    guard let self else { return }
                    let next = webView.url?.absoluteString ?? ""
                    if next != "about:blank", self.address != next {
                        self.address = next
                    }
                    MangaDexTranslation.shared.pageDidLoad()
                    self.sampleTopColor()
                }
            },
            webView.observe(\.title, options: [.initial, .new]) { [weak self] webView, _ in
                Task { @MainActor in
                    guard let self else { return }
                    let next = webView.title ?? ""
                    if self.pageTitle != next { self.pageTitle = next }
                }
            },
            webView.observe(\.canGoBack, options: [.initial, .new]) { [weak self] webView, _ in
                Task { @MainActor in
                    guard let self else { return }
                    if self.canGoBack != webView.canGoBack { self.canGoBack = webView.canGoBack }
                }
            },
            webView.observe(\.canGoForward, options: [.initial, .new]) { [weak self] webView, _ in
                Task { @MainActor in
                    guard let self else { return }
                    if self.canGoForward != webView.canGoForward { self.canGoForward = webView.canGoForward }
                }
            },
            webView.observe(\.estimatedProgress, options: [.new]) { [weak self] webView, _ in
                Task { @MainActor in
                    guard let self else { return }
                    let value = webView.estimatedProgress
                    if abs(self.loadingState.progress - value) > 0.015 || value >= 1 {
                        self.loadingState.progress = value
                    }
                }
            },
            webView.observe(\.isLoading, options: [.new]) { [weak self] webView, _ in
                Task { @MainActor in
                    guard let self else { return }
                    if self.loadingState.isLoading != webView.isLoading {
                        self.loadingState.isLoading = webView.isLoading
                    }
                }
            },
            webView.observe(\.themeColor, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.sampleTopColor() }
            },
        ]
    }
}

// MARK: - WeakMessageHandler

private final class WeakMessageHandler: NSObject, WKScriptMessageHandler {
    // MARK: Lifecycle

    init(_ target: WKScriptMessageHandler) { self.target = target }

    // MARK: Internal

    weak var target: WKScriptMessageHandler?

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(controller, didReceive: message)
    }
}

// MARK: - WebView

struct WebView: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context _: Context) -> WKWebView { webView }

    func updateUIView(_: WKWebView, context _: Context) {}
}

// MARK: - BrowserScreen

struct BrowserScreen: View {
    // MARK: Internal

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .top) {
                Color(uiColor: browser.isShowingStartPage ? AppPalette.canvasUI : browser.topColor)
                    .ignoresSafeArea()

                WebView(webView: browser.webView)
                    .ignoresSafeArea(.container, edges: .bottom)
                    .opacity(browser.isShowingStartPage ? 0 : 1)
                    .allowsHitTesting(!browser.isShowingStartPage)

                if !browser.isShowingStartPage {
                    LoadingProgressLine(loadingState: browser.loadingState)
                }

                if browser.isShowingStartPage {
                    StartPageView(
                        bookmarkStore: bookmarkStore,
                        onOpenURL: { browser.load($0) },
                        onOpenSettings: { showsSettings = true }
                    )
                    .scrollDismissesKeyboard(.interactively)
                    .transition(.opacity)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !browser.readerDockExpanded, browser.isShowingStartPage || browser.chromeVisible {
                    BrowserBottomDock(
                        browser: browser,
                        loadingState: browser.loadingState,
                        bookmarkStore: bookmarkStore,
                        showsSettings: $showsSettings
                    )
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(AppMotion.chrome, value: browser.readerDockExpanded)
            .animation(AppMotion.chrome, value: browser.chromeVisible)
            .animation(AppMotion.smooth, value: browser.isShowingStartPage)
            .onAppear { browser.setBottomInset(geometry.safeAreaInsets.bottom) }
            .onChange(of: geometry.safeAreaInsets.bottom) { _, inset in browser.setBottomInset(inset) }
        }
        .onChange(of: browser.isReadingPage, initial: true) { _, reading in
            StatusBarState.shared.hidden = reading
        }
        .onChange(of: browser.topColor, initial: true) { _, _ in
            updateStatusBarStyle()
        }
        .onChange(of: browser.isShowingStartPage, initial: true) { _, showing in
            updateStatusBarStyle()
            ReaderBrowser.shared.isOnScreen = !showsSettings && !showing
            if !showing { MangaDexTranslation.shared.pageDidLoad() }
        }
        .onChange(of: colorScheme, initial: true) { _, _ in
            updateStatusBarStyle()
        }
        .overlay { ToastOverlay() }
        .tint(AppPalette.accent)
        .sheet(isPresented: $showsSettings) {
            SettingsView()
                .tint(AppPalette.accent)
                .appAppearance()
        }
        .onChange(of: showsSettings) { _, shown in
            ReaderBrowser.shared.isOnScreen = !shown && !browser.isShowingStartPage
            if !shown { MangaDexTranslation.shared.readerPreferencesDidChange() }
        }
        .modifier(UpdatePrompt())
        .onAppear {
            ReaderBrowser.shared.isOnScreen = !browser.isShowingStartPage
            MangaDexTranslation.shared.readerPreferencesDidChange()
            UpdateChecker.shared.checkIfDue()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            MangaDexTranslation.shared.readerPreferencesDidChange()
            UpdateChecker.shared.checkIfDue()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            browser.persistSessionCookies(force: true)
            MangaDexTranslation.shared.browserDidEnterBackground()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            MangaDexTranslation.shared.releaseCachedModels()
        }
    }

    // MARK: Private

    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var browser = BrowserModel()
    @ObservedObject private var bookmarkStore = BookmarkStore.shared
    @State private var showsSettings = false

    private func updateStatusBarStyle() {
        if browser.isShowingStartPage {
            StatusBarState.shared.style = colorScheme == .dark ? .lightContent : .darkContent
        } else {
            StatusBarState.shared.style = browser.topColor.isDark ? .lightContent : .darkContent
        }
    }
}

// MARK: - LoadingProgressLine

private struct LoadingProgressLine: View {
    @ObservedObject var loadingState: LoadingProgressModel

    var body: some View {
        Group {
            if loadingState.isLoading {
                GeometryReader { geometry in
                    Rectangle()
                        .fill(AppPalette.accent)
                        .frame(width: max(16, geometry.size.width * loadingState.progress), height: 2)
                        .animation(.easeOut(duration: 0.22), value: loadingState.progress)
                }
                .frame(height: 2)
                .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .animation(AppMotion.smooth, value: loadingState.isLoading)
    }
}

// MARK: - AddressLoadingIcon

private struct AddressLoadingIcon: View {
    @ObservedObject var loadingState: LoadingProgressModel

    let isHTTPS: Bool

    var body: some View {
        if loadingState.isLoading {
            ProgressView()
                .controlSize(.mini)
                .tint(AppPalette.textSecondary)
        } else if isHTTPS {
            Image(systemName: "lock.fill")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(AppPalette.textTertiary)
        } else {
            Image(systemName: "globe")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(AppPalette.textTertiary)
        }
    }
}

// MARK: - ReloadStopButton

private struct ReloadStopButton: View {
    @ObservedObject var loadingState: LoadingProgressModel

    let action: () -> ()

    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            Image(systemName: loadingState.isLoading ? "xmark" : "arrow.clockwise")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(AppPalette.textSecondary)
                .frame(width: 38, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(TactileButtonStyle())
        .accessibilityLabel(String(localized: loadingState.isLoading ? "browser.stop" : "browser.reload"))
    }
}

// MARK: - BrowserBottomDock

private struct BrowserBottomDock: View {
    // MARK: Internal

    @ObservedObject var browser: BrowserModel
    let loadingState: LoadingProgressModel

    @ObservedObject var bookmarkStore: BookmarkStore
    @Binding var showsSettings: Bool

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(AppPalette.separator)
                .frame(height: 0.5)

            VStack(spacing: 6) {
                addressRow
                if !editing {
                    actionRow
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 6)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background {
            ZStack {
                Rectangle().fill(.regularMaterial)
                AppPalette.chromeTint.opacity(0.76)
            }
            .ignoresSafeArea(edges: .bottom)
        }
        .animation(AppMotion.chrome, value: editing)
        .onChange(of: focused) { _, isFocused in
            if !isFocused { setEditing(false) }
        }
    }

    // MARK: Private

    @State private var editing = false
    @State private var addressText = ""
    @FocusState private var focused: Bool

    private var isCurrentPageBookmarked: Bool {
        !browser.isShowingStartPage && bookmarkStore.isBookmarked(browser.address)
    }

    private var displayAddress: String {
        guard !browser.isShowingStartPage,
              let url = URL(string: browser.address),
              let host = url.host else { return "" }
        return host.replacingOccurrences(of: "www.", with: "")
    }

    private var canNavigateBack: Bool {
        !browser.isShowingStartPage
    }

    private var canNavigateForward: Bool {
        browser.isShowingStartPage ? browser.hasLoadedPage : browser.canGoForward
    }

    private var addressRow: some View {
        HStack(spacing: 8) {
            if editing {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(AppPalette.textTertiary)

                    TextField(String(localized: "browser.address_placeholder"), text: $addressText)
                        .focused($focused)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.webSearch)
                        .submitLabel(.go)
                        .font(.subheadline)
                        .foregroundStyle(AppPalette.textPrimary)
                        .onSubmit {
                            let target = addressText
                            setEditing(false)
                            browser.load(target)
                        }

                    if !addressText.isEmpty {
                        Button {
                            addressText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 15))
                                .foregroundStyle(AppPalette.textTertiary)
                                .frame(width: 28, height: 28)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(String(localized: "start.clear"))
                    }
                }
                .padding(.leading, 12)
                .padding(.trailing, 6)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(AppPalette.surface)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(AppPalette.accent.opacity(0.65), lineWidth: 1)
                        )
                }

                Button(String(localized: "cancel")) {
                    setEditing(false)
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(AppPalette.accent)
                .frame(minHeight: 40)
                .buttonStyle(TactileButtonStyle())
                .transition(.move(edge: .trailing).combined(with: .opacity))
            } else {
                HStack(spacing: 0) {
                    if !browser.isShowingStartPage {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            browser.showStartPage()
                        } label: {
                            Image(systemName: "square.grid.2x2")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(AppPalette.textSecondary)
                                .frame(width: 38, height: 40)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(TactileButtonStyle())
                        .accessibilityLabel(String(localized: "browser.start_page"))
                    }

                    Button {
                        setEditing(true)
                    } label: {
                        HStack(spacing: 6) {
                            if browser.isShowingStartPage {
                                Image(systemName: "magnifyingglass")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(AppPalette.textTertiary)
                                Text(String(localized: "browser.address_placeholder"))
                                    .font(.subheadline)
                                    .foregroundStyle(AppPalette.textSecondary)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            } else {
                                AddressLoadingIcon(
                                    loadingState: loadingState,
                                    isHTTPS: browser.webView.url?.scheme == "https"
                                )
                                Text(displayAddress
                                    .isEmpty ? String(localized: "browser.address_placeholder") : displayAddress)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(AppPalette.textPrimary)
                                    .lineLimit(1)
                            }
                        }
                        .padding(.horizontal, browser.isShowingStartPage ? 12 : 4)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(TactileButtonStyle())

                    if !browser.isShowingStartPage {
                        ReloadStopButton(loadingState: loadingState) {
                            browser.reloadOrStop()
                        }
                    }
                }
                .frame(height: 40)
                .background {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(AppPalette.surfaceSecondary)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(AppPalette.separator, lineWidth: 0.5)
                        )
                }
            }
        }
    }

    private var actionRow: some View {
        HStack(spacing: 0) {
            navButton("chevron.backward", label: "browser.back", enabled: canNavigateBack) {
                browser.navigateBack()
            }

            Spacer(minLength: 0)

            navButton("chevron.forward", label: "browser.forward", enabled: canNavigateForward) {
                browser.navigateForward()
            }

            Spacer(minLength: 0)

            translateButton

            Spacer(minLength: 0)

            bookmarkButton

            Spacer(minLength: 0)

            moreMenu
        }
        .frame(height: 42)
    }

    private var translateButton: some View {
        let active = !browser.isShowingStartPage
        return Button {
            if active {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                Task { await MangaDexTranslation.shared.toggle() }
                browser.hideChrome(after: 0.4)
            } else {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                Toast.show(String(localized: "mangadex.translation.wrong_page"), icon: "info.circle.fill")
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "character.bubble")
                    .font(.system(size: 14, weight: .semibold))
                Text(String(localized: "mangadex.translation.button_translate"))
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(active ? .white : AppPalette.textTertiary)
            .padding(.horizontal, 16)
            .frame(height: 34)
            .background(
                active ? AppPalette.accent : AppPalette.surfaceSecondary,
                in: Capsule(style: .continuous)
            )
            .frame(minHeight: 42)
            .contentShape(Rectangle())
        }
        .buttonStyle(TactileButtonStyle())
        .accessibilityLabel(String(localized: "browser.translate_page"))
    }

    private var bookmarkButton: some View {
        let active = !browser.isShowingStartPage && !browser.address.isEmpty
        let bookmarked = isCurrentPageBookmarked
        return Button {
            guard active else { return }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            let added = bookmarkStore.toggleBookmark(title: browser.pageTitle, urlString: browser.address)
            Toast.show(
                String(localized: added ? "start.bookmark_added" : "start.bookmark_removed"),
                icon: added ? "star.fill" : "star.slash"
            )
        } label: {
            Image(systemName: bookmarked ? "star.fill" : "star")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(
                    !active
                        ? AppPalette.textTertiary.opacity(0.45)
                        : (bookmarked ? AppPalette.accent : AppPalette.textPrimary)
                )
                .symbolEffect(.bounce, value: bookmarked)
                .frame(width: 44, height: 42)
                .contentShape(Rectangle())
        }
        .buttonStyle(TactileButtonStyle())
        .disabled(!active)
        .accessibilityLabel(String(localized: bookmarked ? "browser.unbookmark" : "browser.bookmark"))
    }

    private var moreMenu: some View {
        Menu {
            if !browser.isShowingStartPage {
                Button { browser.showStartPage() } label: {
                    Label(String(localized: "browser.start_page"), systemImage: "square.grid.2x2")
                }

                Button {
                    let added = bookmarkStore.toggleBookmark(title: browser.pageTitle, urlString: browser.address)
                    Toast.show(
                        String(localized: added ? "start.bookmark_added" : "start.bookmark_removed"),
                        icon: added ? "star.fill" : "star.slash"
                    )
                } label: {
                    Label(
                        String(localized: isCurrentPageBookmarked ? "browser.unbookmark" : "browser.bookmark"),
                        systemImage: isCurrentPageBookmarked ? "star.slash" : "star"
                    )
                }

                Button { browser.reloadOrStop() } label: {
                    Label(
                        String(localized: loadingState.isLoading ? "browser.stop" : "browser.reload"),
                        systemImage: loadingState.isLoading ? "xmark" : "arrow.clockwise"
                    )
                }

                Button { Task { await MangaDexTranslation.shared.addCurrentWebsite() } } label: {
                    Label(
                        String(localized: "mangadex.websites.add_current"),
                        systemImage: "plus.rectangle.on.rectangle"
                    )
                }

                Button { browser.hideChrome() } label: {
                    Label(String(localized: "browser.collapse"), systemImage: "arrow.down.to.line")
                }

                Divider()
            }

            if browser.hasLoadedPage {
                Button(role: .destructive) {
                    browser.clearPageAndBackground()
                } label: {
                    Label(String(localized: "tabs.close_current"), systemImage: "xmark.square")
                }

                Divider()
            }

            Button { browser.load(BrowserModel.homePage) } label: {
                Label(String(localized: "browser.home"), systemImage: "house")
            }

            Button { showsSettings = true } label: {
                Label(String(localized: "settings.title"), systemImage: "gearshape")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(AppPalette.textPrimary)
                .frame(width: 44, height: 42)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(String(localized: "browser.menu"))
    }

    private func navButton(
        _ symbol: String,
        label: String.LocalizationValue,
        enabled: Bool,
        action: @escaping () -> ()
    )
        -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(enabled ? AppPalette.textPrimary : AppPalette.textTertiary.opacity(0.45))
                .frame(width: 44, height: 42)
                .contentShape(Rectangle())
        }
        .buttonStyle(TactileButtonStyle())
        .disabled(!enabled)
        .accessibilityLabel(String(localized: label))
    }

    private func setEditing(_ value: Bool) {
        guard value != editing else { return }
        if value {
            addressText = browser.isShowingStartPage ? "" : browser.address
        }
        browser.isEditingAddress = value
        editing = value
        focused = value
    }
}

// MARK: - UIColor + Brightness

extension UIColor {
    /// Whether light text reads better on this color.
    var isDark: Bool {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        guard resolvedColor(with: .current).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        else { return false }
        return 0.299 * red + 0.587 * green + 0.114 * blue < 0.55
    }
}

// MARK: - UIImage + Average

extension UIImage {
    /// The image's mean color, drawn down to one pixel.
    var averageColor: UIColor? {
        guard let cgImage else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let context = CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .medium
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        guard pixel[3] > 0 else { return nil }
        let alpha = CGFloat(pixel[3]) / 255
        return UIColor(
            red: CGFloat(pixel[0]) / 255 / alpha, green: CGFloat(pixel[1]) / 255 / alpha,
            blue: CGFloat(pixel[2]) / 255 / alpha, alpha: 1
        )
    }
}
