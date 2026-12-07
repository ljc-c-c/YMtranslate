//
//  GitHubCopilotLogger.swift
//  Easydict
//
//  Created by tisfeng on 2026/09/24.
//

import Foundation

// MARK: - GitHubCopilotLogger

/// Formats the request, output and exit status of one `copilot -p` invocation for the debug window.
///
/// Only captures CLI output; no credential or token is read by Easydict, and the subprocess
/// runs with a disposable `COPILOT_HOME` so its own session files never reach the user's
/// `~/.copilot`.
final class GitHubCopilotLogger: @unchecked Sendable {
    // MARK: Lifecycle

    init(command: String, prompt: String) {
        self.command = command
        self.prompt = prompt

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        self.timestamp = formatter.string(from: Date())
    }

    // MARK: Internal

    /// Call once after the process is launched to post the request header.
    func start() {
        let header = """
        [REQUEST] \(timestamp)
        Command: \(command)
        Prompt: \(prompt)
        ---
        [STDOUT]
        """
        GitHubCopilotDebugLogger.shared.post(header)
    }

    /// Call for every stdout chunk received during streaming.
    func appendStdout(_ text: String) {
        GitHubCopilotDebugLogger.shared.post(text)
    }

    /// Call once when the process terminates.
    func finish(stderr: String, exitCode: Int, duration: TimeInterval) {
        let footer = """

        [STDERR] \(stderr.isEmpty ? "(none)" : stderr)
        [EXIT] code=\(exitCode)  duration=\(String(format: "%.1f", duration))s
        """
        GitHubCopilotDebugLogger.shared.post(footer)
    }

    // MARK: Private

    private let command: String
    private let prompt: String
    private let timestamp: String
}

// MARK: - GitHubCopilotDebugLogger

/// Broadcasts log events via `NotificationCenter` so the debug window can observe them
/// without creating a retain cycle between the runner and the window.
final class GitHubCopilotDebugLogger {
    static let shared = GitHubCopilotDebugLogger()

    static let didAppendNotification = Notification.Name("GitHubCopilotDebugLogDidAppend")
    static let textKey = "text"

    /// Posts a log line to all observers (no-op in Release builds).
    func post(_ text: String) {
        #if AGENT_CLI_DEBUG
        NotificationCenter.default.post(
            name: Self.didAppendNotification,
            object: nil,
            userInfo: [Self.textKey: text]
        )
        #endif
    }
}
