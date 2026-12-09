//
//  MangaTranslationPreferences.swift
//  YMtranslate iOS
//
//  The Mac app's manga translation settings, under the same preference keys. The defaults match the
//  Mac setup this app was made from: PaddleOCR general, Bilibili Translate with the manga prompt,
//  20 parallel requests, 5 pages translated ahead and translation after each page turn.
//

import Foundation

// MARK: - PreferenceKey

enum PreferenceKey {
    static let ocrServiceID = "YMMangaOCRServiceID"
    static let defaultOCRServiceID = "EZConfiguration_kOCRServiceID"
    static let translationServiceID = "YMMangaTranslationServiceID"
    static let secondaryTranslationServiceID = "YMMangaSecondaryTranslationServiceID"
    static let autoPageTurn = "YMMangaAutoPageTurn"
    static let translationModelIDs = "YMMangaTranslationModelIDs"
    static let translationPromptID = "YMMangaTranslationPromptID"
    static let concurrency = "YMMangaTranslationConcurrency"
    static let pretranslationPageCount = "YMMangaPretranslationPageCount"
    static let automaticReaderEnabled = "YMMangaAutomaticReaderEnabled"
    static let automaticReaderDomains = "YMMangaAutomaticReaderDomains"
    static let promptModes = "YMTranslationPromptModes"
    static let activePromptModeID = "YMActiveTranslationPromptModeID"
    static let services = "YMTranslationServices"
    static let fromLanguage = "EZConfiguration_kFromKey"
    static let toLanguage = "EZConfiguration_kToKey"
    static let appTheme = "YMAppTheme"
    static let appearance = "YMAppearance"
    static let homePage = "YMHomePage"
}

// MARK: - MangaTranslationPreferences

@MainActor
enum MangaTranslationPreferences {
    // MARK: Internal

    struct Option: Identifiable {
        let id: String
        let title: String
    }

    static let concurrencyChoices = 1 ... 20
    static let pretranslationChoices = 1 ... 10

    static var defaults: UserDefaults { .standard }

    // MARK: Values

    static var ocrServiceID: String {
        get { defaults.string(forKey: PreferenceKey.ocrServiceID) ?? "" }
        set { defaults.set(newValue, forKey: PreferenceKey.ocrServiceID) }
    }

    static var translationServiceID: String {
        get { defaults.string(forKey: PreferenceKey.translationServiceID) ?? "" }
        set { defaults.set(newValue, forKey: PreferenceKey.translationServiceID) }
    }

    static var secondaryTranslationServiceID: String {
        defaults.string(forKey: PreferenceKey.secondaryTranslationServiceID) ?? ""
    }

    static var translationModelIDs: [String: String] {
        get { defaults.dictionary(forKey: PreferenceKey.translationModelIDs) as? [String: String] ?? [:] }
        set { defaults.set(newValue, forKey: PreferenceKey.translationModelIDs) }
    }

    static var translationPromptID: String {
        defaults.string(forKey: PreferenceKey.translationPromptID) ?? ""
    }

    static var autoPageTurn: Bool {
        get { defaults.bool(forKey: PreferenceKey.autoPageTurn) }
        set { defaults.set(newValue, forKey: PreferenceKey.autoPageTurn) }
    }

    static var concurrency: Int {
        min(
            max(defaults.integer(forKey: PreferenceKey.concurrency), concurrencyChoices.lowerBound),
            concurrencyChoices.upperBound
        )
    }

    static var pretranslationPageCount: Int {
        min(
            max(defaults.integer(forKey: PreferenceKey.pretranslationPageCount), pretranslationChoices.lowerBound),
            pretranslationChoices.upperBound
        )
    }

    static var sourceLanguage: Language {
        get { Language(rawValue: defaults.string(forKey: PreferenceKey.fromLanguage) ?? "") ?? .auto }
        set { defaults.set(newValue.rawValue, forKey: PreferenceKey.fromLanguage) }
    }

    /// Choices in the reader's OCR menu, after "detect automatically": the usual manga languages first,
    /// then every other language (the reader lists them in a scrolling, searchable box).
    static let sourceLanguageOptions: [Language] = {
        let common: [Language] = [
            .japanese, .english, .korean, .simplifiedChinese, .traditionalChinese, .french, .spanish, .russian,
        ]
        return common + Language.allCases.filter { $0 != .auto && !common.contains($0) }
    }()

    static var targetLanguage: Language {
        Language(rawValue: defaults.string(forKey: PreferenceKey.toLanguage) ?? "") ?? .auto
    }

    static var automaticReaderDomains: [String] {
        get { defaults.stringArray(forKey: PreferenceKey.automaticReaderDomains) ?? [] }
        set { defaults.set(newValue, forKey: PreferenceKey.automaticReaderDomains) }
    }

    static var hasAutomaticReaderDomains: Bool {
        defaults.bool(forKey: PreferenceKey.automaticReaderEnabled) && !automaticReaderDomains.isEmpty
    }

