//
//  MangaWindowTranslation.swift
//  Easydict
//
//  Translates what the front window shows, for manga sites whose pages the reader cannot find as
//  images (canvas viewers, protected pages): the window's page area is captured from the screen, its
//  bubbles found, read and translated as the reader does, and the translations laid over the window.
//

import AppKit
import ApplicationServices
import ScreenCaptureKit

// MARK: - MangaWindowTranslation

@MainActor
final class MangaWindowTranslation {
    // MARK: Internal

    static let shared = MangaWindowTranslation()

    func start() {
        task?.cancel()
        overlay?.close()
        task = Task { await run() }
    }

    // MARK: Private

    private enum Failure: LocalizedError {
        case noWindow, permission, noText

        // MARK: Internal

        var errorDescription: String? {
            switch self {
            case .noWindow: String(localized: "mangadex.window.no_window")
            case .permission: String(localized: "mangadex.window.screen_permission")
            case .noText: String(localized: "mangadex.window.no_text")
            }
        }
    }

    private var task: Task<(), Never>?
    private var overlay: MangaWindowOverlay?
    private var models: MangaTextDetector.Models?
    private var releaseModels: Task<(), Never>?

    private func run() async {
        guard let area = Self.frontWindowPage() else {
            NSSound.beep()
            return
        }
        let overlay = MangaWindowOverlay(area: area)
        self.overlay = overlay
        overlay.onClose = { [weak self, weak overlay] in
            guard let self, self.overlay === overlay else { return }
            task?.cancel()
            self.overlay = nil
        }
        do {
            let image = try await Self.capture(area)
            overlay.show()
            overlay.status(String(localized: "mangadex.review.scanning"))
            try await translate(image, into: overlay)
        } catch is CancellationError {
        } catch {
            overlay.show()
            overlay.status(error.localizedDescription, closesAfter: 4)
        }
        scheduleModelRelease()
    }

    private func translate(_ image: CGImage, into overlay: MangaWindowOverlay) async throws {
        releaseModels?.cancel()
        let models = models ?? MangaTextDetector.Models()
        self.models = models
        let detection = Task.detached(priority: .userInitiated) {
            try MangaTextDetector().regions(in: image, models: models).map {
                ($0, MangaTextEraser.erasure(for: $0, in: image))
            }
        }
        let found = try await withTaskCancellationHandler { try await detection.value } onCancel: { detection.cancel() }
        try Task.checkCancellation()
        guard !found.isEmpty else { throw Failure.noText }

        let settings = try TranslationSettings(regionCount: found.count, series: nil)
        overlay.status(String(localized: "mangadex.review.recognizing"))
        var queries: [Int: QueryModel] = [:]
        try await withThrowingTaskGroup(of: (Int, QueryModel?).self) { group in
            var next = 0
            func read() {
                let index = next
                next += 1
                group.addTask { @MainActor in
                    let query = try await settings.recognize(found[index].0)
                    return (index, query)
                }
            }
            for _ in 0 ..< min(settings.usesLocalOCR ? 4 : 1, found.count) { read() }
            while let (index, query) = try await group.next() {
                queries[index] = query
                if next < found.count { read() }
            }
        }
        let order = queries.keys.sorted()
        guard !order.isEmpty else { throw Failure.noText }

        overlay.status(String(localized: "mangadex.review.translating"))
        let size = min(
            TranslationSettings.batchLimit,
            max(1, (order.count + settings.translators.count - 1) / settings.translators.count)
        )
        var groups = stride(from: 0, to: order.count, by: size).map { Array(order[$0 ..< min($0 + size, order.count)]) }
        var failure: Error?
        var shown = 0
        typealias Reply = (worker: Int, group: [Int], result: Result<[String?], Error>)
        try await withThrowingTaskGroup(of: Reply.self) { tasks in
            func send(on worker: Int) {
                guard !groups.isEmpty else { return }
                let group = groups.removeFirst()
                let models = group.compactMap { queries[$0] }
                let others = order.filter { !group.contains($0) }.compactMap { queries[$0]?.inputText }
                let page = MangaPagePrompt.context(others, for: models.map(\.inputText))
                tasks.addTask { @MainActor in
                    do {
                        var replies: [String?]?
                        if settings.canBatch(worker: worker) {
                            replies = try await settings.translateBatch(
                                models,
                                page: page,
                                asksNames: false,
                                worker: worker
                            )
                        }
                        if replies == nil {
                            var single: [String?] = []
                            for model in models { try single.append(await settings.translate(model, worker: worker)) }
                            replies = single
                        }
                        return (worker, group, .success(replies ?? []))
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        return (worker, group, .failure(error))
                    }
                }
            }
            for worker in settings.translators.indices { send(on: worker) }
            while let (worker, group, result) = try await tasks.next() {
                switch result {
                case let .success(replies):
                    for (index, reply) in zip(group, replies) {
                        guard let reply, !reply.isEmpty else { continue }
                        overlay.add(found[index].0, erasure: found[index].1, text: reply, in: image)
                        shown += 1
                    }
                case let .failure(error):
                    failure = failure ?? error
                }
                send(on: worker)
            }
        }
        if shown == 0 { throw failure.map { ReaderError.translationFailure($0) } ?? Failure.noText }
        let finished = failure == nil ? String(localized: "mangadex.window.done")
            : String(localized: "mangadex.translation.partial")
        overlay.status([settings.fallback.note, finished].compactMap { $0 }.joined(separator: " "), closesAfter: 3)
    }

