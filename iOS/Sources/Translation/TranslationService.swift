//
//  TranslationService.swift
//  YMtranslate iOS
//
//  OpenAI-compatible translation services, configured like the Mac app's "Custom OpenAI" services.
//  The Bilibili preset keeps the Mac app's profile id, endpoint, model and client header.
//

import Foundation
import Security

// MARK: - TranslationService

struct TranslationService: Codable, Identifiable, Equatable, Hashable {
    // MARK: Lifecycle

    init(
        uuid: String = UUID().uuidString, name: String, endpoint: String, model: String,
        models: [String] = [], enableStreaming: Bool = true
    ) {
        self.uuid = uuid
        self.name = name
        self.endpoint = endpoint
        self.model = model
        self.models = models
        self.enableStreaming = enableStreaming
    }

    // MARK: Internal

    static let bilibiliPresetUUID = "7D99E98F-ED1F-41F9-B625-992421173693"
    static let bilibiliPresetID = "CustomOpenAI#\(bilibiliPresetUUID)"

    static var bilibiliPreset: TranslationService {
        TranslationService(
            uuid: bilibiliPresetUUID, name: "", endpoint: "https://index-translate.bilibili.com/v1/chat/completions",
            model: "Index-Translate-35B-A3B", models: ["Index-Translate-35B-A3B"]
        )
    }

    let uuid: String
    var name: String
    var endpoint: String
    var model: String
    /// The models offered in the reader's model menu (the Mac app's "available models").
    var models: [String]
    var enableStreaming: Bool

    /// The Mac app's service id, `CustomOpenAI#<uuid>`.
    var id: String { "CustomOpenAI#\(uuid)" }

    var isBilibiliPreset: Bool { uuid == Self.bilibiliPresetUUID }

    var title: String {
        if isBilibiliPreset { return String(localized: "service.bilibili_translate.name") }
        return name.isEmpty ? String(localized: "custom_openai") : name
    }

    var requiresAPIKey: Bool { !isBilibiliPreset }

    var userAgent: String? {
        isBilibiliPreset && URL(string: endpoint)?.host == "index-translate.bilibili.com"
            ? "Index-Translate-Client/1.0" : nil
    }

    var apiKey: String { Keychain.read(account: id) ?? "" }

