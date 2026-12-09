//
//  MangaDexTranslation.swift
//  YMtranslate iOS
//
//  Ported from the Mac app: the reader's controller, OCR and translation pipeline. The browser
//  calls go to the app's WKWebView instead of Chrome; everything else follows the Mac code.
//

import Foundation
import ImageIO
import UIKit

// MARK: - MangaDexTranslation

@MainActor
final class MangaDexTranslation {
    // MARK: Lifecycle

    private init() {}

    // MARK: Internal

    static let shared = MangaDexTranslation()

    /// Called after the theme or appearance changes in settings.
    func themeDidChange() {
        scheduleThemeSync()
    }

    /// Called when the browser finishes loading a page, so an automatic reader appears without delay.
    func pageDidLoad() {
        nextAutomaticCheck = .now
        watchReader()
    }

    func readerPreferencesDidChange() {
        nextAutomaticCheck = .now
        releaseModelsWhenIdle()
        watchReader()
    }

    func browserDidEnterBackground() {
        releaseModelsWhenIdle()
    }

    func releaseCachedModels() {
        modelWarmUp?.task.cancel()
        modelWarmUp = nil
        ComicTextDetector.releaseBundled()
        BubblePop.releaseBundled()
        MangaOCRService.releaseUnusedModels()
    }

    func addCurrentWebsite() async {
        do {
            let tab = try ReaderTab.active()
            guard let domain = MangaTranslationPreferences.websiteDomain(for: tab.url) else {
                throw ReaderError.wrongPage
            }
            let added = MangaTranslationPreferences.addAutomaticReaderDomain(domain)
            let message = added
                ? String(localized: "mangadex.websites.added")
                : String(localized: "mangadex.websites.already_added")
            Toast.show(message)
            readerPreferencesDidChange()
        } catch {
            showReaderError(error)
        }
    }

    func toggle() async {
        guard !isWorking, !isSelectingTab else { return }
        isSelectingTab = true
        defer { isSelectingTab = false }
        do {
            let tab = try ReaderTab.active()
            try await installReader(in: tab)
            let automatic = MangaTranslationPreferences.showsReaderAutomatically(at: tab.url)
            let controls = readerButton(for: tab)
            if automatic { _ = try await tab.call("showReader", controls) }
            let action = try await tab.call("readerActionV5", controls)
            guard action != "null" else { throw ReaderError.pageChanged }
            await switchReader(to: tab, automatic: automatic)
            let readerAction = ReaderAction(rawValue: action) ?? .translate
            let isBackground = readerAction == .pretranslate || readerAction == .loadMangaDexPages
            await handle(isBackground ? .translate : readerAction, in: tab)
            watchReader()
        } catch {
            showReaderError(error)
        }
    }

    // MARK: Private

    private static var readerOCROptions: [MangaTranslationPreferences.Option] {
        MangaTranslationPreferences.ocrOptions
    }

    private var isWorking = false
    /// The language the latest translation read the page as, for the OCR menu's "detect automatically".
    private var detectedLanguage: Language?
    /// The series the reader's tab shows, for its glossary of names.
    private var series: String?
    private var isPretranslating = false
    private var isSelectingTab = false
    private var readerSession: ReaderTab?
    private var readerIsAutomatic = false
    private var readerWatcher: Task<(), Never>?
    private var themeSyncTask: Task<(), Never>?
    private var modelWarmUp: (ocr: MangaOCRService?, task: Task<(), Never>)?
    private var nextAutomaticCheck: ContinuousClock.Instant = .now
    private var mangaDexChapterPages: MangaDexChapterPages?
    private var loadingMangaDexChapterID: UUID?
    private var modelMenu: (token: String, selections: [String: ModelSelection])?

    private var isChromeFrontmost: Bool {
        ReaderBrowser.shared.isFrontmost
    }

    private var shouldWatchReader: Bool {
        guard isChromeFrontmost else { return false }
        if readerSession != nil { return true }
        guard let url = ReaderBrowser.shared.webView?.url else { return false }
        return MangaTranslationPreferences.showsReaderAutomatically(at: url)
    }

    private static func milliseconds(since start: ContinuousClock.Instant) -> Int {
        let (seconds, attoseconds) = start.duration(to: .now).components
        return Int(seconds * 1000 + attoseconds / 1_000_000_000_000_000)
    }

    private func releaseModelsWhenIdle() {
        guard !isWorking, !isPretranslating else { return }
        if readerSession == nil || UIApplication.shared.applicationState == .background {
            releaseCachedModels()
        } else {
            let ocr = MangaTranslationPreferences.ocrService()
            MangaOCRService.releaseUnusedModels(keeping: ocr)
            if let modelWarmUp, modelWarmUp.ocr != ocr {
                warmUpModels(for: ocr)
            }
        }
    }

    private func scheduleThemeSync() {
        guard readerSession != nil else { return }
        themeSyncTask?.cancel()
        themeSyncTask = Task { @MainActor [weak self] in
            // Coalesce back-to-back Defaults and NotificationCenter updates in the same tick.
            try? await Task.sleep(for: .milliseconds(30))
            guard !Task.isCancelled, let self, let tab = readerSession else { return }
            try? await tab.setTheme(.current)
        }
    }

    private func watchReader() {
        guard readerWatcher == nil, shouldWatchReader else { return }
        readerWatcher = Task { [weak self] in await self?.waitForReaderAction() }
    }

    private func waitForReaderAction() async {
        defer { readerWatcher = nil }
        while shouldWatchReader {
            if !isWorking, !isSelectingTab {
                if let tab = readerSession, readerIsAutomatic,
                   !MangaTranslationPreferences.showsReaderAutomatically(at: tab.url) {
                    await switchReader(to: nil, automatic: false)
                }
                if isChromeFrontmost {
                    if let tab = readerSession { await relayReaderAction(in: tab) }
                    if MangaTranslationPreferences.hasAutomaticReaderDomains, .now >= nextAutomaticCheck {
                        await refreshAutomaticReader()
                    }
                }
            }
            try? await Task.sleep(for: .milliseconds(readerSession == nil ? 700 : 300))
        }
    }

    private func relayReaderAction(in tab: ReaderTab) async {
        let event = try? await tab.readerEvent(
            pretranslationPages: MangaTranslationPreferences.pretranslationPageCount
        )
        guard readerSession == tab, !isSelectingTab, !isWorking else { return }
        guard let (updated, action, autoTurn) = event, action != "inactive", action != "dismissed" else {
            clearReaderSession()
            return
        }
        readerSession = updated
        if let autoTurn, MangaTranslationPreferences.autoPageTurn != autoTurn {
            MangaTranslationPreferences.autoPageTurn = autoTurn
        }
        if let action = ReaderAction(rawValue: action) {
            await handle(action, in: updated)
        }
    }

    private func refreshAutomaticReader() async {
        guard !isSelectingTab, !isWorking else { return }
        nextAutomaticCheck = .now.advanced(by: .milliseconds(800))
        do {
            let tab = try ReaderTab.active()
            guard !isSelectingTab, !isWorking, isChromeFrontmost else { return }
            guard MangaTranslationPreferences.showsReaderAutomatically(at: tab.url) else {
                if readerIsAutomatic { await switchReader(to: nil, automatic: false) }
                return
            }
            if readerIsAutomatic, readerSession?.isInSameTab(as: tab) == true { return }
            isSelectingTab = true
            defer { isSelectingTab = false }
            try await installReader(in: tab)
            guard MangaTranslationPreferences.showsReaderAutomatically(at: tab.url), isChromeFrontmost else { return }
            let state = try await tab.call("showReader", readerButton(for: tab))
            if state == "ready" { await switchReader(to: tab, automatic: true) }
        } catch ReaderError.wrongPage {
            if readerIsAutomatic, !isSelectingTab, !isWorking { await switchReader(to: nil, automatic: false) }
        } catch ReaderError.automationDenied {
            nextAutomaticCheck = .now.advanced(by: .seconds(15))
        } catch ReaderError.chromeJavaScriptDisabled {
            nextAutomaticCheck = .now.advanced(by: .seconds(15))
        } catch {
            // A navigation can replace the active document between reading its URL and installing the toolbar.
        }
    }

