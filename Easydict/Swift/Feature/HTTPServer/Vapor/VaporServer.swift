//
//  vapor.swift
//  Easydict
//
//  Created by tisfeng on 2024/7/15.
//  Copyright © 2024 izual. All rights reserved.
//

import AppKit
import Defaults
import Logging
import NIOCore
import NIOPosix
import Vapor

// MARK: - HTTPServer

@MainActor
class VaporServer {
    // MARK: Lifecycle

    init() {
        Self.isCreated = true
        do {
            // Vapor template code https://github.com/vapor/template-bare/blob/main/Sources/App/entrypoint.swift

            self.env = try Environment.detect()
            guard var env else {
                return
            }

            // These code should be run only once.
            try LoggingSystem.bootstrap(from: &env)

            // The server is created on demand, long after async code has run, so NIO is not
            // installed as the Swift Concurrency global executor; Vapor runs on the default one.
        } catch {
            logError("Failed to detect environment: \(error)")
        }
    }

    // MARK: Internal

    static let shared = VaporServer()

    /// Whether `shared` exists, so a disabled server is never created just to be stopped.
    private(set) static var isCreated = false

    /// Reconciles the latest preference after each async start or stop.
    func synchronizeWithPreference() async {
        guard !isSynchronizing else { return }
        isSynchronizing = true
        defer { isSynchronizing = false }

        while true {
            let enabled = Defaults[.enableHTTPServer]
            guard enabled != (app != nil) else { return }
            if enabled {
                do {
                    try await start()
                } catch {
                    app?.logger.report(error: error)
                    let shouldReport = Defaults[.enableHTTPServer]
                    if shouldReport { Defaults[.enableHTTPServer] = false }
                    await stop()
                    if shouldReport, !Defaults[.enableHTTPServer] {
                        logError("Failed to start server: \(error)")
                        showAlert(error: error)
                    }
                }
            } else {
                await stop()
            }
        }
    }

    // MARK: Private

    private var app: Vapor.Application?
    private var env: Environment?
    private var isSynchronizing = false

    private var httpPort: Int {
        Int(Defaults[.httpPort]) ?? 8080
    }

    private func start() async throws {
        guard let env else {
            Defaults[.enableHTTPServer] = false
            return
        }

        let app = try await Application.make(env)
        self.app = app
        guard Defaults[.enableHTTPServer] else {
            await stop()
            return
        }

        let port = httpPort
        app.http.server.configuration.port = port
        try await configure(app)

        guard Defaults[.enableHTTPServer] else {
            await stop()
            return
        }

        try await app.startup()
        logInfo("Server started on http://localhost:\(port)")
    }

    private func stop() async {
        guard let app else { return }
        self.app = nil
        try? await app.asyncShutdown()
        logInfo("Server stopped")
    }

    // Show alert when error
    private func showAlert(error: Error) {
        let alert = NSAlert()
        alert.messageText = String(localized: "start_server_error \(String(httpPort))")
        alert.informativeText = String(describing: error)
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}
