//
//  Copyright © 2026 izual. All rights reserved.
//

import AppKit
import CryptoKit
import Defaults
import Foundation

extension ServiceType {
    /// A downloaded on-device OCR model; the service id is `LocalOCR#<model>`.
    static let localOCR = ServiceType(rawValue: "LocalOCR")
}

extension Notification.Name {
    /// Posted on the main thread when a local model is downloaded or deleted, or the switcher set changes.
    static let ocrModesDidChange = Notification.Name("YMOCRModesDidChange")
}

extension Defaults.Keys {
    /// OCR service ids offered by the query window's OCR switcher.
    static let ocrSwitcherServiceIDs = Key<[String]>("YMOCRSwitcherServiceIDs", default: [])
}

// MARK: - LocalOCRModel

/// On-device OCR models. Files are pinned to a Hugging Face commit and checked by SHA-256.
/// The general model also ships inside the app (see `bundledDirectory`); the others are downloaded.
enum LocalOCRModel: String, CaseIterable, Identifiable {
    case general = "paddle-general"
    case manga

    // MARK: Lifecycle

    init?(serviceID: String) {
        let prefix = ServiceType.localOCR.rawValue + "#"
        guard serviceID.hasPrefix(prefix) else { return nil }
        self.init(rawValue: String(serviceID.dropFirst(prefix.count)))
    }

    // MARK: Internal

    struct File {
        let name: String
        let url: URL
        let size: Int64
        let sha256: String
    }

    var id: String { rawValue }

    var serviceID: String { "\(ServiceType.localOCR.rawValue)#\(rawValue)" }

    var title: String {
        switch self {
        case .general: String(localized: "local_ocr.general.title")
        case .manga: String(localized: "local_ocr.manga.title")
        }
    }

    /// Short name for the query window switcher.
    var shortTitle: String {
        switch self {
        case .general: String(localized: "local_ocr.general.short")
        case .manga: String(localized: "local_ocr.manga.short")
        }
    }

    var subtitle: String {
        switch self {
        case .general: String(localized: "local_ocr.general.subtitle")
        case .manga: String(localized: "local_ocr.manga.subtitle")
        }
    }

    var files: [File] {
        switch self {
        case .general:
            let base = "https://huggingface.co/PaddlePaddle/PP-OCRv5_mobile_rec_onnx/resolve/ed152b8b495f84de93cda5709d768548a9127622/"
            let detBase = "https://huggingface.co/PaddlePaddle/PP-OCRv5_mobile_det_onnx/resolve/e6f4fa85f00e168c862bc462aebca69eef9b3d3d/"
            return [
                File(
                    name: "inference.onnx", url: URL(string: base + "inference.onnx")!, size: 16_534_782,
                    sha256: "da72dc72ca4dc220df0dfde68c1dedc31c58d3e76a25871122e5056227d50092"
                ),
                File(
                    name: "inference.yml", url: URL(string: base + "inference.yml")!, size: 148_345,
                    sha256: "5dfeb2777f6d0db8177d8128a8acfcf6e6276dc4ac73ea3bf0dc06d6a5e85d8e"
                ),
                // PP-OCRv5 mobile text detection, saved as det.onnx next to the recognizer.
                File(
                    name: "det.onnx", url: URL(string: detBase + "inference.onnx")!, size: 4_826_518,
                    sha256: "a431985659dc921974177a95adcfbb90fd9e51989a5e04d70d0b75f597b6e61d"
                ),
            ]
        case .manga:
            let base = "https://huggingface.co/muscgab/manga-ocr-charspot-small/resolve/72ca29202673880ca9c67b1c02c107535be4472b/"
            return [
                File(
                    name: "model.onnx", url: URL(string: base + "model.onnx")!, size: 43_992_111,
                    sha256: "05fb79760f8e3dbc989b61f23a34c46b511818a2166573ce7e41d994f4403843"
                ),
                File(
                    name: "vocab.json", url: URL(string: base + "vocab.json")!, size: 62244,
                    sha256: "9f72fc7852b1432bcb61b3b94b2e4cd8abef52b01e9051550a6a3070e2b314d5"
                ),
                File(
                    name: "config.json", url: URL(string: base + "config.json")!, size: 645,
                    sha256: "fbab49bfbfee9e9fee22e74288202a7928e268e9b03de185aa9e206614b0a65c"
                ),
            ]
        }
    }