    /// Can translate: the endpoint parses and a key is present where one is needed.
    var isUsable: Bool {
        guard let url = URL(string: endpoint), url.scheme == "https" || url.scheme == "http",
              !model.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        return !requiresAPIKey || !apiKey.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Model choices without duplicates or blanks, as `MangaTranslationPreferences.translationModels`.
    var selectableModels: [String] {
        var seen = Set<String>()
        return models.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    func saveAPIKey(_ value: String) -> Bool {
        Keychain.write(value, account: id)
    }
}

// MARK: - TranslationServiceError

enum TranslationServiceError: Error, LocalizedError {
    case invalidEndpoint
    case missingKey
    case http(Int, String)
    case badResponse

    // MARK: Internal

    var errorDescription: String? {
        switch self {
        case .invalidEndpoint: String(localized: "setting.service.error.invalid_endpoint")
        case .missingKey: String(localized: "setting.service.error.missing_key")
        case let .http(code, body):
            body.isEmpty ? "HTTP \(code)" : "HTTP \(code) \(body.prefix(200))"
        case .badResponse: String(localized: "setting.service.error.bad_response")
        }
    }
}

// MARK: - OpenAICompatibleClient

/// Sends chat completions and fetches available model lists from OpenAI-compatible endpoints.
/// Streams like the Mac transport when the service has streaming on, and accepts plain JSON replies.
enum OpenAICompatibleClient {
    // MARK: Internal

    /// The chat completions URL of an OpenAI-compatible endpoint written in full or as its base: one
    /// ending at its API version (`https://host/v1`, `/v4`, `/v1beta/openai`) or at the host gets
    /// `/chat/completions` added, a `/models` URL becomes the chat one, and any other path stays as written.
    static func chatCompletions(from endpoint: String) -> URL? {
        guard let url = URL(string: endpoint.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme != nil, url.host != nil,
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return nil }
        var parts = components.path.split(separator: "/").map(String.init)
        let last = parts.last?.lowercased() ?? ""
        if parts.isEmpty {
            parts = ["v1"]
        } else if last == "models" {
            parts.removeLast()
        } else if last != "openai", last.range(of: #"^v\d+[a-z]*\d*$"#, options: .regularExpression) == nil {
            return url
        }
        components.path = "/" + (parts + ["chat", "completions"]).joined(separator: "/")
        return components.url
    }

    /// Derives the `/models` URL from a chat completions (or base) endpoint, matching the Mac app.
    static func modelsURL(from endpoint: String) throws -> URL {
        let trimmed = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let endpointURL = URL(string: trimmed),
              let scheme = endpointURL.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = endpointURL.host, !host.isEmpty,
              var components = URLComponents(url: endpointURL, resolvingAgainstBaseURL: false)
        else {
            throw TranslationServiceError.invalidEndpoint
        }

        var parts = components.path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        let lowercasedParts = parts.map { $0.lowercased() }

        if parts.isEmpty {
            parts = ["v1"]
        } else if Array(lowercasedParts.suffix(2)) == ["chat", "completions"] {
            parts.removeLast(2)
        } else if lowercasedParts.last == "completions" || lowercasedParts.last == "models" {
            parts.removeLast()
        }

        parts.append("models")
        components.fragment = nil
        components.path = "/" + parts.joined(separator: "/")

        guard let url = components.url else {
            throw TranslationServiceError.invalidEndpoint
        }
        return url
    }

    /// Fetches available model IDs from an OpenAI-compatible `/models` endpoint.
    static func fetchModels(
        endpoint: String,
        apiKey: String,
        userAgent: String? = nil
    ) async throws
        -> [String] {
        let url = try modelsURL(from: endpoint)
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)

        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let userAgent { request.setValue(userAgent, forHTTPHeaderField: "User-Agent") }
        if !trimmedKey.isEmpty {
            request.setValue("Bearer \(trimmedKey)", forHTTPHeaderField: "Authorization")
            request.setValue(trimmedKey, forHTTPHeaderField: "api-key")
        }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw TranslationServiceError.badResponse
        }
        guard (200 ... 299).contains(http.statusCode) else {
            if let apiError = try? JSONDecoder().decode(APIError.self, from: data), !apiError.error.message.isEmpty {
                throw TranslationServiceError.http(http.statusCode, apiError.error.message)
            }
            let raw = String(decoding: data.prefix(4096), as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            throw TranslationServiceError.http(http.statusCode, raw)
        }

        let rawIDs: [String]
        if let standard = try? JSONDecoder().decode(ModelListResponse.self, from: data) {
            rawIDs = standard.data.map(\.id)
        } else if let alternate = try? JSONDecoder().decode(AlternateModelListResponse.self, from: data) {
            rawIDs = alternate.models.compactMap { $0.id ?? $0.name }
        } else {
            throw TranslationServiceError.badResponse
        }

        var seen = Set<String>()
        return rawIDs
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    static func complete(
        service: TranslationService, model: String, messages: [ChatMessage]
    ) async throws
        -> String {
        guard let url = chatCompletions(from: service.endpoint), url.scheme == "https" || url.scheme == "http" else {
            throw TranslationServiceError.invalidEndpoint
        }
        let key = service.apiKey
        if service.requiresAPIKey, key.isEmpty { throw TranslationServiceError.missingKey }

        var request = URLRequest(url: url, timeoutInterval: 60)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let agent = service.userAgent { request.setValue(agent, forHTTPHeaderField: "User-Agent") }
        if !key.isEmpty {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            request.setValue(key, forHTTPHeaderField: "api-key")
        }
        request.httpBody = try JSONEncoder().encode(Body(
            model: model,
            messages: messages,
            stream: service.enableStreaming
        ))

        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw TranslationServiceError.badResponse }
        guard (200 ... 299).contains(http.statusCode) else {
            var body = Data()
            for try await byte in bytes {
                guard body.count < 4096 else { break }
                body.append(byte)
            }
            throw TranslationServiceError.http(http.statusCode, String(decoding: body, as: UTF8.self))
        }

        if http.mimeType?.lowercased() == "text/event-stream" {
            var text = ""
            for try await line in bytes.lines {
                try Task.checkCancellation()
                guard line.hasPrefix("data:") else { continue }
                let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                if payload == "[DONE]" { break }
                guard let data = payload.data(using: .utf8) else { continue }
                if let chunk = try? JSONDecoder().decode(StreamChunk.self, from: data) {
                    text += chunk.choices.first?.delta.content ?? ""
                } else if let error = try? JSONDecoder().decode(APIError.self, from: data) {
                    throw TranslationServiceError.http(http.statusCode, error.error.message)
                }
            }
            return stripThinking(text)
        }

        var data = Data()
        for try await byte in bytes { data.append(byte) }
        guard let reply = try? JSONDecoder().decode(Completion.self, from: data) else {
            throw TranslationServiceError.badResponse
        }
        return stripThinking(reply.choices.first?.message.content ?? "")
    }

    // MARK: Private

    private struct Body: Encodable {
        let model: String
        let messages: [ChatMessage]
        let stream: Bool
    }

    private struct StreamChunk: Decodable {
        struct Choice: Decodable {
            struct Delta: Decodable { let content: String? }

            let delta: Delta
        }

        let choices: [Choice]
    }

    private struct Completion: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable { let content: String? }

            let message: Message
        }

