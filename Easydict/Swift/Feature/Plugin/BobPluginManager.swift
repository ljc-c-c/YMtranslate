//
//  Copyright © 2026 izual. All rights reserved.
//

import Defaults
import Foundation

extension ServiceType {
    /// An installed Bob-format plugin; the service id is `BobPlugin#<plugin identifier>`.
    static let bobPlugin = ServiceType(rawValue: "BobPlugin")
}

extension Notification.Name {
    /// Posted on the main thread after plugins are installed, removed or reconfigured.
    static let bobPluginsDidChange = Notification.Name("YMBobPluginsDidChange")
}

// MARK: - BobPluginInfo

/// The parts of a plugin's `info.json` the host uses. The raw dictionary is kept for `$info`.
struct BobPluginInfo: Identifiable, Hashable {
    // MARK: Lifecycle

    init(raw: [String: Any]) throws {
        guard let identifier = raw["identifier"] as? String,
              identifier.range(of: #"^[A-Za-z0-9][A-Za-z0-9._-]*$"#, options: .regularExpression) != nil else {
            throw BobPluginError(type: "param", message: String(localized: "plugin.error.invalid_identifier"))
        }
        guard let categoryValue = raw["category"] as? String, let category = Category(rawValue: categoryValue) else {
            throw BobPluginError(type: "param", message: String(localized: "plugin.error.invalid_category"))
        }
        self.identifier = identifier
        self.category = category
        self.name = raw["name"] as? String ?? identifier
        self.version = raw["version"].map { "\($0)" } ?? ""
        self.summary = raw["summary"] as? String
        self.author = raw["author"] as? String
        self.homepage = raw["homepage"] as? String
        self.mainFile = raw["main"] as? String ?? "main.js"
        self.options = (raw["options"] as? [[String: Any]] ?? []).compactMap(Option.init(raw:))
    }

    // MARK: Internal

    enum Category: String, CaseIterable {
        case translate
        case ocr
        case tts
    }

    struct Option: Hashable, Identifiable {
        // MARK: Lifecycle

        init?(raw: [String: Any]) {
            guard let identifier = raw["identifier"] as? String else { return nil }
            self.identifier = identifier
            self.type = raw["type"] as? String ?? "text"
            self.title = raw["title"] as? String ?? identifier
            self.defaultValue = raw["defaultValue"].map { "\($0)" } ?? ""
            self.desc = raw["desc"] as? String
            let textConfig = raw["textConfig"] as? [String: Any]
            self.isSecure = textConfig?["type"] as? String == "secure"
            self.placeholder = textConfig?["placeholderText"] as? String
            self.menuValues = (raw["menuValues"] as? [[String: Any]] ?? []).compactMap { item in
                guard let value = item["value"] else { return nil }
                return MenuValue(title: item["title"] as? String ?? "\(value)", value: "\(value)")
            }
        }

        // MARK: Internal

        struct MenuValue: Hashable {
            let title: String
            let value: String
        }

        let identifier: String
        let type: String
        let title: String
        let defaultValue: String
        let desc: String?
        let isSecure: Bool
        let placeholder: String?
        let menuValues: [MenuValue]

        var id: String { identifier }
    }

    let identifier: String
    let category: Category
    let name: String
    let version: String
    let summary: String?
    let author: String?
    let homepage: String?
    let mainFile: String
    let options: [Option]

    var id: String { identifier }

    /// The id stored in service lists and selections, e.g. `BobPlugin#com.example.tts`.
    var serviceID: String { "\(ServiceType.bobPlugin.rawValue)#\(identifier)" }
}

// MARK: - BobPluginManager