    var totalSize: Int64 { files.reduce(0) { $0 + $1.size } }

    /// Where the files are read from: the copy shipped in the app, else the downloaded one.
    var directory: URL {
        bundledDirectory ?? downloadDirectory
    }

    /// Where a downloaded copy lives (Application Support).
    var downloadDirectory: URL {
        LocalOCRModelStore.rootDirectory.appendingPathComponent(rawValue)
    }

    /// The copy shipped in the app's Resources (`LocalOCRModels/<model>`), if the build bundled it.
    /// Only the general model is bundled, so OCR works offline right after install.
    var bundledDirectory: URL? {
        self == .general ? Self.bundledGeneralDirectory : nil
    }

    var isBundled: Bool {
        bundledDirectory != nil
    }

    var isDownloaded: Bool {
        isBundled || hasAllFiles(in: downloadDirectory)
    }

    // MARK: Private

    /// The app bundle does not change while running, so it is checked once.
    private static let bundledGeneralDirectory: URL? = {
        guard let folder = Bundle.main.resourceURL?.appendingPathComponent("LocalOCRModels")
            .appendingPathComponent(LocalOCRModel.general.rawValue),
            LocalOCRModel.general.hasAllFiles(in: folder) else { return nil }
        return folder
    }()

    private func hasAllFiles(in folder: URL) -> Bool {
        files.allSatisfy { FileManager.default.fileExists(atPath: folder.appendingPathComponent($0.name).path) }
    }
}

extension LocalOCRModel {
    private static let defaultOCRMigratedKey = "YMDefaultOCRLocalGeneralMigrated"

    /// The OCR service used when none is chosen or the chosen one is gone: the local general model,
    /// or Apple's recognizer when the model cannot run (no ONNX Runtime in the build).
    static var defaultOCRServiceID: String {
        let general = LocalOCRModel.general.serviceID
        return DetectManager.isUsableOCRService(general) ? general : ServiceType.apple.rawValue
    }

    /// Once per install: users still on Apple's recognizer (the old default) move to the local
    /// general model; the choice is also written out so it no longer depends on the default value.
    static func migrateDefaultOCRServiceIfNeeded() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: defaultOCRMigratedKey) else { return }
        defaults.set(true, forKey: defaultOCRMigratedKey)
        let stored = defaults.string(forKey: Defaults.Keys.ocrServiceID.name)
        guard stored == nil || stored == ServiceType.apple.rawValue else { return }
        let general = LocalOCRModel.general.serviceID
        Defaults[.ocrServiceID] = general
        TranslationPromptModeStore.syncWithOCRServiceChange(to: general)
        logInfo("Default OCR service set to the local general model")
    }
}

// MARK: - LocalOCRModelStore

/// Downloads (with progress), verifies and deletes local OCR models, and owns their engines.
@MainActor
final class LocalOCRModelStore: ObservableObject {
    // MARK: Lifecycle

    private init() {
        for model in LocalOCRModel.allCases {
            states[model] = model.isDownloaded ? .downloaded : .notDownloaded
        }
    }

    // MARK: Internal

    enum State: Equatable {
        case notDownloaded
        case downloading(Double)
        case downloaded
        case failed(String)
    }

    static let shared = LocalOCRModelStore()

    nonisolated static let rootDirectory = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent(Bundle.main.bundleIdentifier ?? "com.ymtranslate.app")
        .appendingPathComponent("LocalOCRModels")

    @Published private(set) var states: [LocalOCRModel: State] = [:]

    func state(of model: LocalOCRModel) -> State {
        states[model] ?? .notDownloaded
    }

