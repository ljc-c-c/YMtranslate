//
//  GlobalContext.swift
//  Easydict
//
//  Created by 戴藏龙 on 2024/1/25.
//  Copyright © 2024 izual. All rights reserved.
//

import Combine
import Foundation
import Sparkle

// MARK: - GlobalContext

@objcMembers
class GlobalContext: NSObject {
    // MARK: Lifecycle

    private override init() {
        super.init()

        reloadLLMServicesSubscribers()
    }

    // MARK: Internal

    static let shared = GlobalContext()

    /// Rebuilds configuration observers for stream services used by any window.
    ///
    /// Service membership is window-scoped, but stream configuration is shared
    /// by service identifier. Observe the window union once per exact identifier
    /// so Fixed- or Mini-only services stay synchronized without duplicate events.
    func reloadLLMServicesSubscribers() {
        logInfo("reloadLLMServicesSubscribers")

        for service in services {
            service.cancelSubscribers()
        }
        let storage = LocalStorage.shared()
        let serviceEntries = [EZWindowType.main, .fixed, .mini]
            .flatMap { windowType in
                storage.allServiceTypes(windowType).map {
                    (typeId: $0, windowType: windowType)
                }
            }
        var seenTypeIds = Set<String>()
        services = serviceEntries.compactMap { entry in
            guard seenTypeIds.insert(entry.typeId).inserted,
                  QueryServiceFactory.shared.isStreamService(typeIdIfHave: entry.typeId)
            else {
                return nil
            }
            return storage.service(entry.typeId, windowType: entry.windowType) as? StreamService
        }
        for service in services {
            service.setupSubscribers()
        }
    }

    // MARK: Private

    // TODO: This code is not good, we should improve it later.

    /**
     We need stream services to observe LLM service subscribers for query
     windows and settings. `services` should keep a strong reference and not
     deallocate during the app lifecycle.

     Configuration notifications currently create new service instances.
     Cancel old subscribers before replacing services because old instances may
     be retained elsewhere.
     */
    private var services: [StreamService] = []
}

// MARK: - AppUpdater

/// In-app updates through Sparkle 2, reading the appcast attached to the latest GitHub release of
/// YMtranslate. Updates are verified with the EdDSA key in `SUPublicEDKey`. Builds without a feed
/// (Debug) never start the updater.
@objcMembers
final class AppUpdater: NSObject, ObservableObject, SPUStandardUserDriverDelegate {
    // MARK: Lifecycle

    private override init() {
        let hasFeed = (Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String)?.isEmpty == false
        self.isAvailable = hasFeed
        super.init()
        self.controller = SPUStandardUpdaterController(
            startingUpdater: hasFeed, updaterDelegate: nil, userDriverDelegate: self
        )
        self.canCheckObservation = controller.updater.publisher(for: \.canCheckForUpdates)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] value in self?.canCheckForUpdates = value }
    }

    // MARK: Internal

    static let shared = AppUpdater()

    /// False in builds without an update feed.
    let isAvailable: Bool

    @Published private(set) var canCheckForUpdates = false

    /// The "自动检查更新" switch; Sparkle stores it in its own defaults.
    var automaticallyChecksForUpdates: Bool {
        get { controller.updater.automaticallyChecksForUpdates }
        set {
            objectWillChange.send()
            controller.updater.automaticallyChecksForUpdates = newValue
        }
    }

    /// A menu bar app shows scheduled update alerts gently instead of jumping in front.
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func checkForUpdates() {
        guard isAvailable else { return }
        NSApplication.shared.activateApp()
        controller.checkForUpdates(nil)
    }

    // MARK: Private

    private var controller: SPUStandardUpdaterController!
    private var canCheckObservation: AnyCancellable?
}

// MARK: - MemoryRelief

/// Hands freed malloc pages back to macOS after something large was torn down (a closed window,
/// an expired OCR model, a closed manga reader). Freed pages otherwise stay in the app's memory
/// footprint until the allocator reuses them. Calls within the delay are coalesced into one.
@objcMembers
final class MemoryRelief: NSObject {
    // MARK: Internal

    static func schedule(after delay: TimeInterval = 2) {
        DispatchQueue.main.async {
            pending?.cancel()
            let work = DispatchWorkItem {
                DispatchQueue.global(qos: .utility).async {
                    _ = malloc_zone_pressure_relief(nil, 0)
                }
            }
            pending = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }

    // MARK: Private

    /// Touched on the main queue only.
    private nonisolated(unsafe) static var pending: DispatchWorkItem?
}
