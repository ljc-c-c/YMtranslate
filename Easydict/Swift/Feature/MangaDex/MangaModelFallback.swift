//
//  MangaModelFallback.swift
//  Easydict
//
//  When the chosen language model keeps failing (blocked upstream, out of quota, gone), the manga
//  reader carries on with the service's next model instead of leaving the page untranslated.
//

import Foundation

// MARK: - MangaModelFallback

/// Per page: which models failed, and the switch to tell the user about.
@MainActor
final class MangaModelFallback {
    // MARK: Internal

    /// "<failed> failed, using <model>" for the page's notice, once a switch happened.
    private(set) var note: String?

    /// The model a worker starts with: the chosen one, or what replaced it within the last ten minutes.
    static func startModel(for stream: StreamService) -> String {
        let chosen = MangaTranslationPreferences.selectedModel(for: stream) ?? stream.model
        let key = key(stream, chosen)
        guard let replacement = replacements[key] else { return chosen }
        guard replacement.until > .now else {
            replacements[key] = nil
            return chosen
        }
        return replacement.model
    }

    /// After `error` exhausted the retries of `worker` on `failed` (the model its request used), points every
    /// worker of its service at the next model not yet failed on this page. False when the network is down (no model would do better),
    /// the service has no other model, or all of them failed.
    func move(_ translators: [QueryService], worker: Int, failed: String?, after error: Error) -> Bool {
        guard let stream = translators[worker] as? StreamService, let failed,
              ReaderError.translationFailure(error) != ReaderError.network else { return false }
        let profile = stream.serviceTypeWithUniqueIdentifier()
        // Another worker of the service may already have moved on from this model.
        if let current = current[profile], current != failed {
            stream.translationModelOverride = current
            return true
        }
        let chosen = chosen[profile] ?? failed
        self.chosen[profile] = chosen
        tried[profile, default: []].insert(failed)
        let models = MangaTranslationPreferences.translationModels(for: stream)
        let start = models.firstIndex(of: failed).map { $0 + 1 } ?? 0
        guard let next = (models[start...] + models[..<start]).first(where: {
            !tried[profile, default: []].contains($0)
        }) else { return false }
        current[profile] = next
        for case let other as StreamService in translators where other.serviceTypeWithUniqueIdentifier() == profile {
            other.translationModelOverride = next
        }
        Self.replacements[Self.key(stream, chosen)] = (next, .now + .seconds(600))
        logInfo("MangaDex: \(failed) kept failing, switching to \(next)")
        note = String(
            localized: "mangadex.translation.model_switched \(stream.modelSelectionTitle(for: failed)) \(stream.modelSelectionTitle(for: next))"
        )
        return true
    }

    // MARK: Private

    /// Session-wide: a model that failed stays replaced for a while, so the next pages skip the retries.
    private static var replacements: [String: (model: String, until: ContinuousClock.Instant)] = [:]

    private var tried: [String: Set<String>] = [:]
    private var current: [String: String] = [:]
    private var chosen: [String: String] = [:]

    private static func key(_ stream: StreamService, _ model: String) -> String {
        stream.serviceTypeWithUniqueIdentifier() + "|" + model
    }
}

extension ReaderError {
    /// The failure a network problem maps to, which another model would not fix.
    static var network: ReaderError {
        .translationRefused(String(localized: "mangadex.translation.service_failed_network"))
    }

    /// A refusal (blocked upstream, bad key, no quota): asking the same model again will not change it, so
    /// the page moves on to the next model at once.
    static var rejected: ReaderError {
        .translationRefused(String(localized: "mangadex.translation.service_failed_rejected"))
    }
}
