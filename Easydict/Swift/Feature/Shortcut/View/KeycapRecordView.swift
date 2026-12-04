//
//  KeycapRecordView.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import AppKit
import KeyHolder
import Magnet
import Sauce

// MARK: - ShortcutRecordResult

enum ShortcutRecordResult {
    case recorded
    case cleared
    case conflict

    // MARK: Internal

    var feedbackKind: SettingFeedbackKind {
        switch self {
        case .recorded: .shortcutSaved
        case .cleared: .shortcutCleared
        case .conflict: .shortcutConflict
        }
    }
}

// MARK: - KeycapRecordView

/// KeyHolder's recorder drawn as keycaps. Recording, double-tap modifiers and delegate callbacks
/// are inherited unchanged; only the drawing, hover and result feedback are replaced.
final class KeycapRecordView: RecordView {
    // MARK: Lifecycle

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        backgroundColor = .clear
        focusRingType = .none
        clearButtonMode = .never
        setupClearButton()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupClearButton()
    }

    // MARK: Internal

    override var keyCombo: KeyCombo? {
        didSet {
            clearKeyButton.isHidden = keyCombo == nil
            needsDisplay = true
        }
    }

    override func draw(_: NSRect) {
        // Not calling super: it paints KeyHolder's own text layout.
        drawBackground()
        if isRecording {
            if liveModifiers.isEmpty {
                drawHint("setting.shortcut.recorder.recording", color: .controlAccentColor)
            } else {
                drawKeycaps(symbols(for: liveModifiers), note: "…", color: .controlAccentColor)
            }
        } else if let keyCombo {
            let modifiers = symbols(for: keyCombo.keyEquivalentModifierMask)
            if keyCombo.doubledModifiers {
                drawKeycaps(
                    modifiers + modifiers,
                    note: NSLocalizedString("setting.shortcut.recorder.double_tap", comment: ""),
                    color: .labelColor
                )
            } else {
                drawKeycaps(modifiers + [label(for: keyCombo)], note: nil, color: .labelColor)
            }
        } else {
            drawHint("setting.shortcut.recorder.placeholder", color: .secondaryLabelColor)
        }
    }

    override func drawFocusRingMask() {}

    override func flagsChanged(with event: NSEvent) {
        liveModifiers = isRecording
            ? event.modifierFlags.intersection([.command, .option, .control, .shift])
            : []
        super.flagsChanged(with: event)
    }

    override func becomeFirstResponder() -> Bool {
        flashResult = nil
        let accepted = super.becomeFirstResponder()
        needsDisplay = true
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        liveModifiers = []
        let resigned = super.resignFirstResponder()
        needsDisplay = true
        return resigned
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea {
            removeTrackingArea(hoverArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isHovered = false
        needsDisplay = true
    }

    /// Colors the border for a moment and shakes on a conflict.
    func flash(_ result: ShortcutRecordResult) {
        flashResult = result
        needsDisplay = true
        if result == .conflict, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let shake = CAKeyframeAnimation(keyPath: "transform.translation.x")
            shake.values = [0, -9, 8, -6, 4, -2, 0]
            shake.duration = 0.45
            layer?.add(shake, forKey: "shake")
        }
        flashReset?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.flashResult = nil
            self?.needsDisplay = true
        }
        flashReset = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1, execute: work)
    }

    // MARK: Private

    private let clearKeyButton = NSButton()
    private var liveModifiers: NSEvent.ModifierFlags = []
    private var isHovered = false
    private var hoverArea: NSTrackingArea?
    private var flashResult: ShortcutRecordResult?
    private var flashReset: DispatchWorkItem?

    private func setupClearButton() {
        let title = NSLocalizedString("setting.shortcut.recorder.clear", comment: "")
        clearKeyButton.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: title)
        clearKeyButton.imagePosition = .imageOnly
        clearKeyButton.isBordered = false
        clearKeyButton.contentTintColor = .tertiaryLabelColor
        // Clicking it must clear without starting a recording.
        clearKeyButton.refusesFirstResponder = true
        clearKeyButton.toolTip = title
        clearKeyButton.target = self
        clearKeyButton.action = #selector(RecordView.clearAndEndRecording)
        clearKeyButton.isHidden = true
        // Pinned with constraints: moving it from `layout()` would dirty constraints mid-pass.
        clearKeyButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(clearKeyButton)
        NSLayoutConstraint.activate([
            clearKeyButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            clearKeyButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            clearKeyButton.widthAnchor.constraint(equalToConstant: 18),
            clearKeyButton.heightAnchor.constraint(equalToConstant: 18),
        ])
    }

    private func drawBackground() {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 9, yRadius: 9)
        let accent = NSColor.controlAccentColor
        var fill = NSColor.labelColor.withAlphaComponent(isHovered ? 0.085 : 0.045)
        var stroke = isHovered ? accent.withAlphaComponent(0.55) : NSColor.labelColor.withAlphaComponent(0.1)
        var lineWidth: CGFloat = 1

        if isRecording {
            fill = accent.withAlphaComponent(0.12)
            stroke = accent
            lineWidth = 2
        } else if let flashResult {
            let color: NSColor = flashResult == .conflict ? .systemRed
                : flashResult == .recorded ? .systemGreen : .systemGray
            fill = color.withAlphaComponent(0.14)
            stroke = color
            lineWidth = 2
        }

        fill.setFill()
        path.fill()
        stroke.setStroke()
        path.lineWidth = lineWidth
        path.stroke()
    }

    private func drawHint(_ key: String, color: NSColor) {
        let text = NSLocalizedString(key, comment: "") as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11.5, weight: .medium),
            .foregroundColor: color,
        ]
        let size = text.size(withAttributes: attributes)
        text.draw(
            at: NSPoint(x: max(8, (bounds.width - size.width) / 2), y: (bounds.height - size.height) / 2),
            withAttributes: attributes
        )
    }

    private func drawKeycaps(_ keys: [String], note: String?, color: NSColor) {
        let keyAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12.5, weight: .semibold),
            .foregroundColor: color,
        ]
        let noteAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10.5),
            .foregroundColor: NSColor.secondaryLabelColor,
        ]
        let spacing: CGFloat = 4
        let capHeight: CGFloat = 22
        let widths = keys.map { max(capHeight, ceil(($0 as NSString).size(withAttributes: keyAttributes).width) + 12) }
        let noteSize = note.map { ($0 as NSString).size(withAttributes: noteAttributes) } ?? .zero
        let total = widths.reduce(0, +) + spacing * CGFloat(max(0, keys.count - 1))
            + (note == nil ? 0 : noteSize.width + spacing)
        // Leave room for the clear button on the right.
        let available = bounds.width - (keyCombo == nil || isRecording ? 0 : 20)
        var x = max(6, (available - total) / 2)
        let y = (bounds.height - capHeight) / 2

        for (key, width) in zip(keys, widths) {
            let cap = NSRect(x: x, y: y, width: width, height: capHeight)
            // The view is flipped, so a positive offset sits below the cap and reads as depth.
            NSColor.labelColor.withAlphaComponent(0.2).setFill()
            NSBezierPath(roundedRect: cap.offsetBy(dx: 0, dy: 1.5), xRadius: 5.5, yRadius: 5.5).fill()
            NSColor.controlBackgroundColor.setFill()
            let face = NSBezierPath(roundedRect: cap, xRadius: 5.5, yRadius: 5.5)
            face.fill()
            NSColor.labelColor.withAlphaComponent(0.14).setStroke()
            face.lineWidth = 0.5
            face.stroke()

            let size = (key as NSString).size(withAttributes: keyAttributes)
            (key as NSString).draw(
                at: NSPoint(x: cap.midX - size.width / 2, y: cap.midY - size.height / 2),
                withAttributes: keyAttributes
            )
            x += width + spacing
        }

        if let note {
            (note as NSString).draw(
                at: NSPoint(x: x, y: (bounds.height - noteSize.height) / 2),
                withAttributes: noteAttributes
            )
        }
    }

    /// Modifier symbols in the order macOS menus use.
    private func symbols(for modifiers: NSEvent.ModifierFlags) -> [String] {
        let order: [(NSEvent.ModifierFlags, String)] = [
            (.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘"),
        ]
        return order.compactMap { modifiers.contains($0.0) ? $0.1 : nil }
    }

    private func label(for combo: KeyCombo) -> String {
        switch combo.key {
        case .return: return "↩"
        case .tab: return "⇥"
        case .space: return "Space"
        case .delete: return "⌫"
        case .forwardDelete: return "⌦"
        case .escape: return "⎋"
        case .leftArrow: return "←"
        case .rightArrow: return "→"
        case .upArrow: return "↑"
        case .downArrow: return "↓"
        case .home: return "↖"
        case .end: return "↘"
        case .pageUp: return "⇞"
        case .pageDown: return "⇟"
        case .keypadEnter: return "⌤"
        default:
            let name = combo.key.rawValue
            if name.hasPrefix("f"), Int(name.dropFirst()) != nil {
                return name.uppercased()
            }
            return combo.keyEquivalent.uppercased()
        }
    }
}
