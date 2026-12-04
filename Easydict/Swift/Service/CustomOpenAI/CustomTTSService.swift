//
//  Copyright © 2026 izual. All rights reserved.
//

import CryptoKit
import Defaults
import Foundation

extension ServiceType {
    /// A user-configured OpenAI-compatible speech endpoint. Used only as a TTS service,
    /// so it is created on demand by `QueryServiceFactory` and never listed as a translator.
    static let customTTS = ServiceType(rawValue: "CustomTTS")
}

extension Defaults.Keys {
    /// The selected TTS service id: a built-in type ("Youdao", "Apple", ...), `CustomTTS#<profile id>`
    /// or `BobPlugin#<plugin id>`. Empty until migrated from `defaultTTSServiceType`, see `TTSSelection`.
    static let ttsServiceID = Key<String>("YMTTSServiceID", default: "")

    // Single custom TTS settings of earlier builds; migrated into the first `CustomTTSProfile`.
    static let customTTSEndpoint = Key<String>(
        "YMCustomTTSEndpoint", default: "https://api.openai.com/v1/audio/speech"
    )
    static let customTTSAPIKey = Key<String>("YMCustomTTSAPIKey", default: "")
    static let customTTSModel = Key<String>("YMCustomTTSModel", default: "gpt-4o-mini-tts")
    static let customTTSVoice = Key<String>("YMCustomTTSVoice", default: "alloy")
    static let customTTSSpeed = Key<Double>("YMCustomTTSSpeed", default: 1.0)
}

// MARK: - CustomTTSProfile

/// One OpenAI-compatible speech endpoint configured on the Text to Speech page.
struct CustomTTSProfile: Codable, Identifiable, Hashable {
    var id = UUID().uuidString
    var name = ""
    var endpoint = "https://api.openai.com/v1/audio/speech"
    var apiKey = ""
    var model = "gpt-4o-mini-tts"
    var voice = "alloy"
    var speed = 1.0

    var serviceID: String { "\(ServiceType.customTTS.rawValue)#\(id)" }

    var displayName: String {
        name.trimmingCharacters(in: .whitespaces).isEmpty ? String(localized: "custom_tts.name") : name
    }
}

// MARK: - CustomTTSProfileStore

/// Persists custom TTS profiles as JSON in user defaults.
enum CustomTTSProfileStore {
    // MARK: Internal