    private func scheduleModelRelease() {
        releaseModels?.cancel()
        releaseModels = Task { [weak self] in
            try? await Task.sleep(for: .seconds(120))
            guard !Task.isCancelled else { return }
            self?.models = nil
        }
    }
}

// MARK: - Finding and capturing the window

extension MangaWindowTranslation {
    /// The page area of the frontmost window of another app, in screen points from the top left of the
    /// main display: a browser's web area when Accessibility shows it, else what lies below its tab strip
    /// and toolbars, else the whole window.
    fileprivate static func frontWindowPage() -> CGRect? {
        let own = ProcessInfo.processInfo.processIdentifier
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        let front = list.first { info in
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != own,
                  let bounds = (info[kCGWindowBounds as String] as? NSDictionary)
                      .flatMap({ CGRect(dictionaryRepresentation: $0) })
            else { return false }
            return bounds.width > 200 && bounds.height > 200 && (info[kCGWindowAlpha as String] as? Double ?? 1) > 0
        }
        guard let front, let pid = front[kCGWindowOwnerPID as String] as? pid_t,
              let bounds = (front[kCGWindowBounds as String] as? NSDictionary)
                  .flatMap({ CGRect(dictionaryRepresentation: $0) })
        else { return nil }

        let app = AXUIElementCreateApplication(pid)
        let windows = (value(app, kAXWindowsAttribute) as? [AXUIElement]) ?? []
        guard let window = windows.min(by: {
            distance(frame(of: $0), bounds) < distance(frame(of: $1), bounds)
        }), distance(frame(of: window), bounds) < 40 else { return bounds }

        var queue: [(AXUIElement, Int)] = [(window, 0)]
        var visited = 0
        var webAreas: [CGRect] = []
        var barsBottom = bounds.minY
        while !queue.isEmpty, visited < 2500 {
            let (element, depth) = queue.removeFirst()
            visited += 1
            let role = value(element, kAXRoleAttribute) as? String
            if role == "AXWebArea" {
                if let area = frame(of: element)?.intersection(bounds), area.width > 120, area.height > 120 {
                    webAreas.append(area)
                }
                continue // a page's own elements are not looked through
            }
            if role == kAXToolbarRole || role == kAXTabGroupRole, let bar = frame(of: element),
               bar.minY < bounds.minY + bounds.height * 0.3, bar.width > bounds.width * 0.5 {
                barsBottom = max(barsBottom, bar.maxY)
            }
            if depth < 30, let children = value(element, kAXChildrenAttribute) as? [AXUIElement] {
                queue += children.map { ($0, depth + 1) }
            }
        }
        if let page = webAreas.max(by: { $0.width * $0.height < $1.width * $1.height }) { return page }
        let below = CGRect(x: bounds.minX, y: barsBottom, width: bounds.width, height: bounds.maxY - barsBottom)
        return below.height > 120 ? below : bounds
    }

    /// The area as it is on screen now, at the display's pixel scale (without this app's windows on macOS 14).
    fileprivate static func capture(_ area: CGRect) async throws -> CGImage {
        guard CGPreflightScreenCaptureAccess() else {
            CGRequestScreenCaptureAccess()
            throw Failure.permission
        }
        guard #available(macOS 14.0, *) else {
            let image: NSImage? = await withCheckedContinuation { continuation in
                Screencapture().takeScreenshot(of: area) { continuation.resume(returning: $0) }
            }
            guard let image = image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
            else { throw Failure.noWindow }
            return image
        }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let center = CGPoint(x: area.midX, y: area.midY)
        guard let display = content.displays.first(where: { $0.frame.contains(center) }) ?? content.displays.first
        else { throw Failure.noWindow }
        let own = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
        let source = area.intersection(display.frame).offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
        guard source.width > 1, source.height > 1 else { throw Failure.noWindow }
        let configuration = SCStreamConfiguration()
        let scale = CGFloat(filter.pointPixelScale)
        configuration.sourceRect = source
        configuration.width = Int((source.width * scale).rounded())
        configuration.height = Int((source.height * scale).rounded())
        configuration.showsCursor = false
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
    }

    private static func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var result: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &result) == .success ? result : nil
    }

    private static func frame(of element: AXUIElement) -> CGRect? {
        guard let position = value(element, kAXPositionAttribute), let size = value(element, kAXSizeAttribute),
              CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID()
        else { return nil }
        var origin = CGPoint.zero, extent = CGSize.zero
        // swiftlint:disable:next force_cast
        AXValueGetValue(position as! AXValue, .cgPoint, &origin)
        // swiftlint:disable:next force_cast
        AXValueGetValue(size as! AXValue, .cgSize, &extent)
        return CGRect(origin: origin, size: extent)
    }

    private static func distance(_ frame: CGRect?, _ bounds: CGRect) -> CGFloat {
        guard let frame else { return .greatestFiniteMagnitude }
        return abs(frame.minX - bounds.minX) + abs(frame.minY - bounds.minY)
            + abs(frame.width - bounds.width) + abs(frame.height - bounds.height)
    }
}