    private func switchReader(to tab: ReaderTab?, automatic: Bool) async {
        let previous = readerSession
        readerSession = tab
        readerIsAutomatic = automatic
        if tab == nil {
            clearReaderSession()
        } else if previous == nil {
            warmUpModels(for: MangaTranslationPreferences.ocrService())
        }
        if let previous, tab?.isInSameTab(as: previous) != true {
            try? await previous.suspendReader()
        }
    }

    private func warmUpModels(for ocr: MangaOCRService?) {
        modelWarmUp?.task.cancel()
        let task = Task.detached(priority: .utility) {
            guard !Task.isCancelled else { return }
            _ = ComicTextDetector.bundled
            guard !Task.isCancelled else { return }
            _ = BubblePop.bundled
            guard !Task.isCancelled else { return }
            ocr?.warmUp()
        }
        modelWarmUp = (ocr, task)
    }

    private func clearReaderSession() {
        readerSession = nil
        readerIsAutomatic = false
        mangaDexChapterPages = nil
        modelMenu = nil
        releaseModelsWhenIdle()
    }

    private func showReaderError(_ error: Error) {
        let readerError = error as? ReaderError ?? .browser
        if let message = readerError.errorDescription { Toast.show(message) }
    }

    private func installReader(in tab: ReaderTab) async throws {
        guard let scriptURL = Bundle.main.url(forResource: "MangaDexReader", withExtension: "js") else {
            throw ReaderError.browser
        }
        let script = try String(contentsOf: scriptURL, encoding: .utf8)
        guard try await tab.install(script) == "ready" else { throw ReaderError.pageChanged }
    }

    private func readerButton(for tab: ReaderTab) -> ReaderButton {
        ReaderButton(route: tab.route, pretranslationPages: MangaTranslationPreferences.pretranslationPageCount)
    }

    private func handle(_ action: ReaderAction, in tab: ReaderTab) async {
        if action == .pretranslate {
            // Background pretranslation runs beside work on the visible pages, one job at a time.
            guard !isPretranslating else { return }
            isPretranslating = true
            Task { @MainActor [weak self] in
                await self?.pretranslate(in: tab)
                self?.isPretranslating = false
                self?.releaseModelsWhenIdle()
            }
            return
        }
        guard !isWorking else { return }
        isWorking = true
        defer {
            isWorking = false
            releaseModelsWhenIdle()
        }

        switch action {
        case .selectOCR, .selectTranslator:
            await showModelMenu(for: action, in: tab)
            return
        case .chooseModel:
            await applyModelChoice(in: tab)
            return
        case .pretranslate:
            return
        case .loadMangaDexPages:
            loadMangaDexPages(in: tab)
            return
        case .manual, .pageTurn, .translate:
            break
        }

        let token = UUID().uuidString
        do {
            let state = try await begin(in: tab, token: token, action: action)
            guard state.state != "cancelled" else {
                _ = try? await tab.call("finish", token)
                return
            }
            if state.state == "started" {
                var cancelledByUser = false
                let work = Task { @MainActor in
                    if let job = try await locate(in: tab, token: token, state: state, manual: action == .manual) {
                        try await translate(job)
                    }
                }
                let monitor = Task { @MainActor in
                    while !Task.isCancelled {
                        do {
                            try await Task.sleep(for: .milliseconds(250))
                            if !isChromeFrontmost { continue }
                            let status = try await tab.call("captureState", token)
                            if status == "active" { continue }
                            if status == "cancelled" { cancelledByUser = true }
                        } catch is CancellationError {
                            return
                        } catch {
                            // Navigating away or closing the tab ends the foreground request too.
                        }
                        work.cancel()
                        return
                    }
                }
                let result = await work.result
                monitor.cancel()
                do {
                    try result.get()
                } catch is CancellationError {
                    if !cancelledByUser, action != .pageTurn {
                        let status = try? await tab.call("captureState", token)
                        if status != "cancelled" {
                            await tab.status(ReaderError.pageChanged.localizedDescription, transient: true)
                        }
                    }
                } catch ReaderError.cancelled {
                    // Cancelled by the user; stay quiet and keep preloaded pages intact.
                } catch {
                    let failure = error as? ReaderError ?? .service
                    var wasCancelled = cancelledByUser
                    if !wasCancelled, failure == .pageChanged {
                        wasCancelled = (try? await tab.call("captureState", token)) == "cancelled"
                    }
                    if !wasCancelled, action != .pageTurn || failure != .pageChanged {
                        await tab.status(failure.localizedDescription, transient: true)
                    }
                }
            } else {
                _ = try await locate(in: tab, token: token, state: state, manual: action == .manual)
            }
        } catch is CancellationError {
            // Cancelled cleanly.
        } catch ReaderError.cancelled {
            // Cancelled cleanly.
        } catch {
            let failure = error as? ReaderError ?? .service
            if action != .pageTurn || failure != .pageChanged {
                await tab.status(failure.localizedDescription, transient: true)
            }
        }
        _ = try? await tab.call("finish", token)
    }

