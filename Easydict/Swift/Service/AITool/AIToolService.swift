//
//  AIToolService.swift
//  Easydict
//
//  Created by Jerry on 2024-07-12.
//  Copyright © 2024 izual. All rights reserved.
//

import Defaults
import Foundation

// MARK: - AIToolService

/// Base service for AI Tools (Polishing, Summary, Explain).
/// Supports both built-in free AI and user-provided OpenAI-compatible custom APIs with per-tool prompt modes.
class AIToolService: BaseOpenAIService {
    // MARK: Public

    public override func configurationListItems() -> Any {
        AIToolConfigurationView(service: self)
    }

    public override func apiKeyRequirement() -> ServiceAPIKeyRequirement {
        useCustomAPI ? .userProvided : .builtIn
    }

    // MARK: Internal

    struct ImportableAPISource: Identifiable {
        let id: String
        let title: String
        let apiKey: String
        let endpoint: String
        let supportedModels: String
        let model: String
        let enableStreaming: Bool
    }

    static let builtInModels: [String] = [
        ZhipuModel.glm_4_flash_250414.rawValue,
        ZhipuModel.glm_4_5_flash.rawValue,
    ]

    static let defaultBuiltInModel: String = ZhipuModel.glm_4_flash_250414.rawValue

    static let allToolServiceTypes: [ServiceType] = [.polishing, .summary, .explain]

    override var serviceUsageStatusKey: Defaults.Key<ServiceUsageStatus> {
        serviceDefaultsKey(.serviceUsageStatus, defaultValue: .alwaysOff)
    }

    override var apiKey: String {
        useCustomAPI ? super.apiKey : APIKey.builtInAIAPIKey.stringValue
    }

    override var endpoint: String {
        useCustomAPI ? super.endpoint : APIKey.builtInAIEndpoint.stringValue
    }

    override var canFetchRemoteModels: Bool {
        useCustomAPI
    }

    override var supportsStreamingToggle: Bool {
        useCustomAPI
    }

    override var usesStreamingTransport: Bool {
        useCustomAPI ? super.usesStreamingTransport : true
    }

    override var observeKeys: [Defaults.Key<String>] {
        useCustomAPI
            ? [apiKeyKey, endpointKey, supportedModelsKey]
            : [builtInModelKey]
    }

    override var validModels: [String] {
        useCustomAPI ? super.validModels : Self.builtInModels
    }

    @MainActor override var selectableModels: [String] {
        useCustomAPI
            ? super.validModels.filter { !$0.trim().isEmpty }
            : Self.builtInModels
    }

    override var model: String {
        get {
            if useCustomAPI {
                return super.model
            }
            var current = Defaults[builtInModelKey]
            if !Self.builtInModels.contains(current) {
                current = Self.defaultBuiltInModel
                Defaults[builtInModelKey] = current
            }
            return current
        }
        set {
            if useCustomAPI {
                super.model = newValue
            } else {
                Defaults[builtInModelKey] = newValue
            }
        }
    }

    var promptModeScope: PromptModeScope {
        .translation
    }

    var useCustomAPIKey: Defaults.Key<Bool> {
        boolDefaultsKey(.useCustomAPI, defaultValue: false)
    }

    var useCustomAPI: Bool {
        get { Defaults[useCustomAPIKey] }
        set {
            let oldValue = Defaults[useCustomAPIKey]
            guard oldValue != newValue else { return }
            if newValue {
                clearLegacyBuiltInModelsIfNeeded()
            }
            Defaults[useCustomAPIKey] = newValue
            notifyServiceConfigurationChanged(autoQuery: false)
        }
    }

    var builtInModelKey: Defaults.Key<String> {
        stringDefaultsKey(.builtInModel, defaultValue: Self.defaultBuiltInModel)
    }

    @MainActor
    override func selectModel(_ identifier: String) {
        if useCustomAPI {
            super.selectModel(identifier)
            return
        }
        guard Self.builtInModels.contains(identifier), model != identifier else { return }
        Defaults[builtInModelKey] = identifier
        notifyServiceConfigurationChanged(autoQuery: true)
    }

    static func isUsingCustomAPI(for serviceType: ServiceType) -> Bool {
        let key = serivceConfigurationKey(.useCustomAPI, serviceType: serviceType, defaultValue: false)
        return Defaults[key]
    }

