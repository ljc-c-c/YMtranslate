//
//  Toast.swift
//  YMtranslate iOS
//
//  A calm, Apple HIG pill notification banner — no gradient glow or harsh bounce.
//

import SwiftUI

// MARK: - Toast

@MainActor
final class Toast: ObservableObject {
    // MARK: Internal

    struct Payload: Equatable {
        let id = UUID()
        let message: String
        let icon: String
    }

    static let shared = Toast()

    @Published private(set) var current: Payload?

    static func show(_ message: String, icon: String = "checkmark.circle.fill") {
        shared.present(message, icon: icon)
    }

    // MARK: Private

    private var dismissal: Task<(), Never>?

    private func present(_ text: String, icon: String) {
        dismissal?.cancel()
        current = Payload(message: text, icon: icon)
        dismissal = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.4))
            guard !Task.isCancelled else { return }
            self?.current = nil
        }
    }
}

// MARK: - ToastOverlay

struct ToastOverlay: View {
    @ObservedObject var toast = Toast.shared

    var body: some View {
        ZStack {
            if let payload = toast.current {
                HStack(spacing: 8) {
                    Image(systemName: payload.icon)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AppPalette.accent)
                    Text(payload.message)
                        .font(.subheadline.weight(.medium))
                        .multilineTextAlignment(.leading)
                        .foregroundStyle(AppPalette.textPrimary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background {
                    ZStack {
                        Capsule(style: .continuous).fill(.regularMaterial)
                        Capsule(style: .continuous).fill(AppPalette.surface.opacity(0.75))
                    }
                    .overlay(Capsule(style: .continuous).strokeBorder(AppPalette.separator, lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.08), radius: 14, y: 4)
                }
                .padding(.horizontal, 24)
                .transition(.move(edge: .top).combined(with: .opacity))
                .allowsHitTesting(false)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .padding(.top, 10)
        .animation(AppMotion.toast, value: toast.current?.id)
    }
}