    private func loadMangaDexPages(in tab: ReaderTab) {
        guard let chapterID = tab.mangaDexChapterID, loadingMangaDexChapterID != chapterID else { return }
        loadingMangaDexChapterID = chapterID
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if loadingMangaDexChapterID == chapterID { loadingMangaDexChapterID = nil }
            }
            let pages: MangaDexChapterPages
            if let cached = mangaDexChapterPages, cached.chapterID == chapterID, cached.remainingSeconds > 0 {
                pages = cached
            } else {
                guard let loaded = try? await MangaDexChapterPages.load(chapterID: chapterID) else { return }
                pages = loaded
            }
            guard let active = readerSession, active.mangaDexChapterID == chapterID else { return }
            mangaDexChapterPages = pages
            try? await active.publishMangaDexPages(pages.index)
        }
    }

    private func pretranslate(in tab: ReaderTab) async {
        let token = UUID().uuidString
        guard let state = try? await begin(in: tab, token: token, action: .pretranslate),
              state.state == "started" else { return }
        // Page turns in the same reader keep the job while its pages are still ahead.
        let tab = tab.followingReaderRoute()
        let chapterPages = mangaDexChapterPages.flatMap { pages in
            pages.chapterID == tab.mangaDexChapterID ? pages : nil
        }
        let started = ContinuousClock.now
        let work = Task { @MainActor in
            if let job = try await locate(
                in: tab, token: token, state: state, manual: false, mangaDexPages: chapterPages, background: true
            ) {
                logInfo(
                    "MangaDex timing: background \(state.pages?.count ?? 0) page(s), \(job.regions.count) regions located in \(Self.milliseconds(since: started)) ms"
                )
                try await translate(job, quiet: true)
            }
        }
        let monitor = Task { @MainActor in
            let deadline = ContinuousClock.now.advanced(by: .seconds(150))
            while !Task.isCancelled {
                do {
                    // Once a second is quick enough to notice a jump away, at a third of the browser calls.
                    try await Task.sleep(for: .seconds(1))
                    // A request that never returns must not hold up every page after it.
                    if ContinuousClock.now > deadline {
                        logInfo("MangaDex: background job timed out")
                        work.cancel()
                        return
                    }
                    guard isChromeFrontmost else {
                        work.cancel()
                        return
                    }
                    if try await tab.call("pretranslationActive", token) == "true" { continue }
                } catch is CancellationError {
                    return
                } catch {
                    // Changing tabs or navigating away invalidates the background request.
                }
                work.cancel()
                return
            }
        }
        let result = await work.result
        monitor.cancel()
        let cancelled: Bool
        let pause: Bool
        switch result {
        case .success:
            cancelled = false
            pause = false
        case let .failure(error):
            let readerError = error as? ReaderError
            cancelled = work.isCancelled || error is CancellationError || readerError == .pageChanged
                || readerError == .cancelled
            pause = !cancelled && readerError != .noBubbles
        }
        _ = try? await tab.call("finish", ReaderFinish(token: token, cancelled: cancelled, pause: pause))
    }

    /// The reader draws the menu in its own style, above the button. The app keeps the choices: the
    /// page gets titles and opaque keys for this menu only, and a choice counts only for those keys.
    private func showModelMenu(for action: ReaderAction, in tab: ReaderTab) async {
        var items: [ModelMenuItem] = []
        var selections: [String: ModelSelection] = [:]
        func add(_ title: String, _ selection: ModelSelection?, _ selected: Bool, _ indent: Bool, _ separator: Bool) {
            let key = "m\(items.count)"
            if let selection { selections[key] = selection }
            items.append(ModelMenuItem(
                key: key, title: title, checked: selected, enabled: selection != nil,
                indent: indent, separator: separator
            ))
        }

        if action == .selectOCR {
            let currentID = MangaTranslationPreferences.ocrServiceID
            add(String(localized: "setting.manga.follow_ocr"), .ocr(""), currentID.isEmpty, false, false)
            for (index, option) in Self.readerOCROptions.enumerated() {
                add(option.title, .ocr(option.id), currentID == option.id, false, index == 0)
            }
            // The manga's language: detected, or set by hand when detection gets it wrong.
            let chosen = MangaTranslationPreferences.sourceLanguage
            add(String(localized: "mangadex.translation.source_language"), nil, false, false, true)
            let auto = detectedLanguage.map {
                String(format: String(localized: "mangadex.translation.source_auto_detected %@"), $0.displayName)
            } ?? String(localized: "mangadex.translation.source_auto")
            for language in [Language.auto] + MangaTranslationPreferences.sourceLanguageOptions {
                add(
                    language == .auto ? auto : language.displayName,
                    .language(language.rawValue),
                    chosen == language,
                    true,
                    false
                )
                items[items.count - 1].section = "language"
                items[items.count - 1].search = language == .auto ? "auto 自动" : language.searchTerms
            }
        } else {
            let currentID = MangaTranslationPreferences.translationServiceID
            add(
                String(localized: "setting.manga.follow_custom_api"),
                .translation(service: "", model: nil), currentID.isEmpty, false, false
            )
            for option in MangaTranslationPreferences.translationOptions {
                addTranslator(option, selected: option.id == currentID, to: add)
            }
        }

        let token = UUID().uuidString
        let request = ModelMenuRequest(token: token, action: action.rawValue, items: items, search: [
            "placeholder": String(localized: "mangadex.translation.source_search"),
            "empty": String(localized: "mangadex.translation.source_search_empty"),
        ])
        guard (try? await tab.call("showModelMenu", request)) == "shown" else { return }
        modelMenu = (token, selections)
    }

    private func applyModelChoice(in tab: ReaderTab) async {
        guard let menu = modelMenu else { return }
        modelMenu = nil
        guard let key = try? await tab.call("takeModelChoice", menu.token),
              let selection = menu.selections[key] else { return }
        if case let .language(raw) = selection, let language = Language(rawValue: raw),
           language != MangaTranslationPreferences.sourceLanguage {
            MangaTranslationPreferences.sourceLanguage = language
            // Every kept translation (pages read ahead included) was read in the old language: drop
            // them and translate the visible pages again.
            guard (try? await tab.call("forgetTranslations", "")) == "forgotten" else { return }
            Task { @MainActor [weak self] in await self?.handle(.translate, in: tab) }
            return
        }
        select(selection)
    }

    private func addTranslator(
        _ option: MangaTranslationPreferences.Option,
        selected: Bool,
        to add: (String, ModelSelection?, Bool, Bool, Bool) -> ()
    ) {
        let follow = ModelSelection.translation(service: option.id, model: nil)
        guard let service = MangaTranslationPreferences.service(withID: option.id) else {
            add(option.title, follow, selected, false, true)
            return
        }
        let models = service.selectableModels
        let currentModel = service.model
        if models.isEmpty {
            add(
                currentModel.isEmpty ? option.title : "\(option.title) · \(currentModel)",
                follow,
                selected,
                false,
                true
            )
            return
        }

        // A heading row, then the service's choices indented under it.
        let selectedModel = MangaTranslationPreferences.selectedModel(for: service)
        add(option.title, nil, false, false, true)
        let followTitle = currentModel.isEmpty
            ? String(localized: "setting.manga.follow_model")
            : String(format: String(localized: "setting.manga.follow_model %@"), currentModel)
        add(followTitle, follow, selected && selectedModel == nil, true, false)
        for model in models {
            add(model, .translation(service: option.id, model: model), selected && selectedModel == model, true, false)
        }
    }

    private func select(_ selection: ModelSelection) {
        switch selection {
        case let .ocr(id):
            MangaTranslationPreferences.ocrServiceID = id
        case let .translation(service, model):
            if !service.isEmpty { MangaTranslationPreferences.translationModelIDs[service] = model }
            MangaTranslationPreferences.translationServiceID = service
        case let .language(raw):
            MangaTranslationPreferences.sourceLanguage = Language(rawValue: raw) ?? .auto
        }
        NotificationCenter.default.post(name: .mangaModelChoiceDidChange, object: nil)
    }

    private func begin(in tab: ReaderTab, token: String, action: ReaderAction) async throws -> Capture {
        let request = ReaderRequest(
            token: token, route: tab.route, manual: action == .manual,
            automatic: action == .pageTurn, pretranslation: action == .pretranslate
        )
        let capture: Capture = try await tab.decode("begin", request)
        if capture.state == "started" { series = capture.series?.isEmpty == false ? capture.series : nil }
        return capture
    }

    private func locate(
        in tab: ReaderTab,
        token: String,
        state: Capture,
        manual: Bool,
        mangaDexPages: MangaDexChapterPages? = nil,
        background: Bool = false
    ) async throws
        -> ReaderTranslation? {
        if state.state == "restored" {
            await tab.status(String(localized: "mangadex.translation.restored"), transient: true)
            return nil
        }
        if state.state == "cached" || state.state == "idle" || state.state == "cancelled" { return nil }
        if state.state == "stale" { throw ReaderError.pageChanged }
        if state.state == "noBubbles" { throw ReaderError.noBubbles }
        guard state.state == "started" else { throw ReaderError.noImages }

        let pages = try await pages(in: tab, token: token)
        var found: [LocatedRegion] = []
        var emptyPages: [Int] = []
        var failure: ReaderError?
        var loaded = false
        let scanning = String(localized: "mangadex.review.scanning")
        try await tab.report(.init(token: token, text: scanning, completed: 0, total: pages.count))
        // Keep a visible spread responsive without decoding the whole pretranslation queue at once.
        let parallelPages = background ? 1 : 2
        let scans = try await withThrowingTaskGroup(of: (Int, PageScan).self) { group in
            var scans = [PageScan?](repeating: nil, count: pages.count)
            var completed = 0
            for (offset, page) in pages.enumerated() {
                if offset >= parallelPages, let (finishedOffset, scan) = try await group.next() {
                    scans[finishedOffset] = scan
                    completed += 1
                    try await tab.report(.init(token: token, text: scanning, completed: completed, total: pages.count))
                }
                group.addTask { @MainActor in
                    try Task.checkCancellation()
                    let image: CGImage
                    do {
                        image = try await page.image(in: tab, token: token, mangaDexPages: mangaDexPages)
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch ReaderError.cancelled {
                        throw ReaderError.cancelled
                    } catch ReaderError.pageChanged {
                        throw ReaderError.pageChanged
                    } catch {
                        return (offset, .unavailable)
                    }
                    try Task.checkCancellation()
                    if manual {
                        do {
                            let region = try page.selectedRegion(in: image)
                            let erasureTask = Task.detached(priority: .userInitiated) {
                                MangaTextEraser.erasure(for: region, in: image)
                            }
                            let erasure = await withTaskCancellationHandler {
                                await erasureTask.value
                            } onCancel: {
                                erasureTask.cancel()
                            }
                            try Task.checkCancellation()
                            return (offset, .selected(region, erasure))
                        } catch is CancellationError {
                            throw CancellationError()
                        } catch ReaderError.cancelled {
                            throw ReaderError.cancelled
                        } catch ReaderError.pageChanged {
                            throw ReaderError.pageChanged
                        } catch {
                            return (offset, .selected(nil, nil))
                        }
                    }
                    do {
                        // Pages ahead yield the CPU to the page being read.
                        // The lettering is erased here too: local, light, and done while OCR and the
                        // translation service are still to come.
                        let detectTask = Task.detached(priority: background ? .utility : .userInitiated) {
                            let regions = try MangaTextDetector().regions(in: image).filter(page.owns)
                            try Task.checkCancellation()
                            return (regions, regions.map { MangaTextEraser.erasure(for: $0, in: image) })
                        }
                        let found = try await withTaskCancellationHandler {
                            try await detectTask.value
                        } onCancel: {
                            detectTask.cancel()
                        }
                        try Task.checkCancellation()
                        return (offset, .detected(found.0, found.1))
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        return (offset, .detectionFailed)
                    }
                }
            }
            for try await (offset, scan) in group {
                scans[offset] = scan
                completed += 1
                try await tab.report(.init(token: token, text: scanning, completed: completed, total: pages.count))
            }
            return scans
        }
        for (page, scan) in zip(pages, scans) {
            switch scan {
            case let .selected(region?, erasure)?:
                loaded = true
                found.append(LocatedRegion(id: String(page.index), page: page.index, region: region, erasure: erasure))
            case .selected(nil, _)?:
                loaded = true
                failure = failure ?? .noImages
            case let .detected(regions, erasures)?:
                loaded = true
                let next = found.count
                found += regions.enumerated().map { index, region in
                    LocatedRegion(id: String(next + index), page: page.index, region: region, erasure: erasures[index])
                }
                if regions.isEmpty { emptyPages.append(page.index) }
            case .detectionFailed?:
                loaded = true
                failure = .bubbleDetectionFailed
            case nil, .unavailable?:
                failure = failure ?? .noImages
            }
        }
        try Task.checkCancellation()
        guard loaded else { throw ReaderError.noImages }

        let preview = LocatedPreview(
            token: token, emptyPages: emptyPages,
            regions: found.map {
                .init(
                    id: $0.id,
                    page: $0.page,
                    area: ReaderArea($0.region.selectionArea),
                    layout: ReaderArea($0.region.textArea),
                    masks: $0.region.masks.map(ReaderArea.init)
                )
            }
        )
        let locatedState = try await tab.call("presentLocated", preview)
        if locatedState == "cancelled" { throw ReaderError.cancelled }
        guard locatedState == "translating" else { throw ReaderError.pageChanged }
        guard !found.isEmpty else { throw failure ?? .noBubbles }
        return ReaderTranslation(tab: tab, token: token, regions: found, failure: failure)
    }

    private func pages(in tab: ReaderTab, token: String) async throws -> [Page] {
        for _ in 0 ..< 26 {
            let capture: Capture = try await tab.decode("pages", token)
            if let pages = capture.pages, capture.state == "ready" { return pages }
            if capture.state == "cancelled" { throw ReaderError.cancelled }
            guard capture.state == "pending" else { throw ReaderError.pageChanged }
            try await Task.sleep(for: .milliseconds(200))
        }
        throw ReaderError.noImages
    }

    private func translate(_ review: ReaderTranslation, quiet: Bool = false) async throws {
        let tab = review.tab
        let token = review.token
        let regions = review.regions
        let settings = try TranslationSettings(regionCount: regions.count, series: series)
        let started = ContinuousClock.now
        let timing = TranslationTiming()
        let batch = try await translateRegions(regions, using: settings, in: review, timing: timing)
        logInfo(
            "MangaDex timing: \(quiet ? "background" : "visible") \(regions.count) regions in \(Self.milliseconds(since: started)) ms with \(settings.translators.count) slots; \(timing.summary)"
        )
        let failure = batch.failure
        if MangaTranslationPreferences.sourceLanguage == .auto,
           let top = settings.languages.top { detectedLanguage = top }
        guard batch.translatedCount > 0 else { throw failure ?? .noBubbles }
        try Task.checkCancellation()
        let display = try await tab.call("completeTranslation", token)
        switch display {
        case "rendered", "renderedPartial":
            if quiet { return }
            let notice: String
            if failure == .deepLRateLimited {
                notice = ReaderError.deepLRateLimited.localizedDescription
            } else if case let .translationRefused(reason)? = failure {
                // Some bubbles failed: say why, so the user can fix it (a rate limit, a key, the network).
                notice = String(localized: "mangadex.translation.partial") + " " + reason
            } else if failure != nil || display == "renderedPartial" {
                notice = String(localized: "mangadex.translation.partial")
            } else if let language = MangaTranslationPreferences.sourceLanguage == .auto
                ? settings.languages.top : MangaTranslationPreferences.sourceLanguage {
                // Which language the page was read as, so a wrong guess can be set in the OCR menu.
                notice = String(format: String(localized: "mangadex.review.finished_language %@"), language.displayName)
            } else {
                notice = String(localized: "mangadex.review.finished")
            }
            await tab.status(notice, transient: true)
        case "cancelled":
            throw ReaderError.cancelled
        case "noFit":
            throw ReaderError.noBubbles
        default:
            throw ReaderError.pageChanged
        }
    }

    private func translateRegions(
        _ regions: [LocatedRegion], using settings: TranslationSettings, in review: ReaderTranslation,
        timing: TranslationTiming
    ) async throws
        -> TranslationBatch {
        let recognizing = String(localized: "mangadex.review.recognizing")
        let translating = String(localized: "mangadex.review.translating")
        var batch = TranslationBatch(regions: regions, failure: review.failure)
        let batchable = Set(settings.translators.indices.filter { settings.canBatch(worker: $0) })
        let limit = TranslationSettings.batchLimit
        try await withThrowingTaskGroup(of: TranslationEvent.self) { group in
            var available = Array(settings.translators.indices.reversed())
            var prepared: [(index: Int, query: PreparedQuery)] = []
            var nextIndex = regions.startIndex
            var ocrInFlight = false
            let workerCount = available.count
            func progressMessage() -> String {
                let inFlight = workerCount - available.count
                if inFlight > 0 {
                    return String.localizedStringWithFormat(
                        String(localized: "mangadex.review.translating_active %lld"),
                        inFlight
                    )
                }
                return ocrInFlight ? recognizing : translating
            }
            // Keep a short local OCR queue without claiming another translation slot.
            let prefetchLimit = settings.usesLocalOCR && available.count > 1 ? min(6, available.count) : 0
            // Pack just enough bubbles per request so a page finishes in one parallel wave:
            // when concurrency covers the page (groupLimit == 1), each bubble fires right after
            // its own OCR and appears as soon as its reply comes back.
            let groupLimit = min(limit, max(1, (regions.count + workerCount - 1) / workerCount))
            var pageRemaining = Dictionary(grouping: regions.indices, by: { regions[$0].page }).mapValues(\.count)
            var single = Set<Int>()
            // Each page's recognized bubbles, as context for a language model's requests.
            let waitsForPage = settings.usesLocalOCR
            let pages = regions.map(\.page)
            var pageTexts: [Int: [Int: String]] = [:]
            var read = Set<Int>(), namesAsked = Set<Int>()
            func nextUnit(for worker: Int) -> [(index: Int, query: PreparedQuery)]? {
                guard let head = prepared.first else { return nil }
                if single.contains(head.index) || !batchable.contains(worker) {
                    return [prepared.removeFirst()]
                }
                let page = regions[head.index].page
                let complete = pageRemaining[page, default: 0] <= 0
                // A language model sees the bubbles around: wait until the next few are read, not the page.
                if groupLimit == 1 {
                    guard complete || !waitsForPage || MangaPagePrompt.read(after: head.index, of: pages, read)
                    else { return nil }
                    return [prepared.removeFirst()]
                }
                let samePage = prepared.filter { regions[$0.index].page == page && !single.contains($0.index) }
                // Wait for the rest of the page's OCR unless a full group is already waiting.
                if !complete, samePage.count < groupLimit { return nil }
                // Spread a finished page evenly: e.g. 5 bubbles with groupLimit 4 go out as 3 + 2.
                let groups = (samePage.count + groupLimit - 1) / groupLimit
                let size = complete ? (samePage.count + groups - 1) / groups : groupLimit
                let unit = Array(samePage.prefix(size))
                let chosen = Set(unit.map(\.index))
                prepared.removeAll { chosen.contains($0.index) }
                return unit
            }
            while true {
                try Task.checkCancellation()
                var launched = false
                while let worker = available.last, let unit = nextUnit(for: worker) {
                    available.removeLast()
                    for item in unit { batch.active.insert(item.index) }
                    if unit.count > 1 || batchable.contains(worker) && !single.contains(unit[0].index) {
                        let pageIndex = regions[unit[0].index].page
                        let shown = MangaPagePrompt.context(
                            for: Set(unit.map(\.index)), bubbles: unit.map(\.query.model.text),
                            in: pageTexts[pageIndex] ?? [:],
                            page: pageIndex, complete: pageRemaining[pageIndex] == 0, asked: &namesAsked
                        )
                        group.addTask { @MainActor in
                            let started = ContinuousClock.now
                            let result: Result<[String?]?, ReaderError>
                            do {
                                result = .success(try await settings.translateBatch(
                                    unit.map(\.query.model),
                                    page: shown.page,
                                    asksNames: shown.asksNames,
                                    worker: worker
                                ))
                            } catch is CancellationError {
                                throw CancellationError()
                            } catch {
                                try Task.checkCancellation()
                                result = .failure(error as? ReaderError ?? ReaderError.translationFailure(error))
                            }
                            timing.api.append(Self.milliseconds(since: started))
                            return .translatedBatch(items: unit, worker: worker, result: result)
                        }
                    } else {
                        let (index, query) = unit[0]
                        group.addTask { @MainActor in
                            let result: Result<String?, ReaderError>
                            let started = ContinuousClock.now
                            do {
                                result = .success(try await settings.translate(query.model, worker: worker))
                            } catch is CancellationError {
                                throw CancellationError()
                            } catch {
                                try Task.checkCancellation()
                                result = .failure(error as? ReaderError ?? ReaderError.translationFailure(error))
                            }
                            timing.api.append(Self.milliseconds(since: started))
                            return .translated(index: index, worker: worker, result: result)
                        }
                    }
                    launched = true
                }

                let canReadAhead = prepared.count < prefetchLimit
                if !ocrInFlight, !available.isEmpty || canReadAhead, nextIndex < regions.endIndex {
                    let index = nextIndex
                    let region = regions[index].region
                    nextIndex += 1
                    ocrInFlight = true
                    batch.active.insert(index)
                    group.addTask { @MainActor in
                        let started = ContinuousClock.now
                        defer { timing.ocr.append(Self.milliseconds(since: started)) }
                        do {
                            let query = try await settings.recognize(region).map(PreparedQuery.init)
                            return .recognized(index: index, result: .success(query))
                        } catch is CancellationError {
                            throw CancellationError()
                        } catch {
                            try Task.checkCancellation()
                            return .recognized(index: index, result: .failure(error as? ReaderError ?? .ocrFailed))
                        }
                    }
                    launched = true
                }

                if launched {
                    try await review.tab.report(batch.progress(token: review.token, message: progressMessage()))
                }

                // A translation may finish while OCR is still reading the next crop.
                guard let event = try await group.next() else { break }
                switch event {
                case let .recognized(index, result):
                    ocrInFlight = false
                    pageRemaining[regions[index].page, default: 1] -= 1
                    read.insert(index)
                    switch result {
                    case let .success(query?):
                        batch.active.remove(index)
                        pageTexts[regions[index].page, default: [:]][index] = query.model.text
                        prepared.append((index, query))
                    case .success(nil):
                        _ = batch.finish(index, with: .success(nil))
                        try await review.tab.report(batch.progress(token: review.token, message: progressMessage()))
                    case let .failure(error):
                        _ = batch.finish(index, with: .failure(error))
                    }

                case let .translated(index, worker, result):
                    available.append(worker)
                    let overlay = batch.finish(index, with: result)
                    try await review.tab.report(batch.progress(
                        token: review.token, message: progressMessage(), overlay: overlay
                    ))

                case let .translatedBatch(items, worker, result):
                    available.append(worker)
                    if case let .success(texts?) = result, texts.count == items.count {
                        for (item, text) in zip(items, texts) {
                            let overlay = batch.finish(item.index, with: .success(text))
                            try await review.tab.report(batch.progress(
                                token: review.token, message: progressMessage(), overlay: overlay
                            ))
                        }
                    } else {
                        // The numbering did not come back intact: send these bubbles one by one.
                        logInfo("MangaDex: grouped request for \(items.count) bubbles fell back to single requests")
                        for item in items.reversed() {
                            single.insert(item.index)
                            batch.active.remove(item.index)
                            prepared.insert(item, at: 0)
                        }
                    }
                }
            }
        }
        return batch
    }
}

