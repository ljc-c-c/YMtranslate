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
        EZOnnxSession.isRuntimeAvailable() && model?.isDownloaded == true
    }

    // MARK: Internal

    override func serviceTypeWithUniqueIdentifier() -> String {
        model?.serviceID ?? "\(ServiceType.localOCR.rawValue)#\(uuid)"
    }

    override func apiKeyRequirement() -> ServiceAPIKeyRequirement {
        .none
    }

    override func ocr(_ image: NSImage, from: Language, to _: Language) async throws -> EZOCRResult? {
        guard EZOnnxSession.isRuntimeAvailable() else {
            throw QueryError(type: .unsupportedServiceType)
        }
        guard let model, let engine = Self.engine(for: model) else {
            throw QueryError(type: .parameter, message: String(localized: "local_ocr.error.not_downloaded"))
        }
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            throw QueryError(type: .parameter, message: "Cannot read the image")
        }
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

    /// Drops the cached engine after its model files are deleted.
    static func discardEngine(for model: LocalOCRModel) {
        let previousEngine = lock.withLock { () -> LocalOCREngine? in
            let engine = engineReferences.removeValue(forKey: model)?.value
            if engine === cachedEngine { cachedEngine = nil }
            return engine
        }
        // ONNX session teardown can block; release after unlocking.
        withExtendedLifetime(previousEngine) {}
    }

    // MARK: Private

    private final class EngineReference {
        // MARK: Lifecycle

        init(_ engine: LocalOCREngine) {
            self.value = engine
        }

        // MARK: Internal

        weak var value: LocalOCREngine?
    }

    private static let lock = NSLock()
    private static var engineReferences: [LocalOCRModel: EngineReference] = [:]
    private static var cachedEngine: LocalOCREngine?

    private var model: LocalOCRModel? {
        LocalOCRModel(rawValue: uuid)
    }

    /// Keeps the last engine warm and reuses other engines while an OCR request is still using them.
    private static func engine(for model: LocalOCRModel) -> LocalOCREngine? {
        let (engine, previousEngine) = lock.withLock { () -> (LocalOCREngine?, LocalOCREngine?) in
            guard model.isDownloaded else { return (nil, nil) }
            let engine: LocalOCREngine
            if let existingEngine = engineReferences[model]?.value {
                engine = existingEngine
            } else {
                engine = LocalOCREngine(directory: model.directory)
                engineReferences[model] = EngineReference(engine)
            }
            let previousEngine = cachedEngine
            cachedEngine = engine
            return (engine, previousEngine)
        }
        return withExtendedLifetime(previousEngine) { engine }
    }
}
