//
//  Copyright © 2026 izual. All rights reserved.
//

import Alamofire
import Foundation

// MARK: - MangaDexChapterPages

/// An in-memory assignment from the public MangaDex@Home chapter endpoint.
struct MangaDexChapterPages {
    // MARK: Internal

    struct Index: Encodable {
        let chapter: String
        let files: [String]
        let dataSaver: [String]
        let expiresAfter: Int
    }

    let chapterID: UUID

    var index: Index {
        Index(
            chapter: chapterID.uuidString.lowercased(),
            files: files,
            dataSaver: dataSaver,
            expiresAfter: remainingSeconds
        )
    }

    var remainingSeconds: Int {
        max(0, Int(ContinuousClock.now.duration(to: expiresAt).components.seconds))
    }

    static func load(chapterID: UUID) async throws -> Self {
        let chapter = chapterID.uuidString.lowercased()
        guard let endpoint = URL(string: "https://api.mangadex.org/at-home/server/\(chapter)") else {
            throw ReaderError.noImages
        }
        let delivery = try await AF.request(
            endpoint, parameters: ["forcePort443": true],
            headers: ["User-Agent": "YMtranslate"], requestModifier: { $0.timeoutInterval = 6 }
        ).redirect(using: Redirector(behavior: .doNotFollow)).validate().serializingDecodable(Delivery.self).value
        guard let host = delivery.baseUrl.host?.lowercased(), delivery.baseUrl.scheme == "https",
              host == "uploads.mangadex.org" || host.hasSuffix(".mangadex.network") || host.hasSuffix(".mangadex.org"),
              delivery.baseUrl.user == nil, delivery.baseUrl.password == nil,
              delivery.baseUrl.query == nil, delivery.baseUrl.fragment == nil,
              isPathSegment(delivery.chapter.hash),
              !delivery.chapter.data.isEmpty, delivery.chapter.data.allSatisfy(isPathSegment)
        else { throw ReaderError.noImages }

        let duration = 8 * 60
        return Self(
            chapterID: chapterID, baseURL: delivery.baseUrl, hash: delivery.chapter.hash,
            files: delivery.chapter.data, dataSaver: delivery.chapter.dataSaver ?? [],
            expiresAt: .now.advanced(by: .seconds(duration))
        )
    }

    func imageData(page: Int) async throws -> Data {
        guard remainingSeconds > 0, page > 0, page <= files.count else { throw ReaderError.noImages }
        let url = baseURL.appendingPathComponent("data").appendingPathComponent(hash)
            .appendingPathComponent(files[page - 1])
        return try await AF.request(
            url, headers: ["User-Agent": "YMtranslate", "Referer": "https://mangadex.org/"],
            requestModifier: { $0.timeoutInterval = 10 }
        ).redirect(using: Redirector(behavior: .doNotFollow)).validate().serializingData().value
    }

    // MARK: Private

    private struct Delivery: Decodable {
        struct Chapter: Decodable {
            let hash: String
            let data: [String]
            let dataSaver: [String]?
        }

        let baseUrl: URL
        let chapter: Chapter
    }

    private let baseURL: URL
    private let hash: String
    private let files: [String]
    private let dataSaver: [String]
    private let expiresAt: ContinuousClock.Instant

    private static func isPathSegment(_ value: String) -> Bool {
        value.range(of: #"\A[A-Za-z0-9_-][A-Za-z0-9_.-]*\z"#, options: .regularExpression) != nil
    }
}

// MARK: - ReaderImageDownloads

/// Downloads page images the browser cannot copy through its canvas, without reusing app credentials.
struct ReaderImageDownloads {
    // MARK: Lifecycle

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        self.session = Session(configuration: configuration)
    }

    // MARK: Internal

    func data(from source: String, in tab: ReaderTab) async throws -> Data {
        guard let url = URL(string: source), Self.allows(url, http: tab.url.scheme == "http") else {
            throw ReaderError.noImages
        }
        return try await session.request(url, headers: ["Referer": tab.origin + "/"], requestModifier: {
            $0.timeoutInterval = 10
        }).redirect(using: .modify { _, request, response in
            guard let target = request.url, Self.allows(target, http: response.url?.scheme == "http") else {
                return nil
            }
            return request
        }).validate().serializingData().value
    }

    // MARK: Private

    private let session: Session

    /// Keep cross-origin CDN downloads available while blocking local names and literal addresses.
    private static func allows(_ url: URL, http: Bool) -> Bool {
        guard url.scheme == "https" || (http && url.scheme == "http"),
              url.user == nil, url.password == nil, let host = url.host?.lowercased(), !host.contains(":") else {
            return false
        }
        let labels = host.split(separator: ".")
        guard labels.count > 1, let suffix = labels.last, suffix.first?.isLetter == true else { return false }
        return !["arpa", "internal", "lan", "local", "localdomain", "localhost"].contains(suffix)
    }
}