// MARK: - MangaQuery

/// One bubble's recognized text and its languages (the Mac app's `QueryModel` for this use).
struct MangaQuery {
    let text: String
    let source: Language
    let target: Language
}

// MARK: - TranslationSlot

/// One request slot: a service, its model and the prompt the manga reader uses with it.
private struct TranslationSlot {
    let service: TranslationService
    let model: String
    let mode: TranslationPromptMode
}

// MARK: - TranslationSettings

@MainActor
private struct TranslationSettings {
    // MARK: Lifecycle

    init(regionCount: Int, series: String?) throws {
        guard let translator = MangaTranslationPreferences.translator() else {
            let id = MangaTranslationPreferences.translationServiceID
            throw id.isEmpty ? ReaderError.noTranslator : ReaderError.translatorUnavailable
        }
        guard let ocr = MangaTranslationPreferences.ocrService() else { throw ReaderError.ocrUnavailable }
        guard let mode = MangaTranslationPreferences.promptMode() else { throw ReaderError.promptUnavailable }
        // A secondary service adds its own slots, interleaved so that both services share even a short page.
        let concurrency = MangaTranslationPreferences.concurrency
        let secondary = MangaTranslationPreferences.secondaryTranslator(besides: translator)
        let pools = [translator, secondary].compactMap { $0 }.map { service in
            Self.workers(like: service, count: min(concurrency, regionCount), mode: mode)
        }
        var translators: [TranslationSlot] = []
        for slot in 0 ..< (pools.map(\.count).max() ?? 0) {
            for pool in pools where slot < pool.count {
                translators.append(pool[slot])
            }
        }
        self.translators = Array(translators.prefix(max(1, regionCount)))
        self.ocr = ocr
        self.languages = LanguageTally()
        self.source = MangaTranslationPreferences.sourceLanguage
        self.target = MangaTranslationPreferences.targetLanguage
        self.series = series
    }