        let choices: [Choice]
    }

    private struct APIError: Decodable {
        struct Detail: Decodable { let message: String }

        let error: Detail
    }

    private struct ModelListResponse: Decodable {
        struct Item: Decodable { let id: String }

        let data: [Item]
    }

    private struct AlternateModelListResponse: Decodable {
        struct Item: Decodable {
            let id: String?
            let name: String?
        }

        let models: [Item]
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        // The reader runs up to 20 translation slots at once.
        configuration.httpMaximumConnectionsPerHost = 24
        configuration.timeoutIntervalForRequest = 60
        return URLSession(configuration: configuration)
    }()

    /// Drops a leading `<think>…</think>` block that some reasoning models put in the content.
    private static func stripThinking(_ text: String) -> String {
        guard let end = text.range(of: "</think>"), text.trimmingCharacters(in: .whitespaces).hasPrefix("<think>")
        else { return text }
        return String(text[end.upperBound...])
    }
}

// MARK: - Keychain

/// API keys are kept in the iOS Keychain, not in preferences.
enum Keychain {
    // MARK: Internal

    static func read(account: String) -> String? {
        // Every translation request asks for its key; keep reads off the Keychain after the first.
        cache.withLock { values in
            if let cached = values[account] { return cached.isEmpty ? nil : cached }
            var query = baseQuery(account)
            query[kSecReturnData as String] = true
            query[kSecMatchLimit as String] = kSecMatchLimitOne
            var item: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &item)
            if status == errSecItemNotFound { values[account] = "" }
            guard status == errSecSuccess, let data = item as? Data,
                  let value = String(data: data, encoding: .utf8) else { return nil }
            values[account] = value
            return value
        }
    }

    static func write(_ value: String, account: String) -> Bool {
        cache.withLock { values in
            if values[account] == value { return true }
            let query = baseQuery(account)
            if value.isEmpty {
                let status = SecItemDelete(query as CFDictionary)
                guard status == errSecSuccess || status == errSecItemNotFound else { return false }
            } else {
                let data = Data(value.utf8)
                let attributes = [kSecValueData as String: data]
                let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
                if status == errSecItemNotFound {
                    var item = query
                    item[kSecValueData as String] = data
                    item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
                    guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { return false }
                } else if status != errSecSuccess {
                    return false
                }
            }
            values[account] = value
            return true
        }
    }

    // MARK: Private

    private static let cache = LockedDictionary()

    private static func baseQuery(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.ymtranslate.ios.api-key",
            kSecAttrAccount as String: account,
        ]
    }
}

// MARK: - LockedDictionary

private final class LockedDictionary: @unchecked Sendable {
    // MARK: Internal

    func withLock<T>(_ body: (inout [String: String]) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body(&values)
    }

    // MARK: Private

    private let lock = NSLock()
    private var values: [String: String] = [:]
}
