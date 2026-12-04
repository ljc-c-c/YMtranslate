//
//  Copyright © 2026 izual. All rights reserved.
//

import AppKit
import Foundation

// MARK: - LocalOCRService

/// OCR with a downloaded on-device model (`uuid` is the model raw value, e.g. `LocalOCR#manga`).
@objc(EZLocalOCRService)
@objcMembers
final class LocalOCRService: QueryService {
    // MARK: Public

    public override func serviceType() -> ServiceType {
        .localOCR
    }

    public override func name() -> String {
        model?.title ?? uuid
    }

    public override func supportLanguagesDictionary() -> MMOrderedDictionary {
        let dictionary = MMOrderedDictionary()
        dictionary.setObject("auto" as NSString, forKey: Language.auto)
        return dictionary
    }

    public override func supportsOCR() -> Bool {
        model?.isDownloaded == true
    }

    // MARK: Internal

    override func serviceTypeWithUniqueIdentifier() -> String {
        model?.serviceID ?? "\(ServiceType.localOCR.rawValue)#\(uuid)"
    }

    override func apiKeyRequirement() -> ServiceAPIKeyRequirement {
        .none
    }

    override func ocr(_ image: NSImage, from: Language, to _: Language) async throws -> EZOCRResult? {
        guard let model, model.isDownloaded else {
            throw QueryError(type: .parameter, message: String(localized: "local_ocr.error.not_downloaded"))
        }
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            throw QueryError(type: .parameter, message: "Cannot read the image")
        }
        let engine = Self.engine(for: model)
        // Inference is CPU heavy; keep it off the caller's actor.
        let work = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            switch model {
            case .general: return try await engine.recognizeGeneral(cgImage)
            case .manga: return [try engine.recognizeManga(cgImage)]
            }
        }
        let lines = try await withTaskCancellationHandler {
            do {
                return try await Task.withTimeout(seconds: 12) { try await work.value }
            } catch is TaskTimeoutError {
                work.cancel()
                try Task.checkCancellation()
                throw QueryError.timeoutError
            }
        } onCancel: {
            work.cancel()
        }
        try Task.checkCancellation()

        let text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            throw QueryError.error(type: .noResult, message: String(localized: "ocr_result_is_empty"))
        }
        let result = EZOCRResult()
        result.texts = lines
        result.mergedText = text
        result.from = model == .manga ? .japanese
            : (from == .auto ? AppleLanguageDetector().detectLanguage(text: text) : from)
        return result
    }

    /// Releases the loaded model (e.g. before its files are deleted).
    static func discardEngine(for model: LocalOCRModel) {
        lock.lock()
        engines[model] = nil
        lock.unlock()
    }

    // MARK: Private

    private static let lock = NSLock()
    private static var engines: [LocalOCRModel: LocalOCREngine] = [:]

    private var model: LocalOCRModel? {
        LocalOCRModel(rawValue: uuid)
    }

    /// One engine per model, so its ONNX session is loaded once.
    private static func engine(for model: LocalOCRModel) -> LocalOCREngine {
        lock.lock()
        defer { lock.unlock() }
        if let engine = engines[model] {
            return engine
        }
        let engine = LocalOCREngine(directory: model.directory)
        engines[model] = engine
        return engine
    }
}