    // MARK: Internal

    /// Bubbles per grouped request: small enough that a page still spreads over several slots.
    static let batchLimit = 4

    let translators: [TranslationSlot]
    let series: String?

    /// The languages this run read its bubbles as.
    let languages: LanguageTally

    var usesLocalOCR: Bool {
        ocr.usesLocalModel
    }

    /// `count` slots of `service`, configured with the manga prompt and model.
    static func workers(
        like service: TranslationService,
        count: Int,
        mode: TranslationPromptMode
    )
        -> [TranslationSlot] {
        let model = MangaTranslationPreferences.selectedModel(for: service) ?? service.model
        return Array(repeating: TranslationSlot(service: service, model: model, mode: mode), count: max(1, count))
    }

    func recognize(_ region: MangaTextRegion) async throws -> MangaQuery? {
        var result = try await recognize(region.crop)
        if result == nil, let fallbackCrop = region.fallbackCrop {
            result = try await recognize(fallbackCrop)
        }
        guard let result else { return nil }
        var text = Self.withoutOCRArtifacts(result.mergedText).trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.hasTranslatableText(text) else { return nil }
        // A few Chinese or Japanese characters alone on a page in another script are a sound effect or a
        // piece of art read as text ("3333至" from a giant "HUUUH"), not a line to translate.
        if Self.isStrayScript(text, onPageIn: source == .auto ? languages.top(atLeast: 40) : source)
            || Self.isLoneLetter(text) { return nil }
        if region.kind == .heading {
            // A manga footer often puts the credited author's name beside the actual chapter title.
            if region.textArea.midY > 0.93, !isChapterHeading(text) { return nil }
            text = normalizedChapterNumber(in: text)
        }

        // Each bubble counts by its letters; a short one (a few words are easily read as another
        // language) takes the language the page's longer bubbles have shown.
        let letters = text.unicodeScalars.filter { CharacterSet.letters.contains($0) }.count
        var from: Language = source
        if source == .auto {
            let detected = result.from == .auto ? Language.detect(text) : result.from
            from = letters < 20 ? languages.top(atLeast: 40) ?? detected : detected
        }
        languages.add(from, letters: letters)
        let to = target == .auto ? Language.userTargetLanguage(withSourceLanguage: from) : target
        guard from != to else { return nil }
        return MangaQuery(text: text, source: from, target: to)
    }