/// Installs, configures and runs Bob-format plugins (`.bobplugin` = zip of `info.json` + `main.js`).
/// Plugins live in Application Support/<bundle id>/Plugins/<identifier>, each with a private sandbox.
/// Thread-safe: services call it from background tasks, the settings page from the main thread.
final class BobPluginManager {
    // MARK: Lifecycle

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "com.ymtranslate.app")
        self.pluginsDirectory = support.appendingPathComponent("Plugins")
        self.sandboxRoot = support.appendingPathComponent("PluginSandbox")
        reload()
    }

    // MARK: Internal

    static let shared = BobPluginManager()

    let pluginsDirectory: URL

    var plugins: [BobPluginInfo] {
        synchronized { installed.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending } }
    }

    /// Plugin identifier from a service id such as `BobPlugin#com.example.tts`, if it is one.
    static func pluginIdentifier(fromServiceID serviceID: String) -> String? {
        let prefix = ServiceType.bobPlugin.rawValue + "#"
        guard serviceID.hasPrefix(prefix) else { return nil }
        return String(serviceID.dropFirst(prefix.count))
    }

    func plugins(in category: BobPluginInfo.Category) -> [BobPluginInfo] {
        plugins.filter { $0.category == category }
    }

    func plugin(withIdentifier identifier: String) -> BobPluginInfo? {
        synchronized { installed[identifier] }
    }

    // MARK: Install / Uninstall

    /// Installs (or upgrades) a `.bobplugin` file or an unpacked plugin folder.
    @MainActor
    @discardableResult
    func install(from source: URL) throws -> BobPluginInfo {
        let fileManager = FileManager.default
        let staging = fileManager.temporaryDirectory.appendingPathComponent("ymplugin-\(UUID().uuidString)")
        let unpacked = staging.appendingPathComponent("plugin")
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: staging) }

        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: source.path, isDirectory: &isDirectory) else {
            throw BobPluginError(type: "notFound", message: String(localized: "plugin.error.file_missing"))
        }
        if isDirectory.boolValue {
            try fileManager.copyItem(at: source, to: unpacked)
        } else {
            try unzip(source, to: unpacked)
        }

        let root = try pluginRoot(in: unpacked)
        let raw = try readInfo(at: root)
        let info = try BobPluginInfo(raw: raw)
        guard fileManager.fileExists(atPath: root.appendingPathComponent(info.mainFile).path) else {
            throw BobPluginError(type: "param", message: String(localized: "plugin.error.main_missing"))
        }
        // Load it once before installing, so a broken plugin is rejected with its error.
        let probe = try BobPluginRuntime(
            pluginDirectory: root,
            sandboxDirectory: staging.appendingPathComponent("sandbox"),
            info: raw,
            options: defaultOptions(for: info),
            logger: Self.log(for: info.identifier)
        )
        defer { probe.invalidate() }
        let entryPoint = info.category.rawValue
        guard probe.hasFunction(entryPoint) else {
            throw BobPluginError(type: "param", message: String(localized: "plugin.error.entry_missing \(entryPoint)"))
        }

        let destination = pluginsDirectory.appendingPathComponent(info.identifier)
        try fileManager.createDirectory(at: pluginsDirectory, withIntermediateDirectories: true)
        let previousRuntime = try synchronized {
            if fileManager.fileExists(atPath: destination.path) {
                _ = try fileManager.replaceItemAt(destination, withItemAt: root)
            } else {
                try fileManager.moveItem(at: root, to: destination)
            }
            installed[info.identifier] = info
            rawInfos[info.identifier] = raw
            runtimeRevisions[info.identifier] = UUID()
            languageCache[info.identifier] = nil
            return runtimes.removeValue(forKey: info.identifier)
        }
        previousRuntime?.invalidate()
        if info.category == .translate {
            Task { await self.addToServiceLists(info) }
        }
        logInfo("Installed plugin \(info.identifier) \(info.version) (\(info.category.rawValue))")
        NotificationCenter.default.post(name: .bobPluginsDidChange, object: nil)
        return info
    }

    /// Removes the plugin, its options and sandbox, and every place it is selected.
    @MainActor
    func uninstall(_ identifier: String) {
        guard let info = plugin(withIdentifier: identifier) else { return }
        let previousRuntime = synchronized {
            installed[identifier] = nil
            rawInfos[identifier] = nil
            runtimeRevisions[identifier] = nil
            languageCache[identifier] = nil
            return runtimes.removeValue(forKey: identifier)
        }
        previousRuntime?.invalidate()
        try? FileManager.default.removeItem(at: pluginsDirectory.appendingPathComponent(identifier))
        try? FileManager.default.removeItem(at: sandboxDirectory(for: identifier))
        UserDefaults.standard.removeObject(forKey: optionsKey(identifier))

        let serviceID = info.serviceID
        for windowType in [EZWindowType.fixed, .main, .mini]
            where LocalStorage.shared().removeServiceType(serviceID, windowType: windowType, allowRemovingLast: false) {
            NotificationCenter.default.postServiceUpdateNotification(windowType: windowType)
        }
        if Defaults[.ocrServiceID] == serviceID {
            Defaults[.ocrServiceID] = LocalOCRModel.defaultOCRServiceID
        }
        if Defaults[.ttsServiceID] == serviceID {
            Defaults[.ttsServiceID] = ServiceType.youdao.rawValue
        }
        logInfo("Uninstalled plugin \(identifier)")
        NotificationCenter.default.post(name: .bobPluginsDidChange, object: nil)
    }

    // MARK: Options

    /// Saved option values merged over the defaults from `info.json`.
    func optionValues(for info: BobPluginInfo) -> [String: String] {
        let saved = UserDefaults.standard.dictionary(forKey: optionsKey(info.identifier)) as? [String: String] ?? [:]
        return defaultOptions(for: info).merging(saved) { _, saved in saved }
    }

    func setOptionValue(_ value: String, for optionID: String, plugin info: BobPluginInfo) {
        var saved = UserDefaults.standard.dictionary(forKey: optionsKey(info.identifier)) as? [String: String] ?? [:]
        saved[optionID] = value
        UserDefaults.standard.set(saved, forKey: optionsKey(info.identifier))
        // The next call gets a runtime with the new `$option`.
        discardRuntime(for: info.identifier)
    }

    // MARK: Running

    /// The plugin's runtime, created on first use and after option changes.
    func runtime(for identifier: String) throws -> BobPluginRuntime {
        while true {
            let (cached, info, raw, revision) = synchronized {
                (runtimes[identifier], installed[identifier], rawInfos[identifier], runtimeRevisions[identifier])
            }
            if let cached { return cached }
            guard let info, let raw else {
                throw BobPluginError(type: "notFound", message: String(localized: "plugin.error.not_installed"))
            }

            let runtime: BobPluginRuntime
            do {
                runtime = try BobPluginRuntime(
                    pluginDirectory: pluginsDirectory.appendingPathComponent(identifier),
                    sandboxDirectory: sandboxDirectory(for: identifier),
                    info: raw,
                    options: optionValues(for: info),
                    logger: Self.log(for: identifier)
                )
            } catch {
                // A concurrent upgrade may have changed the script path since we read the manifest.
                if synchronized({ runtimeRevisions[identifier] != revision || installed[identifier] == nil }) {
                    continue
                }
                throw error
            }

            let selected = synchronized { () -> BobPluginRuntime? in
                guard runtimeRevisions[identifier] == revision, installed[identifier] != nil else { return nil }
                if let existing = runtimes[identifier] { return existing }
                runtimes[identifier] = runtime
                return runtime
            }
            if selected !== runtime {
                runtime.invalidate()
            }
            if let selected { return selected }
        }
    }

    /// Bob language codes from the plugin's `supportLanguages()`, cached.
    func supportedLanguageCodes(for identifier: String) -> [String] {
        if let cached = synchronized({ languageCache[identifier] }) {
            return cached
        }
        guard let runtime = try? runtime(for: identifier) else { return [] }
        let codes = runtime.callSync("supportLanguages") as? [String] ?? []
        synchronized {
            if runtimes[identifier] === runtime {
                languageCache[identifier] = codes
            }
        }
        return codes
    }

    /// Seconds to wait for one plugin call (`pluginTimeoutInterval()`, 30–300, default 60).
    func timeout(for identifier: String) -> TimeInterval {
        let value = (try? runtime(for: identifier).callSync("pluginTimeoutInterval")) as? Double ?? 60
        return min(max(value, 30), 300)
    }

    /// Runs `pluginValidate`; plugins without it are considered valid.
    func validate(_ identifier: String) async throws -> Bool {
        let runtime = try runtime(for: identifier)
        guard runtime.hasFunction("pluginValidate") else { return true }
        let response = try await runtime.invoke("pluginValidate", timeout: timeout(for: identifier))
        return response["result"] as? Bool ?? false
    }

    // MARK: Private

    private let sandboxRoot: URL
    private let lock = NSLock()

    private var installed: [String: BobPluginInfo] = [:]
    private var rawInfos: [String: [String: Any]] = [:]
    private var runtimeRevisions: [String: UUID] = [:]
    private var runtimes: [String: BobPluginRuntime] = [:]
    private var languageCache: [String: [String]] = [:]

    private static func log(for identifier: String) -> BobPluginRuntime.Logger {
        { level, message in
            if level == "error" {
                logError("[Plugin \(identifier)] \(message)")
            } else {
                logInfo("[Plugin \(identifier)] \(message)")
            }
        }
    }

    /// `NSLock.withLock` needs macOS 14; the app supports macOS 13.
    private func synchronized<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }

    private func reload() {
        let fileManager = FileManager.default
        let folders = (try? fileManager.contentsOfDirectory(
            at: pluginsDirectory, includingPropertiesForKeys: nil
        )) ?? []
        var loaded: [String: BobPluginInfo] = [:]
        var raws: [String: [String: Any]] = [:]
        for folder in folders where folder.hasDirectoryPath {
            guard let raw = try? readInfo(at: folder), let info = try? BobPluginInfo(raw: raw),
                  info.identifier == folder.lastPathComponent else { continue }
            loaded[info.identifier] = info
            raws[info.identifier] = raw
        }
        synchronized {
            installed = loaded
            rawInfos = raws
        }
    }

    private func discardRuntime(for identifier: String) {
        let runtime = synchronized {
            runtimeRevisions[identifier] = UUID()
            languageCache[identifier] = nil
            return runtimes.removeValue(forKey: identifier)
        }
        runtime?.invalidate()
    }

    private func optionsKey(_ identifier: String) -> String {
        "YMPluginOptions.\(identifier)"
    }

    private func defaultOptions(for info: BobPluginInfo) -> [String: String] {
        Dictionary(info.options.map { ($0.identifier, $0.defaultValue) }) { first, _ in first }
    }

    private func sandboxDirectory(for identifier: String) -> URL {
        sandboxRoot.appendingPathComponent(identifier)
    }

    private func readInfo(at folder: URL) throws -> [String: Any] {
        let url = folder.appendingPathComponent("info.json")
        guard let data = try? Data(contentsOf: url),
              let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw BobPluginError(type: "param", message: String(localized: "plugin.error.info_missing"))
        }
        return raw
    }

    /// The folder holding `info.json`: the archive root, or its only sub-folder.
    private func pluginRoot(in folder: URL) throws -> URL {
        if FileManager.default.fileExists(atPath: folder.appendingPathComponent("info.json").path) {
            return folder
        }
        let children = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil
        ))?.filter { $0.hasDirectoryPath && $0.lastPathComponent != "__MACOSX" } ?? []
        if children.count == 1,
           FileManager.default.fileExists(atPath: children[0].appendingPathComponent("info.json").path) {
            return children[0]
        }
        throw BobPluginError(type: "param", message: String(localized: "plugin.error.info_missing"))
    }

    private func unzip(_ archive: URL, to destination: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", archive.path, destination.path]
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw BobPluginError(type: "param", message: String(localized: "plugin.error.unzip_failed"))
        }
    }

    @MainActor
    private func addToServiceLists(_ info: BobPluginInfo) async {
        for windowType in [EZWindowType.fixed, .main, .mini] {
            guard await LocalStorage.shared().addServiceType(info.serviceID, windowType: windowType) else { continue }
            LocalStorage.shared().setServiceEnabled(true, serviceTypeId: info.serviceID, windowType: windowType)
            NotificationCenter.default.postServiceUpdateNotification(windowType: windowType)
        }
    }
}
