//
//  URL+IsValid.swift
//  Easydict
//
//  Created by tisfeng on 2024/3/24.
//  Copyright © 2024 izual. All rights reserved.
//

import Foundation

extension URL {
    var isValid: Bool {
        scheme != nil && host != nil
    }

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

    /// Get true base URL, such as `http://localhost:11434/v1/chat/completions` return `http://localhost:11434`
    ///
    /// From `https://stackoverflow.com/a/15897956/8378840`
    var rootURL: URL? {
        URL(string: "/", relativeTo: self)?.absoluteURL
    }
}