    /// Grouped requests need a language model service that follows the manga prompt.
    func canBatch(worker _: Int) -> Bool {
        true
    }

    /// Translates bubbles of one page in one request as numbered lines, with the page's other bubbles
    /// and the series' glossary as context; names the reply lists join the glossary. Returns nil when
    /// the reply does not number every bubble, so the caller can send them one by one instead.
    func translateBatch(_ models: [MangaQuery], page: [String], asksNames: Bool, worker: Int) async throws
        -> [String?]? {
        guard let first = models.first else { return nil }
        let base = translators[worker].mode
        let sources = models.map(\.text)
        let targetCode = first.target.rawValue
        let glossary = series.map {
            MangaGlossary.shared.entries(series: $0, target: targetCode, in: sources + page)
        } ?? []
        let mode = TranslationPromptMode(
            id: base.id + ".page", name: base.name,
            systemPrompt: base.systemPrompt + "\n\n" + MangaPagePrompt.rule
                + (asksNames ? " " + MangaPagePrompt.namesRule : ""), userPrompt: base.userPrompt
        )
        let text = MangaPagePrompt.text(
            bubbles: sources, page: MangaPagePrompt.context(page, for: sources), glossary: glossary
        )
        let query = MangaQuery(text: text, source: first.source, target: first.target)
        guard let reply = try await translate(query, worker: worker, mode: mode) else {
            return Array(repeating: nil, count: models.count)
        }
        let parsed = MangaPagePrompt.reply(reply, sources: sources, names: sources + page)
        // (Names from a reply that lost its numbering are not trusted either.)
        if let series, asksNames, parsed.lines != nil {
            MangaGlossary.shared.remember(parsed.names, series: series, target: targetCode)
        }
        return parsed.lines?.map { Self.hasOutputContent($0) ? $0 : nil }
    }

    func translate(_ model: MangaQuery, worker: Int) async throws -> String? {
        try await translate(model, worker: worker, mode: translators[worker].mode)
    }

    // MARK: Private

    /// Returns false when OCR text contains only punctuation, symbols, ellipses, dashes, or digits.
    /// "(cid:12)": text a recognition model learned from PDF extractions, read off art or handwriting.
    private static let ocrArtifact = try? NSRegularExpression(pattern: #"\(cid:\d*\)"#)

    private let ocr: MangaOCRService
    private let source: Language
    private let target: Language

    private static func withoutOCRArtifacts(_ text: String) -> String {
        guard let ocrArtifact, text.contains("(cid:") else { return text }
        return ocrArtifact.stringByReplacingMatches(
            in: text, range: NSRange(text.startIndex..., in: text), withTemplate: ""
        )
    }

    /// One Latin letter alone ("T", "J", "d"): the edge of a balloon or a scrap of art read as text. "I",
    /// "A" and "O" can be a whole line.
    private static func isLoneLetter(_ text: String) -> Bool {
        let letters = text.unicodeScalars.filter { CharacterSet.letters.contains($0) }
        guard letters.count == 1, let letter = letters.first, letter.isASCII else { return false }
        return !["I", "A", "a", "O", "o"].contains(Character(letter))
    }

    /// One to three letters, every one Chinese, Japanese or Korean, on a page that reads in another script.
    private static func isStrayScript(_ text: String, onPageIn page: Language?) -> Bool {
        guard let page, page != .japanese, page != .korean, !page.rawValue.contains("Chinese") else { return false }
        let letters = text.unicodeScalars.filter { CharacterSet.letters.contains($0) }
        return (1 ... 3).contains(letters.count) && letters.allSatisfy { scalar in
            switch scalar.value {
            case 0x1100 ... 0x11FF, 0x3040 ... 0x30FF, 0x3130 ... 0x318F, 0x3400 ... 0x4DBF, 0x4E00 ... 0x9FFF,
                 0xAC00 ... 0xD7AF, 0xF900 ... 0xFAFF: true
            default: false
            }
        }
    }

    private static func hasTranslatableText(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            CharacterSet.letters.contains(scalar) && scalar.value != 0x30FC
        }
    }

    /// Returns false when a model intentionally replies empty or with only a skip symbol like "-".
    private static func hasOutputContent(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            CharacterSet.alphanumerics.contains(scalar) && scalar.value != 0x30FC
        }
    }

    /// Translates on the slot's own service. A failed request, often a rate limit, is retried after
    /// a short pause instead of leaving the bubble untranslated.
    private func translate(_ model: MangaQuery, worker: Int, mode: TranslationPromptMode) async throws -> String? {
        let slot = translators[worker]
        let messages = mode.translationMessages(text: model.text, from: model.source, to: model.target)
        var attempt = 0
        while true {
            try Task.checkCancellation()
            do {
                let reply = try await OpenAICompatibleClient.complete(
                    service: slot.service, model: slot.model, messages: messages
                )
                try Task.checkCancellation()
                let translated = reply.trimmingCharacters(in: .whitespacesAndNewlines)
                return Self.hasOutputContent(translated) ? translated : nil
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as URLError where error.code == .cancelled {
                try Task.checkCancellation()
                throw ReaderError.translationFailed
            } catch {
                try Task.checkCancellation()
                attempt += 1
                logInfo(
                    "MangaDex: \(slot.service.title) request failed (attempt \(attempt)): \(error.localizedDescription)"
                )
                guard attempt <= 2 else { throw ReaderError.translationFailure(error) }
                try await Task.sleep(for: .milliseconds(attempt == 1 ? 700 : 1800))
            }
        }
    }

    private func recognize(_ image: CGImage) async throws -> OCRResult? {
        do {
            let result = try await ocr.ocr(image, from: source)
            guard !result.mergedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return result
        } catch OCRError.noResult {
            return nil
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ReaderError.ocrFailed
        }
    }

    private func isChapterHeading(_ text: String) -> Bool {
        let western = #"(?:chapter|capítulo|chapitre|capitolo|kapitel|episode|ep\.|ch\.)\s*[0-9SGBIOZ]"#
        let eastAsian = #"第\s*[\p{N}零一二三四五六七八九十百]+\s*[話话章回]"#
        return text.range(
            of: #"^\s*(?:"# + western + "|" + eastAsian + ")",
            options: [.regularExpression, .caseInsensitive]
        ) != nil
    }

    private func normalizedChapterNumber(in text: String) -> String {
        // Only normalize lookalike letters in the numeric field of an explicitly labeled chapter.
        let numberField = #"(?i)^\s*(?:chapter|ch\.)\s+([0-9SGBIOZ]{1,3})(?=\s*[:：])"#
        guard let pattern = try? NSRegularExpression(pattern: numberField),
              let match = pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return text }
        let digits: [Character: Character] = ["S": "5", "G": "6", "B": "8", "I": "1", "O": "0", "Z": "2"]
        let number = String(text[range].uppercased().map { digits[$0] ?? $0 })
        return text.replacingCharacters(in: range, with: number)
    }
}

