//
//  Copyright © 2026 izual. All rights reserved.
//

import AppKit
import CryptoKit
import Foundation

// MARK: - BobLanguageMap

/// Bob language codes are BCP-47 like Easydict's `Language.code`, except a few special cases.
enum BobLanguageMap {
    static func language(forCode code: String) -> Language? {
        switch code {
        case "auto": return .auto
        case "wyw": return .classicalChinese
        default:
            let languages = EZLanguageManager.shared().allLanguages
            return languages.first { $0.code == code }
                ?? languages.first { $0.code.caseInsensitiveCompare(code) == .orderedSame }
        }
    }

    static func code(for language: Language) -> String {
        switch language {
        case .auto: "auto"
        case .classicalChinese: "wyw"
        default: language.code
        }
    }
}

// MARK: - BobPluginService

/// Exposes one installed plugin as a translation, OCR or TTS service.
/// `uuid` holds the plugin identifier; the service id is `BobPlugin#<identifier>`.
@objc(EZBobPluginService)
@objcMembers
final class BobPluginService: QueryService {
    // MARK: Public

    public override func serviceType() -> ServiceType {
        .bobPlugin
    }

    public override func name() -> String {
        plugin?.name ?? uuid
    }

    public override func link() -> String? {
        plugin?.homepage
    }

    public override func supportLanguagesDictionary() -> MMOrderedDictionary {
        let dictionary = MMOrderedDictionary()
        for code in BobPluginManager.shared.supportedLanguageCodes(for: uuid) {
            guard let language = BobLanguageMap.language(forCode: code),
                  dictionary.object(forKey: language) == nil else { continue }
            dictionary.setObject(code as NSString, forKey: language)
        }
        if dictionary.object(forKey: Language.auto) == nil, plugin?.category == .translate {
            dictionary.setObject("auto" as NSString, forKey: Language.auto)
        }
        return dictionary
    }

    public override func supportsOCR() -> Bool {
        plugin?.category == .ocr
    }

    // MARK: Internal

    override func serviceTypeWithUniqueIdentifier() -> String {
        "\(ServiceType.bobPlugin.rawValue)#\(uuid)"
    }

    override func apiKeyRequirement() -> ServiceAPIKeyRequirement {
        .none
    }

    override func isDuplicatable() -> Bool {
        false
    }

    override func configurationListItems() -> Any? {
        guard let plugin else { return nil }
        return BobPluginDetailView(plugin: plugin)
    }

    // MARK: Translate

    /// Plugins may push partial results with `query.onStream` (e.g. OpenAI Translator), so the
    /// result is delivered as a stream like the built-in AI services.
    override func isStream() -> Bool {
        plugin?.category == .translate
    }

    override func translate(_ text: String, from: Language, to: Language) async throws -> QueryResult {
        let (target, generation) = updateResultLock.withLock {
            (result ?? QueryResult(), QueryService.queryGeneration ?? resultGeneration)
        }
        let translation = try await runTranslate(text, from: from, to: to, onPartial: nil)
        return try updateResultLock.withLock {
            try Task.checkCancellation()
            guard generation == resultGeneration else { throw CancellationError() }
            try applyTranslation(translation, to: target)
            return target
        }
    }