    static var services: [TranslationService] {
        get {
            guard let data = defaults.data(forKey: PreferenceKey.services),
                  let list = try? JSONDecoder().decode([TranslationService].self, from: data)
            else { return defaultServices }
            return list
        }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: PreferenceKey.services) }
    }

    static var promptModes: [TranslationPromptMode] {
        get {
            guard let data = defaults.data(forKey: PreferenceKey.promptModes),
                  let list = try? JSONDecoder().decode([TranslationPromptMode].self, from: data), !list.isEmpty
            else { return TranslationPromptMode.builtInDefaults }
            return list
        }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: PreferenceKey.promptModes) }
    }

    static var activePromptMode: TranslationPromptMode {
        let id = defaults.string(forKey: PreferenceKey.activePromptModeID) ?? ""
        return promptModes.first { $0.id == id } ?? promptModes.first ?? .defaultMode
    }

    // MARK: Options

    static var ocrOptions: [Option] {
        MangaOCRService.allCases.map { Option(id: $0.rawValue, title: $0.shortTitle) }
    }

    static var translationOptions: [Option] {
        services.filter(\.isUsable).map { Option(id: $0.id, title: $0.title) }
    }

    static func registerDefaults() {
        let encoder = JSONEncoder()
        defaults.register(defaults: [
            PreferenceKey.ocrServiceID: MangaOCRService.general.rawValue,
            PreferenceKey.defaultOCRServiceID: MangaOCRService.general.rawValue,
            PreferenceKey.translationServiceID: TranslationService.bilibiliPresetID,
            PreferenceKey.secondaryTranslationServiceID: "",
            PreferenceKey.autoPageTurn: true,
            PreferenceKey.translationPromptID: TranslationPromptMode.BuiltInID.manga,
            PreferenceKey.concurrency: 20,
            PreferenceKey.pretranslationPageCount: 5,
            PreferenceKey.automaticReaderEnabled: true,
            // No preset manga sites: users add the ones they read.
            PreferenceKey.automaticReaderDomains: [String](),
            PreferenceKey.activePromptModeID: TranslationPromptMode.BuiltInID.default,
            PreferenceKey.fromLanguage: Language.auto.rawValue,
            PreferenceKey.toLanguage: Language.auto.rawValue,
            PreferenceKey.appTheme: "manga-ink",
            PreferenceKey.appearance: "system",
            PreferenceKey.homePage: "https://www.google.com",
            PreferenceKey.promptModes: (try? encoder.encode(TranslationPromptMode.builtInDefaults)) ?? Data(),
            PreferenceKey.services: (try? encoder.encode(defaultServices)) ?? Data(),
        ])
    }

    // MARK: Lookups

    static func ocrService() -> MangaOCRService? {
        let id = ocrServiceID.isEmpty
            ? (defaults.string(forKey: PreferenceKey.defaultOCRServiceID) ?? MangaOCRService.general.rawValue)
            : ocrServiceID
        return MangaOCRService(rawValue: id)
    }

    static func service(withID id: String) -> TranslationService? {
        services.first { $0.id == id }
    }

    /// `MangaTranslationPreferences.translator()`: the chosen service, or else the first usable
    /// custom API other than the Bilibili preset.
    static func translator() -> TranslationService? {
        let id = translationServiceID
        if !id.isEmpty {
            guard let service = service(withID: id), service.isUsable else { return nil }
            return service
        }
        return services.first { $0.isUsable && !$0.isBilibiliPreset }
    }

    static func secondaryTranslator(besides primary: TranslationService) -> TranslationService? {
        let id = secondaryTranslationServiceID
        guard !id.isEmpty, id != primary.id, let service = service(withID: id), service.isUsable else { return nil }
        return service
    }

    static func promptMode() -> TranslationPromptMode? {
        let id = translationPromptID
        if id.isEmpty { return activePromptMode }
        return promptModes.first { $0.id == id }
    }

    static func selectedModel(for service: TranslationService) -> String? {
        guard translationServiceID == service.id, let model = translationModelIDs[service.id],
              service.selectableModels.contains(model) else { return nil }
        return model
    }

    static func showsReaderAutomatically(at url: URL) -> Bool {
        guard defaults.bool(forKey: PreferenceKey.automaticReaderEnabled), let host = websiteDomain(for: url)
        else { return false }
        let matchesDomain = automaticReaderDomains.contains { domain in
            host == domain || host.hasSuffix("." + domain)
        }
        guard matchesDomain else { return false }
        // MangaDex: chapter pages only. Its other subdomains (sign-in, forums) never show the reader.
        if host == "mangadex.org" || host.hasSuffix(".mangadex.org") {
            return (host == "mangadex.org" || host == "www.mangadex.org")
                && url.pathComponents.count >= 3 && url.pathComponents[1] == "chapter"
        }
        switch host {
        case "zebrack-comic.shueisha.co.jp":
            return url.pathComponents.contains("viewer")
        default:
            return true
        }
    }

    static func websiteDomain(from input: String) -> String? {
        let input = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty,
              let url = URL(string: input.contains("://") ? input : "https://" + input),
              url.user == nil, url.password == nil else { return nil }
        return websiteDomain(for: url)
    }

    static func websiteDomain(for url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host?.lowercased() else { return nil }
        let domain = host.hasSuffix(".") ? String(host.dropLast()) : host
        if domain.contains(":") {
            return domain.hasPrefix("[") ? domain : "[\(domain)]"
        }
        let labels = domain.split(separator: ".", omittingEmptySubsequences: false)
        guard !labels.isEmpty, labels.allSatisfy({
            $0.range(of: #"\A[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\z"#, options: .regularExpression) != nil
        }) else { return nil }
        return domain
    }

    @discardableResult
    static func addAutomaticReaderDomain(_ domain: String) -> Bool {
        guard !automaticReaderDomains.contains(domain) else { return false }
        automaticReaderDomains.append(domain)
        return true
    }

    // MARK: Private

    /// Bilibili Translate works without a key; other OpenAI-compatible services are added in settings.
    private static var defaultServices: [TranslationService] {
        [.bilibiliPreset]
    }
}
