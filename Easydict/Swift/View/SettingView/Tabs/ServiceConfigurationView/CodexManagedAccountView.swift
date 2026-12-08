//
//  CodexManagedAccountView.swift
//  Easydict
//
//  Created by Alfred on 2026/09/07.
//

import SwiftUI

/// Presents shared ChatGPT authentication without coupling it to query results.
/// Reopening the browser uses the existing authorization address; appearance only
/// refreshes status, while connection checks require login success or a button tap.
struct CodexManagedAccountView: View {
    // MARK: Internal

    let configuration: CodexServiceConfig

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("service.codex_cli.managed.description")
                .font(.caption)
                .foregroundStyle(.secondary)
            if !component.isReady {
                componentControls
            }
            if account.isBusy || component.isReady {
                HStack {
                    if account.isBusy { ProgressView().controlSize(.small) }
                    Text(status)
                    Spacer()
                    if account.isBusy {
                        SettingActionButton("service.codex_cli.managed.cancel", isCompact: true) {
                            account.cancelCurrentOperation()
                        }
                    } else if account.isSignedIn {
                        SettingActionButton("service.codex_cli.managed.logout", role: .destructive, isCompact: true) {
                            account.logout()
                        }
                    } else {
                        SettingActionButton(
                            "common.sign_in",
                            help: "service.codex_cli.managed.login",
                            role: .primary(),
                            isCompact: true
                        ) {
                            account.login(origin: origin)
                        }
                    }
                }
                if account.authorizationURL != nil {
                    SettingActionButton(
                        "common.reauthorize",
                        help: "service.codex_cli.managed.reopen_browser",
                        isCompact: true
                    ) {
                        account.reopenBrowser()
                    }
                }
                if let message = account.errorMessage(for: configuration) {
                    Text(message).font(.caption).foregroundStyle(.red).textSelection(.enabled)
                }
            }
            if !component.isBusy, !account.isBusy {
                SettingActionButton("common.refresh", help: "service.codex_cli.managed.refresh", isCompact: true) {
                    component.refresh()
                }
            }
        }
        .task {
            component.retainConsumer(origin)
            component.refresh()
        }
    }

    // MARK: Private

    @ObservedObject private var component = CodexComponentManager.shared

    @ObservedObject private var account = CodexAccount.shared

    private var origin: String { configuration.uuid }

    private var status: LocalizedStringKey {
        switch account.state {
        case .unknown: "service.codex_cli.managed.status.unknown"
        case .checking: "service.codex_cli.managed.status.checking"
        case .signedOut: "service.codex_cli.managed.status.signed_out"
        case .authorizing: "service.codex_cli.managed.status.authorizing"
        case .verifying: "service.codex_cli.managed.status.verifying"
        case .signedIn: "service.codex_cli.managed.status.signed_in"
        case .ready:
            account.isValidated(configuration: configuration)
                ? "service.codex_cli.managed.status.ready"
                : "service.codex_cli.managed.status.signed_in"
        }
    }

    @ViewBuilder private var componentControls: some View {
        HStack {
            switch component.state {
            case let .downloading(fraction):
                ProgressView(value: fraction).frame(width: 100)
                Text("service.codex_cli.component.downloading")
            case .installing:
                ProgressView().controlSize(.small)
                Text("service.codex_cli.component.installing")
            case .cancelling:
                Text("service.codex_cli.component.cancelling")
            case .checking:
                Text("service.codex_cli.component.checking")
            case .unknown:
                Text("service.codex_cli.managed.status.unknown")
            case .failed, .missing:
                Text("service.codex_cli.component.missing")
            case .ready:
                EmptyView()
            }
            Spacer()
            if component.isBusy {
                SettingActionButton("service.codex_cli.managed.cancel", isCompact: true) { component.cancel() }
                    .disabled({ if case .cancelling = component.state { return true }; return false }())
            } else if !account.isBusy {
                switch component.state {
                case .failed, .missing:
                    SettingActionButton(
                        "common.download",
                        help: "service.codex_cli.component.download",
                        role: .primary(),
                        isCompact: true
                    ) {
                        component.download(origin: origin)
                    }
                default:
                    EmptyView()
                }
            }
        }
        if let message = component.errorMessage {
            Text(message).font(.caption).foregroundStyle(.red).textSelection(.enabled)
        }
    }
}