    func download(_ model: LocalOCRModel) {
        guard EZOnnxSession.isRuntimeAvailable(), downloads[model] == nil else { return }
        let downloadID = UUID()
        states[model] = .downloading(0)
        let task = Task {
            do {
                try await fetch(model, downloadID: downloadID)
                states[model] = .downloaded
                OCRModeSwitcher.add(model.serviceID)
                logInfo("Downloaded local OCR model \(model.rawValue)")
            } catch is CancellationError {
                states[model] = .notDownloaded
            } catch let error as URLError where error.code == .cancelled {
                states[model] = .notDownloaded
            } catch {
                states[model] = .failed(error.localizedDescription)
                logError("Local OCR model download failed: \(error)")
            }
            downloads[model] = nil
            NotificationCenter.default.post(name: .ocrModesDidChange, object: nil)
        }
        downloads[model] = (downloadID, task)
    }

    func cancelDownload(_ model: LocalOCRModel) {
        downloads[model]?.task.cancel()
    }

    /// Deletes the model files and every selection that uses the model.
    func delete(_ model: LocalOCRModel) {
        cancelDownload(model)
        try? FileManager.default.removeItem(at: model.downloadDirectory)
        LocalOCRService.discardEngine(for: model)
        // The copy shipped in the app stays usable.
        guard !model.isBundled else {
            states[model] = .downloaded
            NotificationCenter.default.post(name: .ocrModesDidChange, object: nil)
            return
        }
        states[model] = .notDownloaded
        OCRModeSwitcher.remove(model.serviceID)
        logInfo("Deleted local OCR model \(model.rawValue)")
        NotificationCenter.default.post(name: .ocrModesDidChange, object: nil)
    }

    // MARK: Private

    private var downloads: [LocalOCRModel: (id: UUID, task: Task<(), Never>)] = [:]

    private nonisolated static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Downloads `url` to `destination`, reporting bytes received.
    ///
    /// Progress is read from the task's `countOfBytesReceived`: the async `download(from:delegate:)`
    /// does not call a task delegate's `didWriteData`, so the bar would stay at 0%.
    private nonisolated static func downloadFile(
        _ url: URL, to destination: URL, onProgress: @escaping @Sendable (Int64) -> ()
    ) async throws {
        let holder = DownloadTaskHolder()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<(), Error>) in
                let task = URLSession.shared.downloadTask(with: url) { temporary, response, error in
                    do {
                        if let error { throw error }
                        if let http = response as? HTTPURLResponse, !(200 ... 299).contains(http.statusCode) {
                            throw LocalOCRError(message: "HTTP \(http.statusCode): \(url.lastPathComponent)")
                        }
                        guard let temporary else { throw URLError(.badServerResponse) }
                        // The temporary file is deleted when this handler returns.
                        try? FileManager.default.removeItem(at: destination)
                        try FileManager.default.moveItem(at: temporary, to: destination)
                        continuation.resume()
                    } catch {
                        continuation.resume(throwing: error)
                    }
                    holder.finish()
                }
                holder.start(task, onProgress: onProgress)
            }
        } onCancel: {
            holder.cancel()
        }
    }

    /// Downloads every file into a staging folder, verifies it, then moves the folder into place.
    private func fetch(_ model: LocalOCRModel, downloadID: UUID) async throws {
        let fileManager = FileManager.default
        let staging = Self.rootDirectory.appendingPathComponent(".\(model.rawValue)-\(UUID().uuidString)")
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: staging) }

        var completed: Int64 = 0
        let total = Double(model.totalSize)
        for file in model.files {
            try Task.checkCancellation()
            let base = completed
            let destination = staging.appendingPathComponent(file.name)
            try await Self.downloadFile(file.url, to: destination) { [weak self] received in
                Task { @MainActor in
                    guard let self, self.downloads[model]?.id == downloadID,
                          case let .downloading(shown) = self.states[model] else { return }
                    let fraction = min(1, Double(base + received) / total)
                    // Redraw at most every half percent.
                    if fraction - shown >= 0.005 || fraction >= 1 {
                        self.states[model] = .downloading(fraction)
                    }
                }
            }
            let digest = try await Task.detached { try Self.sha256(of: destination) }.value
            try Task.checkCancellation()
            guard digest == file.sha256 else {
                throw LocalOCRError(message: String(localized: "local_ocr.error.checksum") + " (\(file.name))")
            }
            completed += file.size
        }
        try? fileManager.removeItem(at: model.downloadDirectory)
        try fileManager.moveItem(at: staging, to: model.downloadDirectory)
    }
}

