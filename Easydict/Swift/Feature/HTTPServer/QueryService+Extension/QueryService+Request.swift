//
//  QueryService+Extension.swift
//  Easydict
//
//  Created by tisfeng on 2024/7/22.
//  Copyright © 2024 izual. All rights reserved.
//

import Foundation

extension QueryService {
    /// Translates text, detecting the source language first when it is auto.
    func translate(
        _ text: String,
        from: Language,
        to: Language,
        enablePrehandle: Bool
    ) async throws
        -> QueryResult {
        var sourceLanguage = from
        if from == .auto {
            let queryModel = try await DetectManager().detectText(text)
            sourceLanguage = queryModel.detectedLanguage
        }

        if enablePrehandle {
            let (prehandled, result) = try await prehandleQueryText(
                text,
                from: sourceLanguage,
                to: to
            )
            if prehandled {
                logInfo("prehandled query text: \(text.prefix200)")
                return result
            }
        }

        return try await translate(text, from: sourceLanguage, to: to)
    }
}