    override func translateStream(
        _ text: String, from: Language, to: Language
    )
        -> AsyncThrowingStream<QueryResult, Error> {
        let (target, generation) = updateResultLock.withLock { (result ?? QueryResult(), resultGeneration) }
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let translation = try await self.runTranslate(text, from: from, to: to) { paragraphs in
                        self.updateResultLock.withLock {
                            guard generation == self.resultGeneration else { return }
                            target.translatedResults = paragraphs
                            target.isStreamFinished = false
                            continuation.yield(target)
                        }
                    }
                    try self.updateResultLock.withLock {
                        try Task.checkCancellation()
                        guard generation == self.resultGeneration else { throw CancellationError() }
                        try self.applyTranslation(translation, to: target)
                        target.isStreamFinished = true
                        target.isLoading = false
                        continuation.yield(target)
                    }
                    continuation.finish()
                } catch is CancellationError {
                    self.updateResultLock.withLock {
                        if generation == self.resultGeneration {
                            self.result?.isStreamFinished = true
                            self.result?.isLoading = false
                        }
                    }
                    continuation.finish()
                } catch {
                    self.updateResultLock.withLock {
                        guard generation == self.resultGeneration, let target = self.result else { return }
                        target.error = QueryError.queryError(from: error)
                        target.isStreamFinished = true
                        target.isLoading = false
                        continuation.yield(target)
                    }
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: OCR

    // MARK: OCR

    override func ocr(_ image: NSImage, from: Language, to _: Language) async throws -> EZOCRResult? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let png = NSBitmapImageRep(cgImage: cgImage).representation(using: .png, properties: [:]) else {
            throw QueryError(type: .parameter, message: "Cannot read the image")
        }
        let manager = BobPluginManager.shared
        let query: [String: Any] = [
            "__imageBase64": png.base64EncodedString(),
            "from": from == .auto ? "auto" : BobLanguageMap.code(for: from),
            "detectFrom": concreteCode(from),
            "pixelWidth": cgImage.width,
            "pixelHeight": cgImage.height,
        ]
        let response = try await manager.runtime(for: uuid).invoke(
            "ocr", query: query, timeout: manager.timeout(for: uuid)
        )
        let payload = response["result"] as? [String: Any] ?? [:]

        var lines: [String] = []
        if let texts = payload["texts"] as? [[String: Any]] {
            lines = texts.compactMap { $0["text"] as? String }
        } else if let regions = payload["regionInfos"] as? [[String: Any]] {
            for region in regions {
                for paragraph in region["paragraphInfos"] as? [[String: Any]] ?? [] {
                    let texts = paragraph["texts"] as? [[String: Any]] ?? []
                    lines.append(texts.compactMap { $0["text"] as? String }.joined(separator: " "))
                }
            }
        }
        let text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            throw QueryError.error(type: .noResult, message: String(localized: "ocr_result_is_empty"))
        }

