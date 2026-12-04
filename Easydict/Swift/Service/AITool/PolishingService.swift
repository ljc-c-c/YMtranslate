//
//  PolishingService.swift
//  Easydict
//
//  Created by Jerry on 2024-07-11.
//  Copyright © 2024 izual. All rights reserved.
//

import Foundation

// swiftlint:disable line_length

@objc(EZPolishingService)
class PolishingService: AIToolService {
    // MARK: Public

    public override func name() -> String {
        NSLocalizedString("polishing_service", comment: "")
    }

    public override func serviceType() -> ServiceType {
        .polishing
    }

    // MARK: Internal

    override var promptModeScope: PromptModeScope {
        .polishing
    }

    override func chatMessageDicts(_ chatQuery: ChatQueryParam) -> [ChatMessage] {
        let (text, sourceLanguage, _, _, enableSystemPrompt) = chatQuery.unpack()
        let defaultUserPrompt = "Polish this \(sourceLanguage.queryLanguageName) text:\n\n\(text)"
        return aiToolChatMessageDicts(
            defaultUserPrompt: defaultUserPrompt,
            enableSystemPrompt: enableSystemPrompt
        )
    }
}

// swiftlint:enable line_length
