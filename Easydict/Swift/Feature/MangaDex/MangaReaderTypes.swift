//
//  Copyright © 2026 izual. All rights reserved.
//

import CoreGraphics
import Foundation

// MARK: - ReaderError

enum ReaderError: LocalizedError, Equatable {
    case wrongPage, browser, chromeJavaScriptDisabled, automationDenied, noImages, noTranslator,
         noBubbles, pageChanged, cancelled, service, bubbleDetectionFailed, noOCRText, ocrFailed, translationFailed,
         ocrUnavailable, translatorUnavailable, promptUnavailable, deepLRateLimited, sameLanguage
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
        case .sameLanguage: String(localized: "mangadex.translation.same_language")
        case let .translationRefused(message): message
        }
    }

    /// Why a translation request failed, in words the user can act on: a rate limit, a refused key or
    /// quota, no network; otherwise the service's own message.
    static func translationFailure(_ error: Error) -> ReaderError {
        let query = error as? QueryError
        if query?.type == .missingSecretKey {
            return .translationRefused(String(localized: "mangadex.translation.service_failed_rejected"))
        }
        let urlCodes: Set<URLError.Code> = [
            .timedOut, .notConnectedToInternet, .networkConnectionLost, .cannotFindHost,
            .cannotConnectToHost, .dnsLookupFailed, .secureConnectionFailed,
        ]
        if query?.type == .timeout || (error as? URLError).map({ urlCodes.contains($0.code) }) == true {
            return .translationRefused(String(localized: "mangadex.translation.service_failed_network"))
        }
        let detail = [query?.message, query?.errorDataMessage, error.localizedDescription]
            .compactMap { $0 }.joined(separator: " ")
        let text = detail.lowercased()
        let has = { (words: [String]) in words.contains { text.contains($0) } }
        if has(["429", "rate limit", "rate_limit", "too many requests", "ratelimit"]) {
            return .translationRefused(String(localized: "mangadex.translation.service_failed_rate_limited"))
        }
        if has([
            "401",
            "403",
            "unauthorized",
            "forbidden",
            "invalid api key",
            "invalid_api_key",
            "incorrect api key",
            "api key",
            "quota",
            "insufficient",
            "balance",
            "余额",
            "额度",
        ]) {
            return .translationRefused(String(localized: "mangadex.translation.service_failed_rejected"))
        }
        if has(["timed out", "timeout", "offline", "network", "超时"]) {
            return .translationRefused(String(localized: "mangadex.translation.service_failed_network"))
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

// MARK: - TranslationTiming

/// Per-request durations of one translation pass, for the timing log.
@MainActor
final class TranslationTiming {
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

// MARK: - ReaderArea

struct ReaderArea: Codable {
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

// MARK: - ModelMenuItem

struct ModelMenuItem: Encodable {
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

enum ModelSelection {
    case ocr(String)
    case translation(service: String, model: String?)
    /// The manga's language for OCR and translation (`Language.rawValue`; "auto" detects it).
    case language(String)
}

// MARK: - ReaderRequest

struct ReaderRequest: Encodable {
    let token: String
    let route: String
    let manual: Bool
    let automatic: Bool
    let pretranslation: Bool
}

// MARK: - ReaderFinish

struct ReaderFinish: Encodable {
    let token: String
    let cancelled: Bool
    let pause: Bool
}

// MARK: - ModelMenuRequest

struct ModelMenuRequest: Encodable {
    let token: String
    let action: String
    let items: [ModelMenuItem]
    let search: [String: String]
}
