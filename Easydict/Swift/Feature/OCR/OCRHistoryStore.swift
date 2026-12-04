//
//  Copyright © 2026 izual. All rights reserved.
//

import AppKit
import Defaults

// MARK: - OCRHistoryRecord

/// One recognized OCR result kept in the local OCR history.
struct OCRHistoryRecord: Codable, Identifiable, Hashable {
    /// How the OCR was started; raw values are stable on disk.
    enum Source: String, Codable, CaseIterable {
        case snipTranslate
        case silentScreenshotOCR
        case pasteboardOCR
        case screenshotOCR

        // MARK: Lifecycle

        init(actionType: String) {
            switch actionType {
            case ActionType.screenshotOCR.rawValue: self = .silentScreenshotOCR
            case ActionType.pasteboardOCR.rawValue: self = .pasteboardOCR
            default: self = .snipTranslate
            }
        }

        // MARK: Internal

        var titleKey: String.LocalizationValue {
            switch self {
            case .snipTranslate: "ocr_history.source.snip_translate"
            case .silentScreenshotOCR: "ocr_history.source.silent_ocr"
            case .pasteboardOCR: "ocr_history.source.pasteboard_ocr"
            case .screenshotOCR: "ocr_history.source.screenshot_ocr"
            }
        }

        var title: String {
            String(localized: titleKey)
        }
    }

    let id: UUID
    let date: Date
    let text: String
    /// Raw `Language` value detected for the text, if any.
    let language: String?
    let source: Source
    let appName: String?
    let appBundleID: String?
    let hasImage: Bool

    var languageName: String? {
        guard let language, !language.isEmpty, Language(rawValue: language) != .auto else { return nil }
        return Language(rawValue: language).localizedName
    }
}

extension Defaults.Keys {
    /// Maximum number of OCR history records to keep; older ones are deleted.
    static let ocrHistoryLimit = Key<Int>("YMOCRHistoryLimit", default: 100)
}

// MARK: - OCRHistoryStore

/// Keeps recent OCR results on this Mac: `history.json` plus one downscaled image per record,
/// in Application Support/<bundle id>/OCRHistory. Only the newest `ocrHistoryLimit` records are kept.
@objcMembers
@MainActor
final class OCRHistoryStore: NSObject, ObservableObject {
    // MARK: Lifecycle

    private override init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let bundleID = Bundle.main.bundleIdentifier ?? "com.ymtranslate.app"
        self.directory = support.appendingPathComponent(bundleID).appendingPathComponent("OCRHistory")
        super.init()
        load()
    }

    // MARK: Internal

    static let shared = OCRHistoryStore()

    static let limitOptions = [50, 100, 200, 500]

    /// Newest first.
    @Published private(set) var records: [OCRHistoryRecord] = []

    /// Adds a recognized result. Called from the OCR completion paths (Objective-C and Swift).
    func add(text: String, image: NSImage?, language: String?, actionType: String) {
        add(text: text, image: image, language: language, source: .init(actionType: actionType))
    }

    func add(text: String, image: NSImage?, language: String?, source: OCRHistoryRecord.Source) {
        guard Defaults[.localAutoSave] else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let app = Self.sourceApplication()
        let id = UUID()
        let imageData = image.flatMap(Self.thumbnailData)
        let record = OCRHistoryRecord(
            id: id,
            date: Date(),
            text: trimmed,
            language: language,
            source: source,
            appName: app?.localizedName,
            appBundleID: app?.bundleIdentifier,
            hasImage: imageData != nil
        )

        if let imageData {
            ensureDirectories()
            try? imageData.write(to: imageURL(for: id), options: .atomic)
        }

        records.insert(record, at: 0)
        pruneToLimit()
        save()
    }

    func delete(_ record: OCRHistoryRecord) {
        records.removeAll { $0.id == record.id }
        try? FileManager.default.removeItem(at: imageURL(for: record.id))
        save()
    }

    func deleteAll() {
        for record in records {
            try? FileManager.default.removeItem(at: imageURL(for: record.id))
        }
        records.removeAll()
        save()
    }

    /// Applies a changed limit right away.
    func pruneToLimit() {
        let limit = max(1, Defaults[.ocrHistoryLimit])
        guard records.count > limit else { return }
        let removed = records[limit...]
        for record in removed {
            try? FileManager.default.removeItem(at: imageURL(for: record.id))
        }
        records.removeSubrange(limit...)
        save()
    }

    func image(for record: OCRHistoryRecord) -> NSImage? {
        guard record.hasImage else { return nil }
        return NSImage(contentsOf: imageURL(for: record.id))
    }

    // MARK: Private

    private let directory: URL

    private var historyURL: URL {
        directory.appendingPathComponent("history.json")
    }

    private var imagesDirectory: URL {
        directory.appendingPathComponent("images")
    }

    /// The app the user was in when OCR ran (YMtranslate itself is a non-activating panel).
    private static func sourceApplication() -> NSRunningApplication? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.bundleIdentifier != Bundle.main.bundleIdentifier else { return nil }
        return app
    }

    /// JPEG, longest side at most 1200 px, to keep 100+ records small on disk.
    private static func thumbnailData(from image: NSImage) -> Data? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let maxSide: CGFloat = 1200
        let width = CGFloat(cgImage.width), height = CGFloat(cgImage.height)
        let scale = min(1, maxSide / max(width, height))
        let size = CGSize(width: (width * scale).rounded(), height: (height * scale).rounded())

        guard let context = CGContext(
            data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        context.setFillColor(.white)
        context.fill(CGRect(origin: .zero, size: size))
        context.interpolationQuality = .high
        context.draw(cgImage, in: CGRect(origin: .zero, size: size))

        guard let scaled = context.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: scaled).representation(using: .jpeg, properties: [.compressionFactor: 0.8])
    }

    private func imageURL(for id: UUID) -> URL {
        imagesDirectory.appendingPathComponent("\(id.uuidString).jpg")
    }

    private func ensureDirectories() {
        try? FileManager.default.createDirectory(at: imagesDirectory, withIntermediateDirectories: true)
    }

    private func load() {
        guard let data = try? Data(contentsOf: historyURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        records = (try? decoder.decode([OCRHistoryRecord].self, from: data)) ?? []
    }

    private func save() {
        ensureDirectories()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(records) else { return }
        do {
            try data.write(to: historyURL, options: .atomic)
        } catch {
            logError("Failed to save OCR history: \(error.localizedDescription)")
        }
    }
}