// MARK: - ReaderError

enum ReaderError: LocalizedError, Equatable {
    case wrongPage, browser, chromeJavaScriptDisabled, automationDenied, noImages, noTranslator,
         noBubbles, pageChanged, cancelled, service, bubbleDetectionFailed, noOCRText, ocrFailed, translationFailed,
         ocrUnavailable, translatorUnavailable, promptUnavailable, deepLRateLimited
    /// A translation request that kept failing, with what the user can do about it.
    case translationRefused(String)

    // MARK: Internal

    var errorDescription: String? {
        switch self {
        case .wrongPage: String(localized: "mangadex.translation.wrong_page")
        case .browser: String(localized: "mangadex.translation.browser_error")
        case .chromeJavaScriptDisabled: String(localized: "mangadex.translation.browser_permission")
        case .automationDenied: String(localized: "mangadex.translation.automation_denied")
        case .noImages: String(localized: "mangadex.translation.no_images")
        case .noTranslator: String(localized: "mangadex.translation.no_translator")
        case .noBubbles: String(localized: "mangadex.translation.no_bubbles")
        case .pageChanged: String(localized: "mangadex.translation.page_changed")
        case .cancelled: nil
        case .service: String(localized: "mangadex.translation.service_error")
        case .bubbleDetectionFailed: String(localized: "mangadex.translation.bubble_detection_failed")
        case .noOCRText: String(localized: "mangadex.translation.no_ocr_text")
        case .ocrFailed: String(localized: "mangadex.translation.ocr_failed")
        case .translationFailed: String(localized: "mangadex.translation.service_failed")
        case .ocrUnavailable: String(localized: "mangadex.translation.ocr_unavailable")
        case .translatorUnavailable: String(localized: "mangadex.translation.translator_unavailable")
        case .promptUnavailable: String(localized: "mangadex.translation.prompt_unavailable")
        case .deepLRateLimited: String(localized: "service.deepl.error.rate_limited")
        case let .translationRefused(message): message
        }
    }

    /// Why a translation request failed, in words the user can act on: a rate limit, a refused key or
    /// quota, no network; otherwise the service's own message.
    static func translationFailure(_ error: Error) -> ReaderError {
        let service = error as? TranslationServiceError
        if case .missingKey? = service {
            return .translationRefused(String(localized: "mangadex.translation.service_failed_rejected"))
        }
        let urlCodes: Set<URLError.Code> = [
            .timedOut, .notConnectedToInternet, .networkConnectionLost, .cannotFindHost,
            .cannotConnectToHost, .dnsLookupFailed, .secureConnectionFailed,
        ]
        if (error as? URLError).map({ urlCodes.contains($0.code) }) == true {
            return .translationRefused(String(localized: "mangadex.translation.service_failed_network"))
        }
        if case let .http(code, _)? = service {
            if code == 429 {
                return .translationRefused(String(localized: "mangadex.translation.service_failed_rate_limited"))
            }
            if code == 401 || code == 402 || code == 403 {
                return .translationRefused(String(localized: "mangadex.translation.service_failed_rejected"))
            }
        }
        let detail = error.localizedDescription
        let text = detail.lowercased()
        let has = { (words: [String]) in words.contains { text.contains($0) } }
        if has(["rate limit", "rate_limit", "too many requests"]) {
            return .translationRefused(String(localized: "mangadex.translation.service_failed_rate_limited"))
        }
        if has(["invalid api key", "invalid_api_key", "incorrect api key", "quota", "insufficient", "余额", "额度"]) {
            return .translationRefused(String(localized: "mangadex.translation.service_failed_rejected"))
        }
        let reason = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reason.isEmpty else { return .translationFailed }
        let short = reason.count > 90 ? String(reason.prefix(90)) + "…" : reason
        return .translationRefused(String(
            format: String(localized: "mangadex.translation.service_failed_reason %@"),
            short
        ))
    }
}

// MARK: - Capture

private struct Capture: Decodable {
    let state: String
    let pages: [Page]?
    let series: String?
}

// MARK: - PageScan

/// One page of a locate pass, read and detected concurrently with the others.
private enum PageScan {
    case unavailable
    case selected(MangaTextRegion?, MangaErasure?)
    case detected([MangaTextRegion], [MangaErasure?])
    case detectionFailed
}

// MARK: - ReaderAction

private enum ReaderAction: String {
    case translate = "begin"
    case manual
    case pageTurn = "auto"
    case pretranslate
    case loadMangaDexPages
    case selectOCR
    case selectTranslator
    case chooseModel
}

// MARK: - ModelMenuRequest

private struct ModelMenuRequest: Encodable {
    let token: String
    let action: String
    let items: [ModelMenuItem]
    let search: [String: String]
}

// MARK: - ModelMenuItem

private struct ModelMenuItem: Encodable {
    let key: String
    let title: String
    let checked: Bool
    let enabled: Bool
    let indent: Bool
    let separator: Bool
    /// Items of one section ("language") share a scrolling box with a search field above it.
    var section: String?
    /// Words the search matches besides the title.
    var search: String?
}

// MARK: - ModelSelection

private enum ModelSelection {
    case ocr(String)
    case translation(service: String, model: String?)
    case language(String)
}

// MARK: - LanguageTally

/// The languages the bubbles of one translation were read as, each weighted by its letters.
private final class LanguageTally: @unchecked Sendable {
    // MARK: Internal

    var top: Language? { top(atLeast: 0) }

    func top(atLeast letters: Int) -> Language? {
        lock.withLock {
            guard let best = counts.max(by: { $0.value < $1.value }), best.value >= letters else { return nil }
            return best.key
        }
    }

    func add(_ language: Language, letters: Int) {
        guard language != .auto else { return }
        lock.withLock { counts[language, default: 0] += max(1, letters) }
    }

    // MARK: Private

    private let lock = NSLock()
    private var counts: [Language: Int] = [:]
}

// MARK: - ReaderRequest

private struct ReaderRequest: Encodable {
    let token: String
    let route: String
    let manual: Bool
    let automatic: Bool
    let pretranslation: Bool
}

// MARK: - ReaderFinish

private struct ReaderFinish: Encodable {
    let token: String
    let cancelled: Bool
    let pause: Bool
}

// MARK: - ReaderProgress

private struct ReaderProgress: Encodable {
    let token: String
    let text: String
    let completed: Int
    let total: Int
    var activeRegions: [String] = []
    var finishedRegions: [String] = []
    var skippedRegions: [String] = []
    var overlay: Overlay?
}

// MARK: - PreparedQuery

@MainActor
private final class PreparedQuery {
    // MARK: Lifecycle

    init(_ model: MangaQuery) {
        self.model = model
    }

    // MARK: Internal

    let model: MangaQuery
}

// MARK: - TranslationEvent

private enum TranslationEvent {
    case recognized(index: Int, result: Result<PreparedQuery?, ReaderError>)
    case translated(index: Int, worker: Int, result: Result<String?, ReaderError>)
    case translatedBatch(
        items: [(index: Int, query: PreparedQuery)],
        worker: Int,
        result: Result<[String?]?, ReaderError>
    )
}

// MARK: - TranslationTiming

/// Per-request durations of one translation pass, for the timing log.
@MainActor
private final class TranslationTiming {
    var ocr: [Int] = []
    var api: [Int] = []

    var summary: String {
        func describe(_ values: [Int]) -> String {
            guard !values.isEmpty else { return "none" }
            let sorted = values.sorted()
            return "n=\(sorted.count) median=\(sorted[sorted.count / 2]) max=\(sorted.last ?? 0) total=\(sorted.reduce(0, +)) ms"
        }
        return "OCR \(describe(ocr)); API \(describe(api))"
    }
}

// MARK: - TranslationBatch

private struct TranslationBatch {
    // MARK: Lifecycle

    init(regions: [LocatedRegion], failure: ReaderError?) {
        self.regions = regions
        self.failure = failure
    }

    // MARK: Internal

    var active = Set<Int>()
    private(set) var failure: ReaderError?

    private(set) var translatedCount = 0

