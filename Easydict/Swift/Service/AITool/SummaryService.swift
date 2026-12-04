//
//  SummaryService.swift
//  Easydict
//
//  Created by Jerry on 2024-07-11.
//  Copyright © 2024 izual. All rights reserved.
//

import Foundation

// swiftlint:disable line_length

@objc(EZSummaryService)
class SummaryService: AIToolService {
    // MARK: Public

    public override func name() -> String {
        NSLocalizedString("summary_service", comment: "")
    }

    public override func serviceType() -> ServiceType {
        .summary
    }

    // MARK: Internal

    override var promptModeScope: PromptModeScope {
        .summary
    }

    override func chatMessageDicts(_ chatQuery: ChatQueryParam) -> [ChatMessage] {
        let (text, _, _, _, enableSystemPrompt) = chatQuery.unpack()
        let answerLanguage = MyConfiguration.shared.firstLanguage
        let defaultUserPrompt = "Summarize in \(answerLanguage.rawValue):\n\n\(text)"
        return aiToolChatMessageDicts(
            defaultUserPrompt: defaultUserPrompt,
            enableSystemPrompt: enableSystemPrompt
        )
    }
}

// swiftlint:enable line_length
