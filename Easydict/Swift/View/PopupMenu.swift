//
//  PopupMenu.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import AppKit

// MARK: - PopupMenuItem

/// One row of a ``PopupMenu``.
@objc(EZPopupMenuItem)
final class PopupMenuItem: NSObject {
    // MARK: Lifecycle

    @objc
    init(title: String, checked: Bool) {
        self.title = title
        self.isChecked = checked
    }

    // MARK: Internal

    @objc let title: String
    @objc var isChecked: Bool
    /// Disabled rows are shown as secondary text, e.g. a hint, and cannot be chosen.
    @objc var isEnabled = true
    /// Draws a separator above the row.
    @objc var hasSeparatorBefore = false
    @objc var toolTip: String?
}

// MARK: - PopupMenu

/// A small menu shown under a button in the query window, in place of the system menu: the menu
/// material, a checkmark column and a short grow-and-fade animation. Long lists scroll; the arrow
/// keys, Return and Escape work; clicking anywhere else closes it.
@objc(EZPopupMenu)
final class PopupMenu: NSObject {
    // MARK: Lifecycle

    private init(items: [PopupMenuItem], anchor: NSView, onSelect: @escaping (Int) -> ()) {
        self.items = items
        self.anchor = anchor
        self.onSelect = onSelect
        super.init()
    }

    // MARK: Internal

    /// Shows the menu under `anchor`; `onSelect` gets the index of the chosen item.
    @objc(showItems:fromView:onSelect:)
    static func show(_ items: [PopupMenuItem], from anchor: NSView, onSelect: @escaping (Int) -> ()) {
        current?.dismiss(animated: false)
        guard let window = anchor.window, !items.isEmpty else { return }
        let menu = PopupMenu(items: items, anchor: anchor, onSelect: onSelect)
        current = menu
        menu.present(in: window)
    }

    // MARK: Fileprivate

    fileprivate func rowDidHover(_ index: Int) {
        highlight(index)
    }

    fileprivate func rowDidClick(_ index: Int) {
        choose(index)
    }

    // MARK: Private

    private enum Metrics {
        static let rowHeight: CGFloat = 26
        static let separatorHeight: CGFloat = 9
        static let inset: CGFloat = 5
        static let checkColumn: CGFloat = 22
        static let trailingPadding: CGFloat = 14
        static let minWidth: CGFloat = 120
        static let maxWidth: CGFloat = 320
        static let maxHeight: CGFloat = 360
        static let gap: CGFloat = 4
        static let font = NSFont.systemFont(ofSize: 13)
    }

    private static var current: PopupMenu?

    private let items: [PopupMenuItem]
    private weak var anchor: NSView?
    private let onSelect: (Int) -> ()

    private var panel: NSPanel?
    private var rows: [PopupMenuRow] = []
    private var highlightedIndex: Int?
    private var monitors: [Any] = []
    private var isClosing = false
    private weak var parentWindow: NSWindow?

