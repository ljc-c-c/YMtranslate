//
//  ExplainService.swift
//  Easydict
//
//  Created by tisfeng on 2026/9/26.
//  Copyright © 2026 izual. All rights reserved.
//

import Defaults
import Foundation

// swiftlint:disable line_length

@objc(EZExplainService)
class ExplainService: AIToolService {
    // MARK: Public

    public override func name() -> String {
        NSLocalizedString("explain_service", comment: "")
    }

    public override func serviceType() -> ServiceType {
        .explain
    }

    // MARK: Internal

    override var promptModeScope: PromptModeScope {
        .explain
    }

    override var serviceUsageStatusKey: Defaults.Key<ServiceUsageStatus> {
        serviceDefaultsKey(.serviceUsageStatus, defaultValue: .default)
    }

    override func chatMessageDicts(_ chatQuery: ChatQueryParam) -> [ChatMessage] {
        let (text, _, _, _, enableSystemPrompt) = chatQuery.unpack()
        let answerLanguage = MyConfiguration.shared.firstLanguage
        let defaultUserPrompt = "Explain in \(answerLanguage.rawValue):\n\n\(text)"
        return aiToolChatMessageDicts(
            defaultUserPrompt: defaultUserPrompt,
            enableSystemPrompt: enableSystemPrompt
        )
    }
}

// swiftlint:enable line_length