    mutating func finish(_ index: Int, with result: Result<String?, ReaderError>) -> Overlay? {
        active.remove(index)
        finished.insert(index)
        let item = regions[index]
        switch result {
        case let .success(text?):
            translatedCount += 1
            return Overlay(
                id: item.id,
                order: index,
                page: item.page,
                region: item.region,
                text: text,
                erasure: item.erasure
            )
        case .success(nil):
            skipped.insert(index)
        case let .failure(error):
            logInfo("MangaDex: page \(item.page + 1), region \(index + 1): \(error)")
            if failure != .deepLRateLimited { failure = error }
        }
        return nil
    }

    func progress(token: String, message: String, overlay: Overlay? = nil) -> ReaderProgress {
        ReaderProgress(
            token: token, text: message, completed: finished.count, total: regions.count,
            activeRegions: active.sorted().map { regions[$0].id },
            finishedRegions: finished.sorted().map { regions[$0].id },
            skippedRegions: skipped.sorted().map { regions[$0].id },
            overlay: overlay
        )
    }

    // MARK: Private

    private let regions: [LocatedRegion]
    private var finished = Set<Int>()
    private var skipped = Set<Int>()
}

// MARK: - LocatedPreview

private struct LocatedPreview: Encodable {
    struct Region: Encodable {
        let id: String
        let page: Int
        let area: ReaderArea
        let layout: ReaderArea
        let masks: [ReaderArea]
    }

    let token: String
    let emptyPages: [Int]
    let regions: [Region]
}

// MARK: - LocatedRegion

private struct LocatedRegion {
    let id: String
    let page: Int
    let region: MangaTextRegion
    var erasure: MangaErasure?
}

// MARK: - ReaderTranslation

private struct ReaderTranslation {
    let tab: ReaderTab
    let token: String
    let regions: [LocatedRegion]
    let failure: ReaderError?
}

// MARK: - Page

private struct Page: Decodable {
    // MARK: Internal

    struct RetryRegion: Decodable {
        let area: ReaderArea
        let masks: [ReaderArea]
    }

    let index: Int
    let source: String
    let chunks: Int
    let crop: ReaderArea?
    let owned: ReaderArea?
    let retry: RetryRegion?
    let mangaDexPage: Int?

    func selectedRegion(in image: CGImage) throws -> MangaTextRegion {
        let prepared = MangaTextDetector().preparedOCRImage(image)
        if let retry {
            let masks = retry.masks.compactMap(\.unitRect)
            guard let area = retry.area.unitRect, !masks.isEmpty, masks.count == retry.masks.count else {
                throw ReaderError.pageChanged
            }
            // Use the original rectangle like screenshot OCR. Retain the detector's erasure
            // and typesetting coordinates so a retry does not cover nearby artwork.
            return MangaTextRegion(crop: image, fallbackCrop: prepared, textArea: area, masks: masks, kind: .narration)
        }
        let area = CGRect(x: 0, y: 0, width: 1, height: 1)
        return MangaTextRegion(crop: prepared, fallbackCrop: image, textArea: area, masks: [area], kind: .narration)
    }

    func owns(_ region: MangaTextRegion) -> Bool {
        guard let owned = owned?.unitRect else { return true }
        let center = CGPoint(x: region.selectionArea.midX, y: region.selectionArea.midY)
        return owned.contains(center)
    }

    @MainActor
    func image(in tab: ReaderTab, token: String, mangaDexPages: MangaDexChapterPages?) async throws -> CGImage {
        let data: Data
        if let mangaDexPage {
            guard let mangaDexPages else { throw ReaderError.noImages }
            data = try await mangaDexPages.imageData(page: mangaDexPage)
        } else if chunks == 0 {
            guard let sourceURL = URL(string: source),
                  sourceURL.scheme == "https" || (sourceURL.scheme == "http" && tab.url.scheme == "http")
            else { throw ReaderError.noImages }
            let referrer = tab.origin + "/"
            var request = URLRequest(url: sourceURL, timeoutInterval: 10)
            request.setValue(referrer, forHTTPHeaderField: "Referer")
            data = try await HTTP.data(for: request, followRedirects: true)
        } else {
            guard (1 ... 16).contains(chunks) else { throw ReaderError.noImages }
            var base64 = ""
            for part in 0 ..< chunks {
                try Task.checkCancellation()
                let chunk = try await tab.call("chunk", Chunk(token: token, index: index, part: part))
                guard !chunk.isEmpty else { throw ReaderError.pageChanged }
                base64 += chunk
            }
            guard let decoded = Data(base64Encoded: base64) else { throw ReaderError.noImages }
            data = decoded
        }

        let decoding = Task.detached(priority: Task.currentPriority) {
            try Task.checkCancellation()
            return try decodedImage(from: data)
        }
        return try await withTaskCancellationHandler {
            try await decoding.value
        } onCancel: {
            decoding.cancel()
        }
    }

    // MARK: Private

    private struct Chunk: Encodable {
        let token: String
        let index: Int
        let part: Int
    }

    private func decodedImage(from data: Data) throws -> CGImage {
        guard let imageSource = CGImageSourceCreateWithData(data as CFData, nil) else { throw ReaderError.noImages }
        if chunks == 0, let crop = crop?.unitRect {
            guard let original = CGImageSourceCreateImageAtIndex(imageSource, 0, nil)
            else { throw ReaderError.noImages }
            let width = CGFloat(original.width), height = CGFloat(original.height)
            let rect = CGRect(
                x: crop.minX * width,
                y: crop.minY * height,
                width: crop.width * width,
                height: crop.height * height
            )
            guard let image = original.cropping(to: rect.integral) else { throw ReaderError.noImages }
            return image
        }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 2_200,
        ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, options)
        else { throw ReaderError.noImages }
        return image
    }
}

// MARK: - Overlay

private struct Overlay: Encodable {
    // MARK: Lifecycle

    init(id: String, order: Int, page: Int, region: MangaTextRegion, text: String, erasure: MangaErasure? = nil) {
        self.id = id
        self.order = order
        self.page = page
        self.area = ReaderArea(region.textArea)
        self.masks = region.masks.map(ReaderArea.init)
        self.text = text
        self.patch = erasure?.patch.map { Patch(src: $0, area: ReaderArea(erasure?.patchArea ?? .zero)) }
        self.shape = erasure?.shape.map { Shape(area: ReaderArea($0.area), rows: $0.rows) }
    }

    // MARK: Internal

    struct Patch: Encodable {
        let src: String
        let area: ReaderArea
    }

    struct Shape: Encodable {
        let area: ReaderArea
        let rows: [[Double]]
    }

    let id: String
    let order: Int
    let page: Int
    let area: ReaderArea
    let masks: [ReaderArea]
    let text: String
    /// The original lettering painted over with the page's own background, in place of white masks.
    let patch: Patch?
    /// The usable inside of a white bubble, for laying the translation out to its outline.
    let shape: Shape?
}

// MARK: - ReaderArea

private struct ReaderArea: Codable {
    // MARK: Lifecycle

    init(_ rect: CGRect) {
        self.x = rect.minX
        self.y = rect.minY
        self.width = rect.width
        self.height = rect.height
    }

    // MARK: Internal

    let x: CGFloat
    let y: CGFloat
    let width: CGFloat
    let height: CGFloat

    var unitRect: CGRect? {
        guard [x, y, width, height].allSatisfy(\.isFinite),
              x >= 0, y >= 0, width > 0, height > 0, x + width <= 1.000_001, y + height <= 1.000_001
        else { return nil }
        return CGRect(x: x, y: y, width: width, height: height).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    }
}

// MARK: - ReaderTab + Progress

extension ReaderTab {
    fileprivate func report(_ progress: ReaderProgress) async throws {
        let state = try await call("progress", progress)
        if state == "cancelled" { throw ReaderError.cancelled }
        guard state == "ok" else { throw ReaderError.pageChanged }
    }
}

// MARK: - Notification.Name

extension Notification.Name {
    /// The reader's OCR or translation menu changed a setting.
    static let mangaModelChoiceDidChange = Notification.Name("YMMangaModelChoiceDidChange")
}