    private var reducesMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private func present(in window: NSWindow) {
        guard let anchor else { return }
        parentWindow = window

        // Size from the content.
        let textWidth = items.map { ($0.title as NSString).size(withAttributes: [.font: Metrics.font]).width }
            .max() ?? 0
        let width = min(
            Metrics.maxWidth,
            max(
                Metrics.minWidth,
                anchor.bounds.width,
                ceil(textWidth) + Metrics.checkColumn + Metrics.trailingPadding + Metrics.inset * 2
            )
        )
        let contentHeight = items.reduce(Metrics.inset * 2) { height, item in
            height + Metrics.rowHeight + (item.hasSeparatorBefore ? Metrics.separatorHeight : 0)
        }
        let height = min(contentHeight, Metrics.maxHeight)

        // Place under the anchor, or above it when there is no room below.
        let anchorRect = window.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        let visible = (window.screen ?? NSScreen.main)?.visibleFrame ?? .infinite
        var opensUpward = false
        var origin = NSPoint(x: anchorRect.minX, y: anchorRect.minY - Metrics.gap - height)
        if origin.y < visible.minY {
            opensUpward = true
            origin.y = anchorRect.maxY + Metrics.gap
        }
        origin.x = min(max(origin.x, visible.minX + 4), visible.maxX - width - 4)

        let panel = PopupMenuPanel(
            contentRect: NSRect(origin: origin, size: NSSize(width: width, height: height)),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        self.panel = panel

        let background = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        background.material = .menu
        background.blendingMode = .behindWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 10
        background.layer?.masksToBounds = true
        background.layer?.borderWidth = 1 / (window.backingScaleFactor > 0 ? window.backingScaleFactor : 2)
        background.layer?.borderColor = NSColor.separatorColor.cgColor
        panel.contentView = background

        let scrollView = NSScrollView(frame: background.bounds)
        scrollView.autoresizingMask = [.width, .height]
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = contentHeight > height
        scrollView.scrollerStyle = .overlay
        scrollView.verticalScrollElasticity = contentHeight > height ? .allowed : .none
        background.addSubview(scrollView)

        let document = PopupMenuDocumentView(frame: NSRect(x: 0, y: 0, width: width, height: contentHeight))
        var y = Metrics.inset
        for (index, item) in items.enumerated() {
            if item.hasSeparatorBefore {
                let separator = NSBox(frame: NSRect(
                    x: Metrics.inset + 6,
                    y: y + 4,
                    width: width - (Metrics.inset + 6) * 2,
                    height: 1
                ))
                separator.boxType = .separator
                document.addSubview(separator)
                y += Metrics.separatorHeight
            }
            let row = PopupMenuRow(
                frame: NSRect(x: Metrics.inset, y: y, width: width - Metrics.inset * 2, height: Metrics.rowHeight),
                item: item,
                index: index,
                font: Metrics.font,
                checkColumn: Metrics.checkColumn,
                menu: self
            )
            document.addSubview(row)
            rows.append(row)
            y += Metrics.rowHeight
        }
        scrollView.documentView = document
        if let checked = rows.first(where: { $0.item.isChecked }) {
            document.scrollToVisible(checked.frame.insetBy(dx: 0, dy: -Metrics.rowHeight))
        }

        window.addChildWindow(panel, ordered: .above)
        installMonitors()
        animateIn(opensUpward: opensUpward)
    }

    private func animateIn(opensUpward: Bool) {
        guard let panel, let layer = panel.contentView?.layer else { return }
        panel.alphaValue = 0
        panel.orderFront(nil)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }
        guard !reducesMotion else { return }
        // Grow from the edge next to the anchor.
        let size = layer.bounds.size
        let pivot = CGPoint(x: size.width / 2, y: opensUpward ? 0 : size.height)
        var transform = CATransform3DMakeTranslation(pivot.x, pivot.y, 0)
        transform = CATransform3DScale(transform, 0.94, 0.94, 1)
        transform = CATransform3DTranslate(transform, -pivot.x, -pivot.y, 0)
        let grow = CABasicAnimation(keyPath: "transform")
        grow.fromValue = NSValue(caTransform3D: transform)
        grow.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        grow.duration = 0.18
        grow.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
        layer.add(grow, forKey: "ez_grow")
    }