    static var profiles: [CustomTTSProfile] {
        get {
            if let data = UserDefaults.standard.data(forKey: key),
               let profiles = try? JSONDecoder().decode([CustomTTSProfile].self, from: data) {
                return profiles
            }
            return migratedLegacyProfiles()
        }
        set {
            let data = try? JSONEncoder().encode(newValue)
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    static func profile(id: String) -> CustomTTSProfile? {
        let all = profiles
        return id.isEmpty ? all.first : all.first { $0.id == id }
    }

    // MARK: Private

    private static let key = "YMCustomTTSProfiles"

    /// Earlier builds stored one custom endpoint in separate keys; keep it as the first profile.
    private static func migratedLegacyProfiles() -> [CustomTTSProfile] {
        let hasLegacy = UserDefaults.standard.object(forKey: "YMCustomTTSEndpoint") != nil
            || UserDefaults.standard.object(forKey: "YMCustomTTSAPIKey") != nil
            || Defaults[.defaultTTSServiceType] == .custom
        guard hasLegacy else { return [] }
        let profile = CustomTTSProfile(
            endpoint: Defaults[.customTTSEndpoint],
            apiKey: Defaults[.customTTSAPIKey],
            model: Defaults[.customTTSModel],
            voice: Defaults[.customTTSVoice],
            speed: Defaults[.customTTSSpeed]
        )
        profiles = [profile]
        return [profile]
    }
}

// MARK: - TTSSelection

/// Resolves the selected TTS service id, migrating the older enum setting on first use.
enum TTSSelection {
    static var currentID: String {
        let id = Defaults[.ttsServiceID]
        if !id.isEmpty {
            return id
        }
        let legacy = Defaults[.defaultTTSServiceType]
        if legacy == .custom {
            return CustomTTSProfileStore.profiles.first?.serviceID ?? ServiceType.youdao.rawValue
        }
        return legacy.rawValue
    }
}

// MARK: - CustomTTSService

/// Text to speech through any OpenAI-compatible `/v1/audio/speech` endpoint
/// (OpenAI, SiliconFlow, openai-edge-tts, Kokoro-FastAPI, ...).
@objc(EZCustomTTSService)
final class CustomTTSService: QueryService {
    // MARK: Public

    public override func serviceType() -> ServiceType {
        .customTTS
    }

    public override func name() -> String {
        CustomTTSProfileStore.profile(id: uuid)?.displayName ?? String(localized: "custom_tts.name")
    }

    public override func link() -> String? {
        nil
    }

    public override func supportLanguagesDictionary() -> MMOrderedDictionary {
        MMOrderedDictionary()
    }

    // MARK: Internal

    /// Returns the path of a local audio file, which the audio player plays directly.
    override func textToAudio(_ text: String, fromLanguage _: Language, accent _: String?) async throws -> String? {
        try await synthesize(text).path
    }

    /// Accepts either the full speech URL or a base URL such as `https://api.example.com/v1`.
    static func normalizedEndpoint(_ value: String) -> String {
        var endpoint = value.trimmingCharacters(in: .whitespacesAndNewlines)
        while endpoint.hasSuffix("/") {
            endpoint.removeLast()
        }
        if !endpoint.isEmpty, !endpoint.hasSuffix("/audio/speech") {
            endpoint += "/audio/speech"
        }
        return endpoint
    }

    /// Requests speech for `text` and returns its MP3 file. Settings previews always call the endpoint.
    func synthesize(_ text: String, useCache: Bool = true) async throws -> URL {
        guard let profile = CustomTTSProfileStore.profile(id: uuid) else {
            throw QueryError(type: .parameter, message: String(localized: "custom_tts.error.no_profile"))
        }
        let input = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxInputLength))
        guard !input.isEmpty else {
            throw QueryError(type: .parameter, message: "Text is empty")
        }

        let endpoint = Self.normalizedEndpoint(profile.endpoint)
        guard let url = URL(string: endpoint), url.scheme?.hasPrefix("http") == true else {
            throw QueryError(type: .parameter, message: String(localized: "custom_tts.error.invalid_endpoint"))
        }
        let model = profile.model.trimmingCharacters(in: .whitespaces)
        let voice = profile.voice.trimmingCharacters(in: .whitespaces)
        let speed = min(max(profile.speed, 0.25), 4)
        let apiKey = profile.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)

        let cacheKey = [profile.id, endpoint, model, voice, "\(speed)", apiKey, input].joined(separator: "\n")
        let cacheURL = try Self.cacheFileURL(for: cacheKey)
        if useCache, FileManager.default.fileExists(atPath: cacheURL.path) {
            return cacheURL
        }

        var body: [String: Any] = ["input": input, "response_format": "mp3"]
        if !model.isEmpty { body["model"] = model }
        if !voice.isEmpty { body["voice"] = voice }
        if speed != 1 { body["speed"] = speed }

        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        let http = response as? HTTPURLResponse
        let contentType = http?.value(forHTTPHeaderField: "Content-Type") ?? ""
        let succeeded = (200 ... 299).contains(http?.statusCode ?? 0)
        guard succeeded, !data.isEmpty, !contentType.contains("json"), !contentType.contains("text") else {
            throw QueryError(
                type: .api,
                message: "HTTP \(http?.statusCode ?? 0)",
                errorDataMessage: String(data: data.prefix(500), encoding: .utf8)
            )
        }

        try data.write(to: cacheURL, options: .atomic)
        Self.trimCache(in: cacheURL.deletingLastPathComponent())
        return cacheURL
    }

    // MARK: Private

    /// OpenAI's limit for one speech request.
    private static let maxInputLength = 4096

    private static let maxCachedFiles = 300

    private static func cacheFileURL(for key: String) throws -> URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let directory = caches
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "com.ymtranslate.app")
            .appendingPathComponent("CustomTTS")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let hash = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent("\(hash.prefix(32)).mp3")
    }

    /// Keeps the cache bounded by deleting the oldest files.
    private static func trimCache(in directory: URL) {
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: keys
        ), files.count > maxCachedFiles else { return }

        let sorted = files.sorted {
            let lhs = (try? $0.resourceValues(forKeys: Set(keys)).contentModificationDate) ?? .distantPast
            let rhs = (try? $1.resourceValues(forKeys: Set(keys)).contentModificationDate) ?? .distantPast
            return lhs < rhs
        }
        for file in sorted.prefix(files.count - maxCachedFiles) {
            try? FileManager.default.removeItem(at: file)
        }
    }
}
