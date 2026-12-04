//
//  CustomOpenAIService.swift
//  Easydict
//
//  Created by phlpsong on 2024/2/16.
//  Copyright © 2024 izual. All rights reserved.
//

import Defaults
import Foundation

// MARK: - CustomOpenAIService

@objc(EZCustomOpenAIService)
class CustomOpenAIService: BaseOpenAIService {
    // MARK: Public

    public override func name() -> String {
        if isBilibiliPreset { return String(localized: "service.bilibili_translate.name") }
        let serviceName = Defaults[super.nameKey]
        return serviceName.isEmpty ? NSLocalizedString("custom_openai", comment: "") : serviceName
    }

    public override func serviceType() -> ServiceType {
        .customOpenAI
    }

    public override func apiKeyRequirement() -> ServiceAPIKeyRequirement {
        isBilibiliPreset ? .none : super.apiKeyRequirement()
    }

    /// Lets a custom OpenAI-compatible vision model (e.g. Qwen-VL, GLM-4V, local Ollama) be
    /// chosen as the OCR service; the image is sent as a chat image part.
    public override func supportsOCR() -> Bool { true }

    // MARK: Internal

    /// Reuse the original profile ID so existing window selections and preferences stay associated.
    static let bilibiliPresetUUID = "7D99E98F-ED1F-41F9-B625-992421173693"
    static let bilibiliPresetID = "\(ServiceType.customOpenAI.rawValue)#\(bilibiliPresetUUID)"

    override var defaultModels: [String] {
        isBilibiliPreset ? ["Index-Translate-35B-A3B"] : super.defaultModels
    }

    override var defaultEndpoint: String {
        isBilibiliPreset ? "https://index-translate.bilibili.com/v1/chat/completions" : super.defaultEndpoint
    }

    override var chatRequestUserAgent: String? {
        isBilibiliPreset && URL(string: endpoint)?.host == "index-translate.bilibili.com"
            ? "Index-Translate-Client/1.0"
            : super.chatRequestUserAgent
    }

    override var canFetchRemoteModels: Bool { !isBilibiliPreset && super.canFetchRemoteModels }

    override var supportsStreamingToggle: Bool { true }

    override func serviceTypeWithUniqueIdentifier() -> String {
        guard !uuid.isEmpty else {
            return ServiceType.customOpenAI.rawValue
        }
        return "\(ServiceType.customOpenAI.rawValue)#\(uuid)"
    }

    override func isDuplicatable() -> Bool {
        !isBilibiliPreset
    }

    override func isDeletable(_ type: EZWindowType) -> Bool {
        !uuid.isEmpty
    }

    override func configurationListItems() -> Any {
        StreamConfigurationView(
            service: self,
            showCustomNameSection: !isBilibiliPreset,
            showAPIKeySection: !isBilibiliPreset,
            showEndpointSection: !isBilibiliPreset,
            showStreamingToggle: true
        )
    }

    // MARK: Private

    private var isBilibiliPreset: Bool { uuid == Self.bilibiliPresetUUID }
}
