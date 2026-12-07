//
//  MangaDexChapterPages.swift
//  YMtranslate iOS
//
//  An in-memory assignment from the public MangaDex@Home chapter endpoint (ported from the Mac app,
//  with URLSession in place of Alamofire).
//

import Foundation

// MARK: - MangaDexChapterPages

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
        guard let endpoint = URL(string: "https://api.mangadex.org/at-home/server/\(chapter)?forcePort443=true") else {
            throw ReaderError.noImages
        }
        var request = URLRequest(url: endpoint, timeoutInterval: 6)
        request.setValue("YMtranslate", forHTTPHeaderField: "User-Agent")
        let data = try await HTTP.data(for: request)
        let delivery = try JSONDecoder().decode(Delivery.self, from: data)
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
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("YMtranslate", forHTTPHeaderField: "User-Agent")
        request.setValue("https://mangadex.org/", forHTTPHeaderField: "Referer")
        return try await HTTP.data(for: request)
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

// MARK: - HTTP

/// Plain GET requests that refuse redirects and non-2xx answers, like the Mac app's
/// `AF.request(...).redirect(.doNotFollow).validate()`.
enum HTTP {
    // MARK: Internal

    static func data(for request: URLRequest, followRedirects: Bool = false) async throws -> Data {
        let session = followRedirects ? URLSession.shared : noRedirectSession
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200 ... 299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return data
    }

    // MARK: Private

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _: URLSession, task _: URLSessionTask, willPerformHTTPRedirection _: HTTPURLResponse,
            newRequest _: URLRequest, completionHandler: @escaping (URLRequest?) -> ()
        ) {
            completionHandler(nil)
        }
    }

    private static let noRedirectSession = URLSession(
        configuration: .default, delegate: NoRedirect(), delegateQueue: nil
    )
}
