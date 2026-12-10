//
//  MangaTranslationSettings.swift
//  Easydict
//
//  One page's OCR and translation services, configured for manga: the reader's and the window
//  translation's.
//

import AppKit
import Defaults
import ImageIO

@MainActor
struct TranslationSettings {
    // MARK: Lifecycle

    init(regionCount: Int, series: String?) throws {
        guard let translator = MangaTranslationPreferences.translator() else {
            let id = Defaults[.mangaTranslationServiceID]
            throw id.isEmpty ? ReaderError.noTranslator : ReaderError.translatorUnavailable
        }
        guard let ocr = MangaTranslationPreferences.ocrService() else { throw ReaderError.ocrUnavailable }
        // Each request owns its query result and, when applicable, its streaming task. A secondary
        // service adds its own slots, interleaved so that both services share even a short page.
        let concurrency = MangaTranslationPreferences.clampedConcurrency(Defaults[.mangaTranslationConcurrency])
        let secondary = MangaTranslationPreferences.secondaryTranslator(besides: translator)
        let pools = try [translator, secondary].compactMap { $0 }.map { first in
            // A language model service uses the manga prompt unless it keeps its own custom prompt.
            var mode: TranslationPromptMode?
            if let stream = first as? StreamService,
               !stream.enableCustomPrompt || !Defaults[.mangaTranslationPromptID].isEmpty {
                guard let chosen = MangaTranslationPreferences.promptMode() else { throw ReaderError.promptUnavailable }
                mode = chosen
            }
            return Self.workers(like: first, count: min(concurrency, regionCount), mode: mode)
        }
        var translators: [QueryService] = []
        for slot in 0 ..< (pools.map(\.count).max() ?? 0) {
            for pool in pools where slot < pool.count {
                translators.append(pool[slot])
            }
        }
        self.translators = Array(translators.prefix(max(1, regionCount)))
        self.ocr = ocr
        self.source = MangaSourceLanguage.effective
        self.target = Defaults[.queryToLanguage]
        self.series = series
    }

    // MARK: Internal

    /// Bubbles per grouped request: small enough that a page still spreads over several slots.
    static let batchLimit = 4

    let translators: [QueryService]
    let series: String?
    let fallback = MangaModelFallback()
    /// What the bubbles were read as, for the "done" notice and the OCR menu.
    let languages = LanguageTally()

    var targetLanguage: Language { target }

    var usesLocalOCR: Bool {
        ocr is AppleService || ocr is LocalOCRService
    }

    /// `count` instances of `first`'s service, configured with the manga prompt and model.
    static func workers(like first: QueryService, count: Int, mode: TranslationPromptMode?) -> [QueryService] {
        var workers = [first]
        let profile = first.serviceTypeWithUniqueIdentifier()
        for _ in 1 ..< max(1, count) {
            guard let worker = QueryServiceFactory.shared.service(withTypeId: profile) else { break }
            worker.windowType = first.windowType
            workers.append(worker)
        }
        for case let stream as StreamService in workers {
            if let mode { stream.translationPromptModeOverride = mode }
            stream.translationModelOverride = MangaModelFallback.startModel(for: stream)
        }
        return workers
    }

    func recognize(_ region: MangaTextRegion) async throws -> QueryModel? {
        var result = try await recognize(region.crop)
        if result == nil, let fallbackCrop = region.fallbackCrop {
            result = try await recognize(fallbackCrop)
        }
        guard let result else { return nil }
        var text = MangaOCRText.withoutArtifacts(result.mergedText).trimmingCharacters(in: .whitespacesAndNewlines)
        guard MangaOCRText.hasTranslatableText(text) else { return nil }
        // A few Chinese or Japanese characters alone on a page in another script are a sound effect or a
        // piece of art read as text ("3333至" from a giant "HUUUH"), not a line to translate.
        if MangaOCRText.isStrayScript(text, onPageIn: source == .auto ? languages.top(atLeast: 40) : source)
            || MangaOCRText.isLoneLetter(text) { return nil }
        if region.kind == .heading {
            // A manga footer often puts the credited author's name beside the actual chapter title.
            if region.textArea.midY > 0.93, !isChapterHeading(text) { return nil }
            text = normalizedChapterNumber(in: text)
        }

        let model = QueryModel()
        model.inputText = text
        model.userSourceLanguage = source
        model.userTargetLanguage = target
        let letters = LanguageTally.letters(in: text)
        if source == .auto {
            let detected = result.from == .auto ? AppleLanguageDetector().detectLanguage(text: text) : result.from
            // A short bubble takes the language the page's longer bubbles have shown.
            model.detectedLanguage = letters < 20 ? languages.top(atLeast: 40) ?? detected : detected
        }
        languages.add(model.queryFromLanguage, letters: letters)
        guard model.queryFromLanguage != model.queryTargetLanguage else { return nil }
        return model
    }

