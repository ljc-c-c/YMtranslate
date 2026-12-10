//
//  Copyright © 2026 izual. All rights reserved.
//

import Defaults
import Foundation

// MARK: - Defaults.Keys

extension Defaults.Keys {
    static let mangaOCRServiceID = Key<String>("YMMangaOCRServiceID", default: "")
    static let mangaTranslationServiceID = Key<String>("YMMangaTranslationServiceID", default: "")
    /// A second translation service that shares the requests with the first one; empty when unused.
    static let mangaSecondaryTranslationServiceID = Key<String>("YMMangaSecondaryTranslationServiceID", default: "")
    /// The reader's "translate after turning the page" switch, kept across reloads and chapters.
    static let mangaAutoPageTurn = Key<Bool>("YMMangaAutoPageTurn", default: false)
    static let mangaTranslationModelIDs = Key<[String: String]>("YMMangaTranslationModelIDs", default: [:])
    /// Translate Current Window again after the page scrolls or turns.
    static let mangaWindowFollow = Key<Bool>("YMMangaWindowFollow", default: false)
    static let mangaTranslationPromptID = Key<String>("YMMangaTranslationPromptID", default: "")
    static let mangaTranslationConcurrency = Key<Int>("YMMangaTranslationConcurrency", default: 3)
    static let mangaPretranslationPageCount = Key<Int>("YMMangaPretranslationPageCount", default: 2)
    static let mangaAutomaticReaderEnabled = Key<Bool>("YMMangaAutomaticReaderEnabled", default: false)
    static let mangaAutomaticReaderDomains = Key<[String]>("YMMangaAutomaticReaderDomains", default: [])
}

// MARK: - MangaTranslationPreferences

@MainActor
enum MangaTranslationPreferences {
    // MARK: Internal

    struct Option: Identifiable {
        let id: String
        let title: String
        var supportsPromptModes = false
    }

    static let concurrencyChoices = 1 ... 20
    static let pretranslationChoices = 1 ... 10

    static var pretranslationPageCount: Int {
        min(
            max(Defaults[.mangaPretranslationPageCount], pretranslationChoices.lowerBound),
            pretranslationChoices.upperBound
        )
    }

    static var hasAutomaticReaderDomains: Bool {
        Defaults[.mangaAutomaticReaderEnabled] && !Defaults[.mangaAutomaticReaderDomains].isEmpty
    }

    static var ocrOptions: [Option] {
        let apple = Option(
            id: ServiceType.apple.rawValue,
            title: String(localized: "setting.advance.ocr_service.apple")
        )
        let configured: [Option] = DetectManager.ocrServiceIDs.compactMap { id in
            guard let metadata = QueryServiceFactory.shared.metadata(withTypeId: id) else { return nil }
            return Option(id: id, title: metadata.title)
        }
        return [apple] + configured
    }

    static var translationOptions: [Option] {
        var seen = Set<String>()
        let storage = LocalStorage.shared()
        return windows.flatMap { storage.allServiceTypes($0) }.compactMap { id in
            guard seen.insert(id).inserted, let service = configuredTranslator(id) else { return nil }
            let title = QueryServiceFactory.shared.metadata(withTypeId: id)?.title ?? service.name()
            return Option(id: id, title: title, supportsPromptModes: service is StreamService)
        }
    }

    static func showsReaderAutomatically(at url: URL) -> Bool {
        guard Defaults[.mangaAutomaticReaderEnabled], let host = websiteDomain(for: url) else { return false }
        let matchesDomain = Defaults[.mangaAutomaticReaderDomains].contains { domain in
            host == domain || host.hasSuffix("." + domain)
        }
        guard matchesDomain else { return false }
        switch host {
        case "mangadex.org", "www.mangadex.org":
            return url.pathComponents.count >= 3 && url.pathComponents[1] == "chapter"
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
        guard !Defaults[.mangaAutomaticReaderDomains].contains(domain) else { return false }
        Defaults[.mangaAutomaticReaderDomains].append(domain)
        return true
    }

    static func clampedConcurrency(_ count: Int) -> Int {
        min(max(count, concurrencyChoices.lowerBound), concurrencyChoices.upperBound)
    }

    static func ocrService() -> QueryService? {
        let id = Defaults[.mangaOCRServiceID]
        return id.isEmpty ? DetectManager().ocrService : DetectManager.configuredOCRService(id)
    }

    static func translator() -> QueryService? {
        let id = Defaults[.mangaTranslationServiceID]
        let storage = LocalStorage.shared()
        if !id.isEmpty {
            guard windows.contains(where: { storage.allServiceTypes($0).contains(id) }) else { return nil }
            return configuredTranslator(id)
        }
        return windows.lazy.flatMap { storage.enabledServices($0) }.first { service in
            service is CustomOpenAIService && service.enabledQuery && canTranslate(service)
                && service.serviceTypeWithUniqueIdentifier() != CustomOpenAIService.bilibiliPresetID
        }
    }

    /// The secondary service, when one is chosen, configured, and different from the main one.
    static func secondaryTranslator(besides primary: QueryService) -> QueryService? {
        let id = Defaults[.mangaSecondaryTranslationServiceID]
        guard !id.isEmpty, id != primary.serviceTypeWithUniqueIdentifier() else { return nil }
        let storage = LocalStorage.shared()
        guard windows.contains(where: { storage.allServiceTypes($0).contains(id) }) else { return nil }
        return configuredTranslator(id)
    }

    static func promptMode() -> TranslationPromptMode? {
        let id = Defaults[.mangaTranslationPromptID]
        if id.isEmpty { return TranslationPromptModeStore.activeMode }
        return TranslationPromptModeStore.modes(for: .translation).first { $0.id == id }
    }

    static func translationModels(for service: StreamService) -> [String] {
        var seen = Set<String>()
        return service.selectableModels.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    static func selectedModel(for service: StreamService) -> String? {
        let id = service.serviceTypeWithUniqueIdentifier()
        guard Defaults[.mangaTranslationServiceID] == id,
              let model = Defaults[.mangaTranslationModelIDs][id],
              translationModels(for: service).contains(model) else { return nil }
        return model
    }

    static func configuredTranslator(_ id: String) -> QueryService? {
        guard let service = QueryServiceFactory.shared.service(withTypeId: id),
              canTranslate(service) else { return nil }
        service.windowType = .fixed
        return service
    }

    // MARK: Private

    private static let windows: [EZWindowType] = [.fixed, .main, .mini]

    private static func canTranslate(_ service: QueryService) -> Bool {
        service.supportedQueryType().contains(.translation) && service.serviceUsageStatus() != .alwaysOff
            && (!service.apiKeyRequirement().needsUserProvidedKey || service.hasPrivateAPIKey())
    }
}
