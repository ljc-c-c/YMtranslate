//
//  MangaOCRService.swift
//  YMtranslate iOS
//
//  The OCR choices of the Mac app's manga reader: Apple OCR and the two on-device ONNX models
//  (PP-OCRv5 "general" and manga-ocr "Japanese manga"). The models are bundled with the app.
//

import CoreGraphics
import Foundation
@preconcurrency import Vision

// MARK: - OCRResult

struct OCRResult {
    let lines: [String]
    let mergedText: String
    /// The language the OCR reports, or `.auto` when it cannot tell.
    let from: Language
}

// MARK: - OCRError

enum OCRError: Error {
    case noResult
    case timeout
    case unavailable
}

// MARK: - MangaOCRService

enum MangaOCRService: String, CaseIterable, Identifiable {
    case apple = "Apple"
    case general = "LocalOCR#paddle-general"
    case manga = "LocalOCR#manga"

    // MARK: Internal

    var id: String { rawValue }

    var title: String {
        switch self {
        case .apple: String(localized: "setting.advance.ocr_service.apple")
        case .general: String(localized: "local_ocr.general.title")
        case .manga: String(localized: "local_ocr.manga.title")
        }
    }

    /// Short title used in the reader's OCR menu (the Mac query window switcher titles).
    var shortTitle: String {
        switch self {
        case .apple: String(localized: "setting.advance.ocr_service.apple")
        case .general: String(localized: "local_ocr.general.short")
        case .manga: String(localized: "local_ocr.manga.short")
        }
    }

    var subtitle: String {
        switch self {
        case .apple: String(localized: "ocr.apple.subtitle")
        case .general: String(localized: "local_ocr.general.subtitle")
        case .manga: String(localized: "local_ocr.manga.subtitle")
        }
    }

    var usesLocalModel: Bool { true }

    static func releaseUnusedModels(keeping selection: Self? = nil) {
        if selection != .general { generalEngine.remove() }
        if selection != .manga { mangaEngine.remove() }
    }

    func ocr(_ image: CGImage, from: Language) async throws -> OCRResult {
        switch self {
        case .apple:
            return try await AppleOCR.recognize(image, from: from)
        case .general, .manga:
            return try await recognizeLocally(image, from: from)
        }
    }

    /// Loads this OCR's model in the background so the first bubble does not wait for it.
    func warmUp() {
        switch self {
        case .apple: break
        case .general: Self.generalEngine.value().warmUp(manga: false)
        case .manga: Self.mangaEngine.value().warmUp(manga: true)
        }
    }

    // MARK: Private

    private static let generalEngine = ReaderModelCache { LocalOCREngine(directory: modelDirectory("paddle-general")) }
    private static let mangaEngine = ReaderModelCache { LocalOCREngine(directory: modelDirectory("manga")) }

    private static func modelDirectory(_ name: String) -> URL {
        Bundle.main.resourceURL!.appendingPathComponent("Models", isDirectory: true)
            .appendingPathComponent(name, isDirectory: true)
    }

    /// `LocalOCRService.ocr` from the Mac app.
    private func recognizeLocally(_ image: CGImage, from: Language) async throws -> OCRResult {
        let model = self
        let work = Task.detached(priority: .userInitiated) { () throws -> [String] in
            try Task.checkCancellation()
            switch model {
            case .general: return try await Self.generalEngine.value().recognizeGeneral(image)
            default: return [try Self.mangaEngine.value().recognizeManga(image)]
            }
        }
        let lines = try await withTaskCancellationHandler {
            do {
                return try await Task.withTimeout(seconds: 12) { try await work.value }
            } catch is TaskTimeoutError {
                work.cancel()
                try Task.checkCancellation()
                throw OCRError.timeout
            }
        } onCancel: {
            work.cancel()
        }
        try Task.checkCancellation()

        let text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw OCRError.noResult }
        let language: Language = self == .manga ? .japanese : (from == .auto ? Language.detect(text) : from)
        return OCRResult(lines: lines, mergedText: text, from: language)
    }
}

// MARK: - AppleOCR

/// Apple's Vision text recognition, accurate level with language correction, as on the Mac.
private enum AppleOCR {
    // MARK: Internal

    static func recognize(_ image: CGImage, from: Language) async throws -> OCRResult {
        let observations: [VNRecognizedTextObservation] = try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = true
                if from == .auto {
                    request.automaticallyDetectsLanguage = true
                    request.recognitionLanguages = ["ja-JP", "zh-Hans", "zh-Hant", "en-US", "ko-KR"]
                } else {
                    request.recognitionLanguages = [visionCode(from)]
                }
                do {
                    try VNImageRequestHandler(cgImage: image).perform([request])
                    continuation.resume(returning: request.results ?? [])
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
        try Task.checkCancellation()
        // Top to bottom, then left to right on the same line.
        let sorted = observations.sorted { lhs, rhs in
            let l = lhs.boundingBox, r = rhs.boundingBox
            return abs(l.midY - r.midY) < min(l.height, r.height) / 2 ? l.minX < r.minX : l.midY > r.midY
        }
        let lines = sorted.compactMap { $0.topCandidates(1).first?.string }
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let text = lines.joined(separator: "\n")
        guard !text.isEmpty else { throw OCRError.noResult }
        return OCRResult(lines: lines, mergedText: text, from: from == .auto ? Language.detect(text) : from)
    }

    // MARK: Private

    private static func visionCode(_ language: Language) -> String {
        switch language {
        case .simplifiedChinese: "zh-Hans"
        case .traditionalChinese: "zh-Hant"
        case .japanese: "ja-JP"
        case .korean: "ko-KR"
        case .french: "fr-FR"
        case .spanish: "es-ES"
        case .portuguese: "pt-BR"
        case .german: "de-DE"
        case .italian: "it-IT"
        case .russian: "ru-RU"
        case .vietnamese: "vi-VT"
        case .thai: "th-TH"
        default: "en-US"
        }
    }
}
