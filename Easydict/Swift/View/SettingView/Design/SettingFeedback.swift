//
//  SettingFeedback.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import AppKit
import Defaults
import SFSafeSymbols
import SwiftUI

// MARK: - SettingFeedbackKind

enum SettingFeedbackKind {
    case enabled
    case disabled
    case updated
    case added
    case removed
    case shortcutSaved
    case shortcutCleared
    case shortcutConflict

    // MARK: Internal

    var symbol: SFSymbol {
        switch self {
        case .added, .enabled, .shortcutSaved, .updated: .checkmark
        case .disabled: .minus
        case .removed, .shortcutCleared: .xmark
        case .shortcutConflict: .exclamationmark
        }
    }

    var tint: SettingTint {
        switch self {
        case .added, .enabled, .shortcutSaved: .green
        case .updated: .blue
        case .disabled, .shortcutCleared: .slate
        case .removed, .shortcutConflict: .red
        }
    }

    var message: LocalizedStringKey {
        switch self {
        case .enabled: "setting.feedback.enabled"
        case .disabled: "setting.feedback.disabled"
        case .updated: "setting.feedback.updated"
        case .added: "setting.feedback.added"
        case .removed: "setting.feedback.removed"
        case .shortcutSaved: "setting.feedback.shortcut_saved"
        case .shortcutCleared: "setting.feedback.shortcut_cleared"
        case .shortcutConflict: "setting.feedback.shortcut_conflict"
        }
    }
}

// MARK: - SettingFeedbackCenter

/// Shows a short confirmation after a change, with a trackpad tap.
/// Only the toast overlay observes it, so pages are not re-rendered for each message.
final class SettingFeedbackCenter: ObservableObject {
    // MARK: Internal

    struct Toast: Identifiable {
        let id = UUID()
        let kind: SettingFeedbackKind
        let title: Text?
    }

    @Published private(set) var toast: Toast?

    func show(_ kind: SettingFeedbackKind, title: Text? = nil) {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        withAnimation(SettingMotion.spring) {
            toast = Toast(kind: kind, title: title)
        }
        dismissal?.cancel()
        let work = DispatchWorkItem { [weak self] in
            withAnimation(.easeIn(duration: 0.2)) {
                self?.toast = nil
            }
        }
        dismissal = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: work)
    }

    // MARK: Private

    private var dismissal: DispatchWorkItem?
}

// MARK: - SettingToastOverlay

struct SettingToastOverlay: View {
    // MARK: Internal

    @ObservedObject var center: SettingFeedbackCenter

    var body: some View {
        let isMangaInk = appTheme == .mangaInk
        ZStack {
            if let toast = center.toast {
                HStack(spacing: 9) {
                    Image(systemSymbol: toast.kind.symbol)
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundStyle(.white)
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(toast.kind.tint.gradient))
                        .overlay {
                            if isMangaInk {
                                Circle()
                                    .strokeBorder(MangaInkPalette.border(for: colorScheme), lineWidth: 1.25)
                            }
                        }
                    if let title = toast.title {
                        title
                            .fontWeight(.semibold)
                            .lineLimit(1)
                    }
                    Text(toast.kind.message)
                        .foregroundStyle(isMangaInk ? MangaInkPalette.secondaryInk(for: colorScheme) : Color.secondary)
                        .lineLimit(1)
                        .fixedSize()
                }
                .font(.system(size: 12.5, design: isMangaInk ? .rounded : .default))
                .padding(.leading, 9)
                .padding(.trailing, 15)
                .padding(.vertical, 8)
                .background {
                    if isMangaInk {
                        ZStack {
                            Capsule()
                                .fill(MangaInkPalette.hardShadow(for: colorScheme))
                                .offset(x: 3.5, y: 3.5)
                            Capsule()
                                .fill(MangaInkPalette.cardPaper(for: colorScheme))
                        }
                    } else {
                        Capsule().fill(.regularMaterial)
                    }
                }
                .overlay(
                    Capsule().strokeBorder(
                        isMangaInk ? MangaInkPalette.border(for: colorScheme) : Color.primary.opacity(0.1),
                        lineWidth: isMangaInk ? 1.8 : 1
                    )
                )
                .shadow(color: isMangaInk ? .clear : .black.opacity(0.16), radius: 12, y: 5)
                .id(toast.id)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 18)
        .allowsHitTesting(false)
    }

    // MARK: Private

    @Environment(\.colorScheme) private var colorScheme

    @Default(.appTheme) private var appTheme
}

// MARK: - SettingFeedbackKey

private struct SettingFeedbackKey: EnvironmentKey {
    static let defaultValue: SettingFeedbackCenter? = nil
}

extension EnvironmentValues {
    var settingFeedback: SettingFeedbackCenter? {
        get { self[SettingFeedbackKey.self] }
        set { self[SettingFeedbackKey.self] = newValue }
    }
}

extension Binding where Value: Equatable {
    /// Reports changes made through the returned binding; writes from elsewhere stay silent.
    func reportingChanges(_ report: @escaping (Value) -> ()) -> Binding<Value> {
        Binding(
            get: { wrappedValue },
            set: { newValue in
                let hasChanged = newValue != wrappedValue
                wrappedValue = newValue
                if hasChanged {
                    report(newValue)
                }
            }
        )
    }
}
