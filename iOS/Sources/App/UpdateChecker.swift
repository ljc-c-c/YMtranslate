//
//  UpdateChecker.swift
//  YMtranslate iOS
//
//  The app is signed by its user (全能签, 轻松签, Sideloadly …), so it cannot replace itself the
//  way the Mac and Windows apps do. Once a day it asks GitHub for the latest release and, when it is
//  newer, says so; the signing tool installs it from its software source (which lists the same
//  release), so the prompt's first button copies that source's address.
//

import SwiftUI
import UIKit

// MARK: - UpdateChecker

@MainActor
final class UpdateChecker: ObservableObject {
    // MARK: Internal

    struct Release: Identifiable, Equatable {
        let version: String
        let page: URL
        let notes: String

        var id: String { version }
    }

    static let shared = UpdateChecker()

    /// Subscription address of the 全能签 / 轻松签 software source (README explains it too).
    static let sourceAddress = "https://raw.githubusercontent.com/ljc-c-c/YMtranslate/dev/iOS/source.json"
    static let autoCheckKey = "YMAutoCheckUpdates"

    /// A newer release to offer; set by a check, cleared once the user has answered.
    @Published var offered: Release?
    @Published private(set) var isChecking = false

    var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    /// At launch and on returning to the app: at most once a day, unless turned off in Settings.
    func checkIfDue() {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: Self.autoCheckKey) as? Bool ?? true else { return }
        let last = defaults.double(forKey: lastCheckKey)
        guard Date().timeIntervalSince1970 - last >= 24 * 60 * 60 else { return }
        Task { await check(interactive: false) }
    }

    /// `interactive`: started from Settings, so "up to date" and failures are reported too, and a
    /// skipped version is offered again.
    func check(interactive: Bool) async {
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastCheckKey)
        do {
            guard let release = try await latestRelease() else { throw URLError(.cannotParseResponse) }
            let skipped = UserDefaults.standard.string(forKey: skippedKey)
            if Self.isNewer(release.version, than: currentVersion), interactive || skipped != release.version {
                offered = release
            } else if interactive {
                Toast.show(String(format: String(localized: "update.latest %@"), currentVersion))
            }
        } catch {
            if interactive {
                Toast.show(String(localized: "update.check_failed"), icon: "exclamationmark.triangle.fill")
            }
        }
    }

    func skip(_ release: Release) {
        UserDefaults.standard.set(release.version, forKey: skippedKey)
        offered = nil
    }

    // MARK: Private

    private let lastCheckKey = "YMLastUpdateCheck"
    private let skippedKey = "YMSkippedUpdateVersion"

    /// Compares dotted versions numerically ("1.10.0" is newer than "1.9.3").
    private static func isNewer(_ candidate: String, than current: String) -> Bool {
        let parts = { (text: String) in text.split(separator: ".").map { Int($0) ?? 0 } }
        let lhs = parts(candidate), rhs = parts(current)
        for index in 0 ..< max(lhs.count, rhs.count) {
            let left = index < lhs.count ? lhs[index] : 0, right = index < rhs.count ? rhs[index] : 0
            if left != right { return left > right }
        }
        return false
    }

    private func latestRelease() async throws -> Release? {
        guard let url = URL(string: "https://api.github.com/repos/ljc-c-c/YMtranslate/releases/latest")
        else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String,
              let page = (json["html_url"] as? String).flatMap(URL.init(string:))
        else { return nil }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        let body = (json["body"] as? String ?? "")
            .replacingOccurrences(of: #"(?m)^#+\s*"#, with: "", options: .regularExpression)
        let notes = body.components(separatedBy: "\n下载").first ?? body
        return Release(version: version, page: page, notes: String(notes.prefix(600)))
    }
}

// MARK: - UpdatePrompt

/// The "new version" alert, attached to the browser screen.
struct UpdatePrompt: ViewModifier {
    @ObservedObject var checker = UpdateChecker.shared

    func body(content: Content) -> some View {
        content.alert(
            checker.offered.map { String(format: String(localized: "update.available %@"), $0.version) } ?? "",
            isPresented: Binding(get: { checker.offered != nil }, set: { if !$0 { checker.offered = nil } }),
            presenting: checker.offered
        ) { release in
            // The signing app installs the update from its software source; the download page is the
            // fallback for a source not added yet.
            Button(String(localized: "update.copy_source_short")) {
                UIPasteboard.general.string = UpdateChecker.sourceAddress
                Toast.show(String(localized: "update.source_copied"))
                checker.offered = nil
            }
            Button(String(localized: "update.open_page")) {
                UIApplication.shared.open(release.page)
                checker.offered = nil
            }
            Button(String(localized: "update.skip")) { checker.skip(release) }
            Button(String(localized: "update.later"), role: .cancel) { checker.offered = nil }
        } message: { release in
            Text(String(localized: "update.how_to") + (release.notes.isEmpty ? "" : "\n\n" + release.notes))
        }
    }
}