    /// Builds a compact zero-shot 2-message prompt using the active mode for this tool's scope.
    func aiToolChatMessageDicts(
        defaultUserPrompt: String,
        enableSystemPrompt: Bool = true
    )
        -> [ChatMessage] {
        let mode = TranslationPromptModeStore.activeMode(for: promptModeScope)
        let resolvedSystem = replaceCustomPromptWithVariable(mode.systemPrompt)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let customUser = replaceCustomPromptWithVariable(mode.userPrompt)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let finalUser = customUser.isEmpty ? defaultUserPrompt : customUser

        var messages: [ChatMessage] = []
        if enableSystemPrompt, !resolvedSystem.isEmpty {
            messages.append(.init(role: .system, content: resolvedSystem))
            messages.append(.init(role: .user, content: finalUser))
        } else if !resolvedSystem.isEmpty {
            messages.append(.init(role: .user, content: "\(resolvedSystem)\n\n\(finalUser)"))
        } else {
            messages.append(.init(role: .user, content: finalUser))
        }
        return messages
    }

    /// Lists configured OpenAI-compatible services so users can copy their API settings in one click.
    func availableImportableAPISources() -> [ImportableAPISource] {
        let storage = LocalStorage.shared()
        let orderedTypeIDs = [EZWindowType.fixed, .mini, .main].flatMap { storage.allServiceTypes($0) }
        var seen = Set<String>()
        var sources: [ImportableAPISource] = []
        let selfIdentifier = serviceTypeWithUniqueIdentifier()

        for typeID in orderedTypeIDs where seen.insert(typeID).inserted {
            guard typeID != selfIdentifier,
                  let candidate = QueryServiceFactory.shared.service(withTypeId: typeID) as? BaseOpenAIService,
                  !(candidate is BuiltInAIService)
            else {
                continue
            }
            if let otherTool = candidate as? AIToolService, !otherTool.useCustomAPI {
                continue
            }

            let candidateKey = candidate.apiKey.trim()
            let candidateEndpoint = candidate.endpoint.trim()
            guard !candidateKey.isEmpty, !candidateEndpoint.isEmpty else { continue }

            let candidateModels = candidate.validModels.filter { !$0.trim().isEmpty }
            let supportedModelsText = candidateModels.isEmpty
                ? candidate.supportedModels
                : candidate.supportedModels(from: candidateModels)
            let activeModel = candidate.model.trim().isEmpty
                ? (candidateModels.first ?? "")
                : candidate.model

            sources.append(
                ImportableAPISource(
                    id: typeID,
                    title: candidate.name(),
                    apiKey: candidateKey,
                    endpoint: candidateEndpoint,
                    supportedModels: supportedModelsText,
                    model: activeModel,
                    enableStreaming: candidate.enableStreaming
                )
            )
        }
        return sources
    }

    /// Copies API credentials, endpoint, and model list from an existing configured service.
    func importAPIConfiguration(from source: ImportableAPISource) {
        Defaults[useCustomAPIKey] = true
        Defaults[apiKeyKey] = source.apiKey
        Defaults[endpointKey] = source.endpoint
        supportedModels = source.supportedModels
        if !source.model.isEmpty {
            Defaults[modelKey] = source.model
        }
        enableStreaming = source.enableStreaming
        notifyServiceConfigurationChanged(autoQuery: false)
    }

    /// Applies this tool's custom API settings to Polishing, Summary, and Explain together.
    func syncCustomAPIToAllAITools() {
        let currentKey = Defaults[apiKeyKey].trim()
        let currentEndpoint = Defaults[endpointKey].trim()
        let currentSupported = Defaults[supportedModelsKey]
        let currentValid = validModels(from: currentSupported)
        let currentModel = Defaults[modelKey]
        let currentStreaming = enableStreaming

        for toolType in Self.allToolServiceTypes {
            Defaults[serivceConfigurationKey(.useCustomAPI, serviceType: toolType, defaultValue: false)] = true
            Defaults[serivceConfigurationKey(.apiKey, serviceType: toolType, defaultValue: "")] = currentKey
            Defaults[serivceConfigurationKey(.endpoint, serviceType: toolType, defaultValue: "")] = currentEndpoint
            Defaults[serivceConfigurationKey(.supportedModels, serviceType: toolType, defaultValue: "")] =
                currentSupported
            Defaults[serivceConfigurationKey(.validModels, serviceType: toolType, defaultValue: [""])] = currentValid
            Defaults[serivceConfigurationKey(.model, serviceType: toolType, defaultValue: "")] = currentModel
            Defaults[serivceConfigurationKey(.enableStreaming, serviceType: toolType, defaultValue: true)] =
                currentStreaming

            NotificationCenter.default.postServiceUpdateNotification(
                serviceType: toolType.rawValue,
                windowType: windowType,
                autoQuery: false
            )
        }
    }

    // MARK: Private

    private func clearLegacyBuiltInModelsIfNeeded() {
        let hasCustomCredentials = !Defaults[apiKeyKey].trim().isEmpty || !Defaults[endpointKey].trim().isEmpty
        guard !hasCustomCredentials else { return }

        let legacyModels = Self.builtInModels.joined(separator: ", ")
        if Defaults[supportedModelsKey].trim() == legacyModels {
            supportedModels = ""
            Defaults[modelKey] = ""
        }
    }
}