// MARK: - DownloadTaskHolder

/// Owns one download task and its progress observation; cancellation may arrive from any thread.
private final class DownloadTaskHolder: @unchecked Sendable {
    // MARK: Internal

    func start(_ task: URLSessionDownloadTask, onProgress: @escaping @Sendable (Int64) -> ()) {
        lock.lock()
        defer { lock.unlock() }
        self.task = task
        observation = task.observe(\.countOfBytesReceived) { task, _ in
            onProgress(task.countOfBytesReceived)
        }
        if isCancelled {
            task.cancel()
        } else {
            task.resume()
        }
    }

    func cancel() {
        lock.lock()
        defer { lock.unlock() }
        isCancelled = true
        task?.cancel()
    }

    func finish() {
        lock.lock()
        defer { lock.unlock() }
        observation?.invalidate()
        observation = nil
        task = nil
    }

    // MARK: Private

    private let lock = NSLock()
    private var task: URLSessionDownloadTask?
    private var observation: NSKeyValueObservation?
    private var isCancelled = false
}

// MARK: - OCRModeSwitcher

/// The OCR services offered by the query window switcher (chosen with checkboxes in settings).
@objcMembers
final class OCRModeSwitcher: NSObject {
    struct Option {
        let serviceID: String
        let title: String
    }

    /// Selected switcher services that are currently usable, in a stable order (Apple first).
    /// Checks only the selected ids, so it creates a service for each of those at most.
    static var options: [Option] {
        let apple = ServiceType.apple.rawValue
        let selected = Set(Defaults[.ocrSwitcherServiceIDs])
        let ordered = (selected.contains(apple) ? [apple] : []) + selected.subtracting([apple]).sorted()
        return ordered.filter(DetectManager.isUsableOCRService)
            .map { Option(serviceID: $0, title: shortTitle(for: $0)) }
    }

    /// The switcher is shown only when there is something to switch between.
    static var isVisible: Bool {
        options.count >= 2
    }

    static var currentServiceID: String {
        let identifier = Defaults[.ocrServiceID]
        return DetectManager.isUsableOCRService(identifier) ? identifier : LocalOCRModel.defaultOCRServiceID
    }

    static var currentTitle: String {
        shortTitle(for: currentServiceID)
    }

    /// Menu titles and ids for the Objective-C query view.
    static var optionTitles: [String] { options.map(\.title) }
    static var optionServiceIDs: [String] { options.map(\.serviceID) }

    static func shortTitle(for serviceID: String) -> String {
        if serviceID == ServiceType.apple.rawValue {
            return String(localized: "local_ocr.apple.short")
        }
        if let model = LocalOCRModel(serviceID: serviceID) {
            return model.shortTitle
        }
        return QueryServiceFactory.shared.metadata(withTypeId: serviceID)?.title ?? serviceID
    }

    /// Makes `serviceID` the active OCR service; the query window re-recognizes its screenshot.
    static func select(_ serviceID: String, in window: NSWindow?) {
        guard Defaults[.ocrServiceID] != serviceID, DetectManager.isUsableOCRService(serviceID) else { return }
        Defaults[.ocrServiceID] = serviceID
        LocalOCRService.discardCachedEngine(except: serviceID)
        TranslationPromptModeStore.syncWithOCRServiceChange(to: serviceID)
        NotificationCenter.default.post(name: .ocrModesDidChange, object: window)
    }

    static func add(_ serviceID: String) {
        var ids = Defaults[.ocrSwitcherServiceIDs]
        if ids.isEmpty {
            ids = [ServiceType.apple.rawValue]
        }
        if !ids.contains(serviceID) {
            ids.append(serviceID)
        }
        Defaults[.ocrSwitcherServiceIDs] = ids
    }

    static func remove(_ serviceID: String) {
        Defaults[.ocrSwitcherServiceIDs].removeAll { $0 == serviceID }
        if Defaults[.ocrServiceID] == serviceID {
            let fallback = LocalOCRModel.defaultOCRServiceID
            Defaults[.ocrServiceID] = fallback
            TranslationPromptModeStore.syncWithOCRServiceChange(to: fallback)
        }
    }
}
