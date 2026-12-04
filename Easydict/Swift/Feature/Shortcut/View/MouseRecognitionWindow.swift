//
//  MouseRecognitionWindow.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import AppKit
import SFSafeSymbols
import SwiftUI

// MARK: - MouseRecognitionWindow

/// Dedicated window for inspecting connected mouse hardware and verifying live
/// mouse button recognition (left, right, middle, side buttons, horizontal wheel tilt).
private final class MouseRecognitionWindow: NSWindow {
    override func cancelOperation(_: Any?) {
        close()
    }

    override func otherMouseDown(with _: NSEvent) {
        // Absorb side/middle button presses inside the test window so AppKit does not beep.
    }

    override func otherMouseUp(with _: NSEvent) {}
}

// MARK: - MouseRecognitionWindowManager

@MainActor
final class MouseRecognitionWindowManager: NSObject, NSWindowDelegate {
    // MARK: Internal

    static let shared = MouseRecognitionWindowManager()

    func show(from parentWindow: NSWindow? = nil) {
        if let existing = window {
            positionWindow(existing, relativeTo: parentWindow)
            inspector.start()
            bringForward(existing, parentWindow: parentWindow)
            return
        }

        let initialRect = NSRect(x: 0, y: 0, width: 560, height: 500)
        let newWindow = MouseRecognitionWindow(
            contentRect: initialRect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        newWindow.title = String(localized: "mouse.recognition.window_title")
        newWindow.titleVisibility = .hidden
        newWindow.titlebarAppearsTransparent = true
        newWindow.isMovableByWindowBackground = true
        newWindow.isReleasedWhenClosed = false
        newWindow.minSize = NSSize(width: 500, height: 450)
        newWindow.delegate = self
        newWindow.contentViewController = NSHostingController(
            rootView: MouseRecognitionView(inspector: inspector)
        )

        window = newWindow
        positionWindow(newWindow, relativeTo: parentWindow)
        inspector.start()
        bringForward(newWindow, parentWindow: parentWindow)
    }

    func windowWillClose(_ notification: Notification) {
        guard notification.object as? NSWindow === window else { return }
        inspector.stop()
    }

    func windowDidBecomeKey(_ notification: Notification) {
        guard notification.object as? NSWindow === window else { return }
        inspector.refreshDevices()
    }

    func windowDidResignKey(_ notification: Notification) {
        guard let target = notification.object as? NSWindow, target === window else { return }
        if !NSApp.isActive {
            target.level = .normal
        }
    }

    // MARK: Private

    private var window: MouseRecognitionWindow?
    private let inspector = MouseRecognitionInspector()

    private func positionWindow(_ target: NSWindow, relativeTo parentWindow: NSWindow?) {
        if let parentFrame = parentWindow?.frame {
            let x = parentFrame.midX - target.frame.width / 2
            let y = parentFrame.midY - target.frame.height / 2
            target.setFrameOrigin(NSPoint(x: x, y: y))
        } else {
            target.center()
        }
    }

    private func bringForward(_ target: NSWindow, parentWindow: NSWindow?) {
        let baseLevel = parentWindow?.level.rawValue ?? NSWindow.Level.normal.rawValue
        target.level = NSWindow.Level(rawValue: max(baseLevel, NSWindow.Level.normal.rawValue))
        if target.isMiniaturized {
            target.deminiaturize(nil)
        }
        target.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

// MARK: - MouseRecognitionView

private struct MouseRecognitionView: View {
    // MARK: Internal

    @ObservedObject var inspector: MouseRecognitionInspector

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerBar
            if !inspector.isInputMonitoringGranted {
                inputMonitoringBanner
            }
            liveCaptureCard
            hardwareStripCard
            recentLogCard
        }
        .padding(.horizontal, 20)
        .padding(.top, 30)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(SettingPageBackground(tint: .indigo))
    }

    // MARK: Private

    @Environment(\.colorScheme) private var colorScheme

    private let quickTestButtons: [(number: Int, labelKey: LocalizedStringKey)] = [
        (0, "mouse.recognition.button.left"),
        (1, "mouse.recognition.button.right"),
        (2, "mouse.recognition.button.middle"),
        (3, "mouse.recognition.pill.side_1"),
        (4, "mouse.recognition.pill.side_2"),
    ]

    private let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SS"
        return formatter
    }()

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(SettingTint.indigo.gradient)
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.8)
                Image(systemSymbol: .computermouse)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.white)
            }
            .frame(width: 36, height: 36)
            .shadow(color: SettingTint.indigo.color.opacity(0.28), radius: 6, y: 3)

            VStack(alignment: .leading, spacing: 2) {
                Text("mouse.recognition.window_title")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                Text("mouse.recognition.subtitle")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)
            captureStatusPill
        }
    }

    @ViewBuilder
    private var captureStatusPill: some View {
        switch inspector.captureMode {
        case .hidAndCGEventTap:
            HStack(spacing: 5) {
                Circle()
                    .fill(Color.green)
                    .frame(width: 6.5, height: 6.5)
                Text("mouse.recognition.status_hid_active")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color.green.opacity(0.12)))
        case .cgEventTapOnly:
            HStack(spacing: 5) {
                Circle()
                    .fill(Color.blue)
                    .frame(width: 6.5, height: 6.5)
                Text("mouse.recognition.status_cg_only")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color.blue.opacity(0.12)))
        case .nsEventFallback:
            HStack(spacing: 6) {
                Circle()
                    .fill(Color.orange)
                    .frame(width: 6.5, height: 6.5)
                Text("mouse.recognition.status_fallback")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Button("mouse.recognition.grant_accessibility") {
                    inspector.openAccessibilitySettings()
                }
                .buttonStyle(.link)
                .font(.system(size: 11, weight: .semibold))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color.orange.opacity(0.12)))
        case .idle:
            EmptyView()
        }
    }

    private var inputMonitoringBanner: some View {
        HStack(spacing: 10) {
            Image(systemSymbol: .exclamationmarkTriangleFill)
                .font(.system(size: 13))
                .foregroundStyle(Color.orange)
            Text("mouse.recognition.input_monitoring_hint")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button("mouse.recognition.grant_input_monitoring") {
                inspector.requestInputMonitoringAndOpenSettings()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.orange.opacity(colorScheme == .dark ? 0.14 : 0.1))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.24), lineWidth: 0.8)
        )
    }

    // MARK: - Live Capture Card

    private var liveCaptureCard: some View {
        VStack(spacing: 14) {
            VStack(spacing: 10) {
                if let event = inspector.latestEvent {
                    HStack(spacing: 7) {
                        ForEach(event.modifiers, id: \.self) { symbol in
                            keycapPill(symbol, highlighted: event.phase == .down)
                        }
                        HStack(spacing: 6) {
                            Image(systemSymbol: .computermouse)
                                .font(.system(size: 13, weight: .semibold))
                            Text(event.buttonName)
                                .font(.system(size: 15, weight: .semibold, design: .rounded))
                        }
                        .foregroundStyle(event.phase == .down ? Color.white : Color.primary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(
                                    event.phase == .down
                                        ? AnyShapeStyle(SettingTint.indigo.gradient)
                                        : AnyShapeStyle(Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.06))
                                )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(
                                    event.phase == .down
                                        ? Color.white.opacity(0.22)
                                        : Color.primary.opacity(0.1),
                                    lineWidth: 0.8
                                )
                        )
                        .scaleEffect(event.phase == .down ? 1.03 : 1.0)
                        .animation(SettingMotion.spring, value: event.id)

                        Text(event.phase.localizedLabel)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(phaseColor(for: event.phase))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                Capsule().fill(phaseColor(for: event.phase).opacity(0.14))
                            )
                    }

                    Text(event.technicalSummary)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                } else {
                    VStack(spacing: 6) {
                        Image(systemSymbol: .computermouse)
                            .font(.system(size: 22, weight: .light))
                            .foregroundStyle(.tertiary)
                        Text("mouse.recognition.waiting")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 74)

            Divider().opacity(0.55)

            HStack(spacing: 6) {
                ForEach(quickTestButtons, id: \.number) { item in
                    let isPressed = inspector.activePressedButtons.contains(item.number)
                    let isSeen = inspector.seenButtonNumbers.contains(item.number)
                    HStack(spacing: 4) {
                        if isPressed {
                            Circle()
                                .fill(Color.white)
                                .frame(width: 5.5, height: 5.5)
                        } else if isSeen {
                            Image(systemSymbol: .checkmarkCircleFill)
                                .font(.system(size: 10))
                                .foregroundStyle(Color.green)
                        }
                        Text(item.labelKey)
                            .font(.system(size: 11, weight: isPressed ? .semibold : .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(
                        isPressed ? Color.white : (isSeen ? Color.primary : Color.secondary)
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .padding(.horizontal, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(
                                isPressed
                                    ? SettingTint.indigo.color
                                    : (isSeen ? Color.green.opacity(0.1) : Color.primary.opacity(0.045))
                            )
                    )
                    .animation(SettingMotion.hover, value: isPressed)
                }

                ForEach(inspector.extraSeenButtons, id: \.self) { number in
                    let isPressed = inspector.activePressedButtons.contains(number)
                    HStack(spacing: 4) {
                        if isPressed {
                            Circle()
                                .fill(Color.white)
                                .frame(width: 5.5, height: 5.5)
                        } else {
                            Image(systemSymbol: .checkmarkCircleFill)
                                .font(.system(size: 10))
                                .foregroundStyle(Color.green)
                        }
                        Text("mouse.recognition.button.side \(number - 2)")
                            .font(.system(size: 11, weight: isPressed ? .semibold : .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(isPressed ? Color.white : Color.primary)
                    .padding(.vertical, 5)
                    .padding(.horizontal, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(isPressed ? SettingTint.indigo.color : Color.green.opacity(0.1))
                    )
                    .animation(SettingMotion.hover, value: isPressed)
                }
            }
        }
        .padding(14)
        .modifier(SettingCardSurface(radius: 14))
    }

    // MARK: - Hardware Info Strip

    private var hardwareStripCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("mouse.recognition.hardware_section")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()

                if inspector.devices.count > 1 {
                    Menu {
                        ForEach(inspector.devices) { device in
                            Button {
                                inspector.selectedDeviceID = device.id
                            } label: {
                                if device.id == inspector.selectedDevice?.id {
                                    Label(device.productName, systemSymbol: .checkmark)
                                } else {
                                    Text(device.productName)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(inspector.selectedDevice?.productName ?? "")
                                .font(.system(size: 11.5))
                                .lineLimit(1)
                            Image(systemSymbol: .chevronUpChevronDown)
                                .font(.system(size: 9.5, weight: .semibold))
                        }
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.primary.opacity(0.06))
                        )
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }

                Button {
                    inspector.refreshDevices()
                } label: {
                    Image(systemSymbol: .arrowClockwise)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.primary.opacity(0.05))
                        )
                }
                .buttonStyle(.plain)
                .help("mouse.recognition.refresh")
            }

            if let device = inspector.selectedDevice {
                HStack(spacing: 10) {
                    metadataCell(title: "mouse.recognition.product_name", value: device.productName)
                    metadataCell(title: "mouse.recognition.manufacturer", value: device.manufacturer)
                    metadataCell(title: "mouse.recognition.transport", value: device.transport)
                    metadataCell(
                        title: "mouse.recognition.product_id",
                        value: device.formattedProductID,
                        tooltip: device.formattedHexIDs
                    )
                }
            } else {
                Text("mouse.recognition.no_device")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 8)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .modifier(SettingCardSurface(radius: 14))
    }

    // MARK: - Recent Events Card

    private var recentLogCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("mouse.recognition.recent_section")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if !inspector.recentEvents.isEmpty {
                    Button {
                        inspector.clearHistory()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemSymbol: .trash)
                                .font(.system(size: 10.5))
                            Text("mouse.recognition.clear")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }

            if inspector.recentEvents.isEmpty {
                Text("mouse.recognition.no_events")
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(inspector.recentEvents) { item in
                            HStack(spacing: 8) {
                                Text(timeFormatter.string(from: item.timestamp))
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.tertiary)

                                Text(item.displayTitle)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(.primary)

                                Spacer()

                                Text(item.technicalSummary)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.05 : 0.03))
                            )
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxHeight: .infinity)
        .modifier(SettingCardSurface(radius: 14))
    }

    // MARK: - Subviews

    private func keycapPill(_ text: String, highlighted: Bool) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(highlighted ? Color.accentColor : Color.primary)
            .frame(minWidth: 26, minHeight: 28)
            .padding(.horizontal, 6)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.7)
            )
    }

    private func metadataCell(title: LocalizedStringKey, value: String, tooltip: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.05 : 0.032))
        )
        .help(tooltip ?? value)
    }

    private func phaseColor(for phase: MouseButtonEventRecord.Phase) -> Color {
        switch phase {
        case .down:
            SettingTint.indigo.color
        case .up:
            .secondary
        case .triggered:
            SettingTint.teal.color
        }
    }
}
