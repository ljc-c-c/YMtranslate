//
//  CodexCLILogger.swift
//  Easydict
//
//  Created by long2ice on 2026/05/07.
//  Copyright © 2026 izual. All rights reserved.
//

import Foundation

// MARK: - CodexCLILogger

/// Formats the request, output and exit status of one `codex exec` invocation for the debug window.
final class CodexCLILogger: @unchecked Sendable {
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
        CodexCLIDebugLogger.shared.post(header)
    }

    /// Call for every stdout chunk received during streaming.
    func appendStdout(_ text: String) {
        CodexCLIDebugLogger.shared.post(text)
    }

    /// Call once when the process terminates.
    func finish(stderr: String, exitCode: Int, duration: TimeInterval) {
        let footer = """

        [STDERR] \(stderr.isEmpty ? "(none)" : stderr)
        [EXIT] code=\(exitCode)  duration=\(String(format: "%.1f", duration))s
        """
        CodexCLIDebugLogger.shared.post(footer)
    }

    // MARK: Private

    private let command: String
    private let prompt: String
    private let timestamp: String
}

// MARK: - CodexCLIDebugLogger

/// Broadcasts log events via `NotificationCenter` so the debug window can observe them
/// without creating a retain cycle between the runner and the window.
final class CodexCLIDebugLogger {
    static let shared = CodexCLIDebugLogger()

    static let didAppendNotification = Notification.Name("CodexCLIDebugLogDidAppend")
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