    /// Grouped requests need a language model service that follows the manga prompt.
    func canBatch(worker: Int) -> Bool {
        (translators[worker] as? StreamService)?.translationPromptModeOverride != nil
    }

    /// Translates bubbles of one page in one request as numbered lines, with the page's other bubbles
    /// and the series' glossary as context; names the reply lists join the glossary. Returns nil when
    /// the reply does not number every bubble, so the caller can send them one by one instead.
    func translateBatch(_ models: [QueryModel], page: [String], asksNames: Bool, worker: Int) async throws
        -> [String?]? {
        guard let stream = translators[worker] as? StreamService,
              let base = stream.translationPromptModeOverride, let first = models.first else { return nil }
        let sources = models.map(\.inputText)
        let targetCode = first.userTargetLanguage.rawValue
        let glossary = series.map {
            MangaGlossary.shared.entries(series: $0, target: targetCode, in: sources + page)
        } ?? []
        let model = QueryModel()
        model.inputText = MangaPagePrompt.text(
            bubbles: sources, page: MangaPagePrompt.context(page, for: sources), glossary: glossary
        )
        model.userSourceLanguage = first.userSourceLanguage
        model.userTargetLanguage = first.userTargetLanguage
        model.detectedLanguage = first.detectedLanguage
        stream.translationPromptModeOverride = TranslationPromptMode(
            id: base.id + ".page", name: base.name,
            systemPrompt: base.systemPrompt + "\n\n" + MangaPagePrompt.rule
                + (asksNames ? " " + MangaPagePrompt.namesRule : ""), userPrompt: base.userPrompt
        )
        defer { stream.translationPromptModeOverride = base }
        guard let reply = try await translate(model, worker: worker) else {
            return Array(repeating: nil, count: models.count)
        }
        let parsed = MangaPagePrompt.reply(reply, sources: sources, names: sources + page)
        // (Names from a reply that lost its numbering are not trusted either.)
        if let series, asksNames, parsed.lines != nil {
            MangaGlossary.shared.remember(parsed.names, series: series, target: targetCode)
        }
        return parsed.lines?.map { MangaOCRText.hasOutputContent($0) ? $0 : nil }
    }

    /// Translates on the slot's own service. A failed request, often a rate limit, is retried after
    /// a short pause instead of leaving the bubble untranslated.
    func translate(_ model: QueryModel, worker: Int) async throws -> String? {
        let translator = translators[worker]
        var attempt = 0
        while true {
            try Task.checkCancellation()
            translator.queryType = .translation
            translator.queryModel = model
            translator.resetServiceResult()
            let used = (translator as? StreamService)?.translationRequestModel
            do {
                let translation = try await withTaskCancellationHandler {
                    try await translator.startQuery(model)
                } onCancel: {
                    Task { @MainActor in
                        translator.cancelStream()
                    }
                }
                try Task.checkCancellation()
                if let error = translation.error {
                    if error.type == .noResult { return nil }
                    throw error
                }
                let translated = translation.translatedText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                return MangaOCRText.hasOutputContent(translated) ? translated : nil
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as QueryError where error.type == .noResult {
                return nil
            } catch let error as QueryError where error.type == .deepLRateLimited {
                throw ReaderError.deepLRateLimited
            } catch {
                try Task.checkCancellation()
                attempt += 1
                logInfo(
                    "MangaDex: \(translator.name()) request failed (attempt \(attempt)): \(error.localizedDescription)"
                )
                if attempt > 2 || ReaderError.translationFailure(error) == .rejected,
                   fallback.move(translators, worker: worker, failed: used, after: error) { attempt = 0; continue }
                guard attempt <= 2 else { throw ReaderError.translationFailure(error) }
                try await Task.sleep(for: .milliseconds(attempt == 1 ? 700 : 1800))
            }
        }
    }

    // MARK: Private

    private let ocr: QueryService
    private let source: Language
    private let target: Language

    private func recognize(_ image: CGImage) async throws -> EZOCRResult? {
        let crop = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        do {
            guard let result = try await ocr.ocr(crop, from: source, to: target),
                  !result.mergedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return result
        } catch let error as QueryError where error.type == .noResult {
            return nil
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