    private func installMonitors() {
        let mouseDown = NSEvent.addLocalMonitorForEvents(matching: [
            .leftMouseDown,
            .rightMouseDown,
            .otherMouseDown,
        ]) { [weak self] event in
            guard let self, let panel else { return event }
            if event.window === panel {
                return event
            }
            dismiss(animated: true)
            // Like a menu: the click that closes it does nothing else.
            return nil
        }
        let keyDown = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return handleKey(event) ? nil : event
        }
        let outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.dismiss(animated: true)
        }
        monitors = [mouseDown, keyDown, outside].compactMap { $0 }
        if let parentWindow {
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(parentWindowWillClose),
                name: NSWindow.willCloseNotification,
                object: parentWindow
            )
        }
    }

    @objc
    private func parentWindowWillClose() {
        dismiss(animated: false)
    }

    /// Returns whether the key was handled.
    private func handleKey(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case 53: // Escape
            dismiss(animated: true)
        case 125: // Down
            moveHighlight(by: 1)
        case 126: // Up
            moveHighlight(by: -1)
        case 36, 76: // Return, Enter
            if let highlightedIndex {
                choose(highlightedIndex)
            } else {
                dismiss(animated: true)
            }
        default:
            return false
        }
        return true
    }

    private func moveHighlight(by step: Int) {
        let enabled = items.indices.filter { items[$0].isEnabled }
        guard !enabled.isEmpty else { return }
        let start = highlightedIndex ?? items.firstIndex(where: \.isChecked) ?? (step > 0 ? -1 : items.count)
        let next = step > 0 ? enabled.first { $0 > start } : enabled.last { $0 < start }
        if let next {
            highlight(next)
            rows[next].scrollToVisible(rows[next].bounds.insetBy(dx: 0, dy: -4))
        }
    }

    private func highlight(_ index: Int?) {
        guard highlightedIndex != index else { return }
        if let highlightedIndex {
            rows[highlightedIndex].isHighlighted = false
        }
        highlightedIndex = index
        if let index, items[index].isEnabled {
            rows[index].isHighlighted = true
        }
    }

    private func choose(_ index: Int) {
        guard !isClosing, items.indices.contains(index), items[index].isEnabled else { return }
        isClosing = true
        // A short blink of the chosen row, like a menu, then close.
        let row = rows[index]
        row.isHighlighted = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
            row.isHighlighted = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [self] in
                isClosing = false
                dismiss(animated: true)
                onSelect(index)
            }
        }
    }

    private func dismiss(animated: Bool) {
        guard let panel else { return }
        self.panel = nil
        for monitor in monitors {
            NSEvent.removeMonitor(monitor)
        }
        monitors = []
        NotificationCenter.default.removeObserver(self)
        if Self.current === self {
            Self.current = nil
        }

        let close = {
            panel.parent?.removeChildWindow(panel)
            panel.orderOut(nil)
        }
        guard animated else {
            close()
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            panel.animator().alphaValue = 0
        } completionHandler: {
            close()
        }
    }
}

// MARK: - PopupMenuPanel

/// Never takes the keyboard from the query window; the menu reads keys through a monitor.
private final class PopupMenuPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

// MARK: - PopupMenuDocumentView

private final class PopupMenuDocumentView: NSView {
    override var isFlipped: Bool { true }
}

// MARK: - PopupMenuRow

private final class PopupMenuRow: NSView {
    // MARK: Lifecycle

    init(frame: NSRect, item: PopupMenuItem, index: Int, font: NSFont, checkColumn: CGFloat, menu: PopupMenu) {
        self.item = item
        self.index = index
        self.ownerMenu = menu
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 6
        toolTip = item.toolTip

        let check = NSImageView(frame: NSRect(x: 6, y: (frame.height - 14) / 2, width: 14, height: 14))
        check.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .semibold))
        check.contentTintColor = .labelColor
        check.isHidden = !item.isChecked
        addSubview(check)

        let label = NSTextField(labelWithString: item.title)
        label.font = font
        label.textColor = item.isEnabled ? .labelColor : .secondaryLabelColor
        label.lineBreakMode = .byTruncatingTail
        label.sizeToFit()
        label.frame = NSRect(
            x: checkColumn,
            y: (frame.height - label.frame.height) / 2,
            width: frame.width - checkColumn - 8,
            height: label.frame.height
        )
        addSubview(label)

        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self
        ))
        updateHighlight()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: Internal

    override var isFlipped: Bool { true }

    let item: PopupMenuItem
    let index: Int

    var isHighlighted = false {
        didSet {
            if oldValue != isHighlighted {
                updateHighlight()
            }
        }
    }

    override func mouseEntered(with event: NSEvent) {
        ownerMenu?.rowDidHover(index)
    }

    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) {
            ownerMenu?.rowDidClick(index)
        }
    }

    override func mouseDown(with event: NSEvent) {}

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateHighlight()
    }

    // MARK: Private

    private weak var ownerMenu: PopupMenu?

    private func updateHighlight() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let fill = NSColor(white: isDark ? 1 : 0, alpha: isDark ? 0.12 : 0.07)
            layer?.backgroundColor = isHighlighted && item.isEnabled ? fill.cgColor : NSColor.clear.cgColor
        }
    }
}