        let ocrResult = EZOCRResult()
        ocrResult.texts = lines
        ocrResult.mergedText = text
        if let code = payload["from"] as? String, let language = BobLanguageMap.language(forCode: code),
           language != .auto {
            ocrResult.from = language
        } else {
            ocrResult.from = from == .auto ? AppleLanguageDetector().detectLanguage(text: text) : from
        }
        return ocrResult
    }

    // MARK: TTS

    override func textToAudio(_ text: String, fromLanguage: Language, accent _: String?) async throws -> String? {
        let manager = BobPluginManager.shared
        let language = fromLanguage == .auto ? AppleLanguageDetector().detectLanguage(text: text) : fromLanguage
        let query: [String: Any] = ["text": text, "lang": concreteCode(language)]
        let response = try await manager.runtime(for: uuid).invoke(
            "tts", query: query, timeout: manager.timeout(for: uuid)
        )
        let payload = response["result"] as? [String: Any] ?? [:]
        guard let value = payload["value"] as? String, !value.isEmpty else {
            throw QueryError(type: .noResult)
        }
        if payload["type"] as? String == "url" {
            return value
        }
        guard let audio = Data(base64Encoded: value, options: .ignoreUnknownCharacters) else {
            throw QueryError(type: .api, message: "The plugin returned invalid audio data")
        }
        return try Self.cacheAudio(audio, key: "\(uuid)\n\(text)")
    }

    // MARK: Private

    private var plugin: BobPluginInfo? {
        BobPluginManager.shared.plugin(withIdentifier: uuid)
    }

    /// Bob 1.21+ `content: {format, text}` takes precedence over the older `toParagraphs`.
    private static func paragraphs(from payload: [String: Any]) -> [String] {
        if let content = payload["content"] as? [String: Any] {
            if let text = content["text"] as? String {
                return text.components(separatedBy: "\n")
            }
            if let lines = content["text"] as? [String] {
                return lines
            }
        }
        return payload["toParagraphs"] as? [String] ?? []
    }

    private static func wordResult(from dictionary: [String: Any]) -> EZTranslateWordResult {
        let word = EZTranslateWordResult()
        word.phonetics = (dictionary["phonetics"] as? [[String: Any]])?.compactMap { item in
            guard let value = item["value"] as? String else { return nil }
            let phonetic = EZWordPhonetic()
            phonetic.word = dictionary["word"] as? String ?? ""
            phonetic.value = value
            let type = item["type"] as? String ?? "us"
            phonetic.accent = type
            phonetic.name = NSLocalizedString(type == "uk" ? "uk_phonetic" : "us_phonetic", comment: "")
            return phonetic
        }
        word.parts = (dictionary["parts"] as? [[String: Any]])?.map { item in
            let part = EZTranslatePart()
            part.part = item["part"] as? String
            part.means = item["means"] as? [String] ?? []
            return part
        }
        word.exchanges = (dictionary["exchanges"] as? [[String: Any]])?.map { item in
            let exchange = EZTranslateExchange()
            exchange.name = item["name"] as? String ?? ""
            exchange.words = item["words"] as? [String] ?? []
            return exchange
        }
        return word
    }

    /// Writes plugin audio to a cache file and returns its path, which the audio player plays.
    private static func cacheAudio(_ audio: Data, key: String) throws -> String {
        let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "com.ymtranslate.app")
            .appendingPathComponent("PluginTTS")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let hash = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        let file = directory.appendingPathComponent("\(hash.prefix(32)).mp3")
        try audio.write(to: file, options: .atomic)
        return file.path
    }

    /// Decodes plugin output without mutating the shared result from the JavaScript queue.
    private func runTranslate(
        _ text: String, from: Language, to: Language, onPartial: (([String]) -> ())?
    ) async throws
        -> (paragraphs: [String], word: EZTranslateWordResult?) {
        let manager = BobPluginManager.shared
        let detectedFrom = from == .auto ? queryModel.detectedLanguage : from
        let query: [String: Any] = [
            "text": text,
            "originalText": text,
            "from": languageCode(forLanguage: from) ?? BobLanguageMap.code(for: from),
            "to": languageCode(forLanguage: to) ?? BobLanguageMap.code(for: to),
            "detectFrom": concreteCode(detectedFrom),
            "detectTo": concreteCode(to),
        ]
        let response = try await manager.runtime(for: uuid).invoke(
            "translate",
            query: query,
            timeout: manager.timeout(for: uuid),
            onStream: onPartial.map { onPartial in
                { streamed in
                    guard let payload = streamed["result"] as? [String: Any] else { return }
                    let paragraphs = Self.paragraphs(from: payload)
                    guard !paragraphs.isEmpty else { return }
                    onPartial(paragraphs)
                }
            }
        )
        let payload = response["result"] as? [String: Any] ?? [:]
        let word = (payload["toDict"] as? [String: Any]).map(Self.wordResult(from:))
        return (Self.paragraphs(from: payload), word)
    }

    /// The caller holds `updateResultLock` and has verified the current query generation.
    private func applyTranslation(
        _ translation: (paragraphs: [String], word: EZTranslateWordResult?), to target: QueryResult
    ) throws {
        target.translatedResults = translation.paragraphs.isEmpty ? nil : translation.paragraphs
        target.wordResult = translation.word
        if translation.paragraphs.isEmpty, translation.word == nil {
            throw QueryError(type: .noResult)
        }
    }

    /// Bob requires concrete `detectFrom` / `detectTo` / `lang` codes; fall back to the first language.
    private func concreteCode(_ language: Language) -> String {
        let resolved = language == .auto ? MyConfiguration.shared.firstLanguage : language
        return BobLanguageMap.code(for: resolved)
    }
}
