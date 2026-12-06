//
//  PopupMenu.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import AppKit
import SFSafeSymbols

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
    /// Small leading icon, e.g. a language badge, drawn between the checkmark and the title.
    @objc var image: NSImage?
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

    fileprivate func rowDidUnhover(_ index: Int) {
        if highlightedIndex == index {
            highlight(nil)
        }
    }

    fileprivate func rowDidClick(_ index: Int) {
        choose(index)
    }

    // MARK: Private

    private enum Metrics {
        static let cornerRadius: CGFloat = 8
        static let rowCornerRadius: CGFloat = 4
        static let inset: CGFloat = 4
        static let rowHeight: CGFloat = 22
        static let separatorHeight: CGFloat = 9
        static let checkColumn: CGFloat = 20
        static let imageSize = NSSize(width: 20, height: 18)
        static let imageGap: CGFloat = 6
        static let labelTrailingInset: CGFloat = 10
        static let minWidth: CGFloat = 84
        static let maxWidth: CGFloat = 300
        static let maxHeight: CGFloat = 320
        static let gap: CGFloat = 4
        static let slideOffset: CGFloat = 4
        static let font = NSFont.systemFont(ofSize: 12.5)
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

    /// Nine-slice rounded mask so WindowServer clips both the behind-window blur and the drop shadow.
    private func roundedMaskImage(cornerRadius: CGFloat) -> NSImage {
        let edge = cornerRadius * 2 + 1
        let size = NSSize(width: edge, height: edge)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(
            top: cornerRadius,
            left: cornerRadius,
            bottom: cornerRadius,
            right: cornerRadius
        )
        image.resizingMode = .stretch
        return image
    }

    private func present(in window: NSWindow) {
        guard let anchor else { return }
        parentWindow = window

        // Size from the content, staying flush with compact trigger buttons when text is short.
        let textWidth = items.map {
            ($0.title as NSString).size(withAttributes: [.font: Metrics.font]).width
                + ($0.image == nil ? 0 : Metrics.imageSize.width + Metrics.imageGap)
        }.max() ?? 0
        // NSTextField adds ~4pt of horizontal cell padding around measured string width.
        let contentWidth = ceil(textWidth) + 4 + Metrics.checkColumn + Metrics.labelTrailingInset + Metrics.inset * 2
        let width = min(
            Metrics.maxWidth,
            max(Metrics.minWidth, ceil(anchor.bounds.width), contentWidth)
        )
        let contentHeight = items.reduce(Metrics.inset * 2) { height, item in
            height + Metrics.rowHeight + (item.hasSeparatorBefore ? Metrics.separatorHeight : 0)
        }

        // Keep the menu on the anchor's display, including when the parent spans two displays.
        let anchorRect = window.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        let anchorCenter = NSPoint(x: anchorRect.midX, y: anchorRect.midY)
        let screen = NSScreen.screens.first { $0.frame.contains(anchorCenter) } ?? window.screen ?? NSScreen.main
        let visible = screen?.visibleFrame ?? .infinite
        let belowTop = min(anchorRect.minY - Metrics.gap, visible.maxY)
        let aboveBottom = max(anchorRect.maxY + Metrics.gap, visible.minY)
        let availableBelow = max(0, belowTop - visible.minY)
        let availableAbove = max(0, visible.maxY - aboveBottom)
        let preferredHeight = min(contentHeight, Metrics.maxHeight)
        let opensUpward = preferredHeight > availableBelow && availableAbove > availableBelow
        let height = min(preferredHeight, opensUpward ? availableAbove : availableBelow)
        let origin = NSPoint(
            x: min(max(anchorRect.minX, visible.minX + 4), visible.maxX - width - 4),
            y: opensUpward ? aboveBottom : belowTop - height
        )

        let isMangaInk = AppThemeHelper.shared.isMangaInk
        let menuCornerRadius: CGFloat = isMangaInk ? 11 : Metrics.cornerRadius
        let rowCornerRadius: CGFloat = isMangaInk ? 6 : Metrics.rowCornerRadius
        let shadowPad: CGFloat = isMangaInk ? 4 : 0
        let panelOrigin = NSPoint(x: origin.x, y: origin.y - shadowPad)
        let panelSize = NSSize(width: width + shadowPad, height: height + shadowPad)

        let panel = PopupMenuPanel(
            contentRect: NSRect(origin: panelOrigin, size: panelSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.appearance = window.effectiveAppearance
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = !isMangaInk
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        self.panel = panel

        let contentHost: NSView
        let cardFrame: NSRect
        if isMangaInk {
            cardFrame = NSRect(x: 0, y: shadowPad, width: width, height: height)
            let mangaContainer = PopupMenuMangaContainerView(
                frame: NSRect(origin: .zero, size: panelSize),
                cardFrame: cardFrame,
                cornerRadius: menuCornerRadius,
                shadowOffset: 3.5
            )
            panel.contentView = mangaContainer
            contentHost = mangaContainer
        } else {
            cardFrame = NSRect(x: 0, y: 0, width: width, height: height)
            let background = NSVisualEffectView(frame: cardFrame)
            background.material = .menu
            background.blendingMode = .behindWindow
            background.state = .active
            background.maskImage = roundedMaskImage(cornerRadius: menuCornerRadius)
            panel.contentView = background
            contentHost = background
        }

        let scrollView = NSScrollView(frame: cardFrame)
        scrollView.autoresizingMask = isMangaInk ? [] : [.width, .height]
        scrollView.drawsBackground = false
        scrollView.wantsLayer = true
        scrollView.layer?.cornerRadius = menuCornerRadius
        scrollView.layer?.masksToBounds = true
        scrollView.hasVerticalScroller = contentHeight > height
        scrollView.scrollerStyle = .overlay
        scrollView.verticalScrollElasticity = contentHeight > height ? .allowed : .none
        contentHost.addSubview(scrollView)

        let document = PopupMenuDocumentView(frame: NSRect(x: 0, y: 0, width: width, height: contentHeight))
        var y = Metrics.inset
        for (index, item) in items.enumerated() {
            if item.hasSeparatorBefore {
                let separatorFrame = NSRect(
                    x: Metrics.inset + 6,
                    y: y + 4,
                    width: width - (Metrics.inset + 6) * 2,
                    height: 1
                )
                if isMangaInk {
                    let rule = PopupMenuMangaSeparatorView(frame: separatorFrame)
                    document.addSubview(rule)
                } else {
                    let separator = NSBox(frame: separatorFrame)
                    separator.boxType = .separator
                    document.addSubview(separator)
                }
                y += Metrics.separatorHeight
            }
            let row = PopupMenuRow(
                frame: NSRect(x: Metrics.inset, y: y, width: width - Metrics.inset * 2, height: Metrics.rowHeight),
                item: item,
                index: index,
                font: Metrics.font,
                checkColumn: Metrics.checkColumn,
                imageSize: Metrics.imageSize,
                imageGap: Metrics.imageGap,
                trailingInset: Metrics.labelTrailingInset,
                cornerRadius: rowCornerRadius,
                isMangaInk: isMangaInk,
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

        let borderView = PopupMenuBorderView(
            frame: cardFrame,
            cornerRadius: menuCornerRadius,
            isMangaInk: isMangaInk
        )
        borderView.autoresizingMask = isMangaInk ? [] : [.width, .height]
        contentHost.addSubview(borderView)

        window.addChildWindow(panel, ordered: .above)
        installMonitors()
        animateIn(opensUpward: opensUpward)
    }

    private func animateIn(opensUpward: Bool) {
        guard let panel else { return }
        let targetFrame = panel.frame
        if !reducesMotion {
            var startFrame = targetFrame
            startFrame.origin.y += opensUpward ? -Metrics.slideOffset : Metrics.slideOffset
            panel.setFrame(startFrame, display: false)
        }
        panel.alphaValue = 0
        panel.orderFront(nil)
        panel.invalidateShadow()

        NSAnimationContext.runAnimationGroup { context in
            context.duration = reducesMotion ? 0.11 : 0.14
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1)
            panel.animator().alphaValue = 1
            if !reducesMotion {
                panel.animator().setFrame(targetFrame, display: true)
            }
        } completionHandler: {
            panel.invalidateShadow()
        }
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
            swallowNextMouseUp(for: event.type)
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

    /// Consumes the matching mouseUp after a menu-dismissing mouseDown so EZButton
    /// (which triggers on mouseUp whenever hovered) does not immediately reopen the menu.
    private func swallowNextMouseUp(for mouseDownType: NSEvent.EventType) {
        let upMask: NSEvent.EventTypeMask = switch mouseDownType {
        case .rightMouseDown: .rightMouseUp
        case .otherMouseDown: .otherMouseUp
        default: .leftMouseUp
        }
        var localMonitor: Any?
        var globalMonitor: Any?
        let cleanup = {
            if let localMonitor {
                NSEvent.removeMonitor(localMonitor)
            }
            if let globalMonitor {
                NSEvent.removeMonitor(globalMonitor)
            }
            localMonitor = nil
            globalMonitor = nil
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [upMask, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { event in
            let isMatchingUp = event.type == .leftMouseUp
                || event.type == .rightMouseUp
                || event.type == .otherMouseUp
            cleanup()
            return isMatchingUp ? nil : event
        }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: upMask) { _ in
            cleanup()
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
        // A brief confirmation blink like a native macOS menu, then close.
        let row = rows[index]
        row.isHighlighted = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
            row.isHighlighted = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [self] in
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
            context.duration = 0.10
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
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

// MARK: - PopupMenuMangaContainerView

/// Draws a Manga Ink warm-paper menu surface with subtle halftone dots and a crisp hard offset shadow.
private final class PopupMenuMangaContainerView: NSView {
    // MARK: Lifecycle

    init(frame: NSRect, cardFrame: NSRect, cornerRadius: CGFloat, shadowOffset: CGFloat) {
        self.cardFrame = cardFrame
        self.cornerRadius = cornerRadius
        self.shadowOffset = shadowOffset
        super.init(frame: frame)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: Internal

    override func draw(_ dirtyRect: NSRect) {
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua

        // Hard comic offset shadow (AppKit y points up, so downward offset is negative y).
        let shadowRect = NSRect(
            x: cardFrame.origin.x + shadowOffset,
            y: cardFrame.origin.y - shadowOffset,
            width: cardFrame.width,
            height: cardFrame.height
        )
        let shadowColor = isDark
            ? NSColor(srgbRed: 6 / 255, green: 6 / 255, blue: 6 / 255, alpha: 1)
            : NSColor(srgbRed: 18 / 255, green: 18 / 255, blue: 18 / 255, alpha: 1)
        shadowColor.setFill()
        NSBezierPath(roundedRect: shadowRect, xRadius: cornerRadius, yRadius: cornerRadius).fill()

        // Warm manga paper fill.
        let cardPath = NSBezierPath(roundedRect: cardFrame, xRadius: cornerRadius, yRadius: cornerRadius)
        let paperColor = isDark
            ? NSColor(srgbRed: 32 / 255, green: 31 / 255, blue: 28 / 255, alpha: 1)
            : NSColor(srgbRed: 255 / 255, green: 253 / 255, blue: 246 / 255, alpha: 1)
        paperColor.setFill()
        cardPath.fill()

        // Subtle halftone corner wash clipped to the paper card.
        NSGraphicsContext.saveGraphicsState()
        cardPath.addClip()
        let patternW = min(cardFrame.width, 90)
        let patternH = min(cardFrame.height, 64)
        let spacing: CGFloat = 5.5
        let dotRadius: CGFloat = 0.9
        let maxAlpha: CGFloat = isDark ? 0.10 : 0.13
        var y = cardFrame.maxY - spacing * 0.5
        while y >= cardFrame.maxY - patternH {
            let ny = (cardFrame.maxY - y) / max(patternH, 1)
            var x = cardFrame.maxX - spacing * 0.5
            while x >= cardFrame.maxX - patternW {
                let nx = (cardFrame.maxX - x) / max(patternW, 1)
                let dist = sqrt(nx * nx + ny * ny)
                if dist < 1 {
                    let alpha = maxAlpha * pow(1 - dist, 1.5)
                    let dotColor = isDark
                        ? NSColor(srgbRed: 240 / 255, green: 234 / 255, blue: 224 / 255, alpha: alpha)
                        : NSColor(srgbRed: 18 / 255, green: 18 / 255, blue: 18 / 255, alpha: alpha)
                    dotColor.setFill()
                    NSBezierPath(ovalIn: NSRect(
                        x: x - dotRadius,
                        y: y - dotRadius,
                        width: dotRadius * 2,
                        height: dotRadius * 2
                    )).fill()
                }
                x -= spacing
            }
            y -= spacing
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    // MARK: Private

    private let cardFrame: NSRect
    private let cornerRadius: CGFloat
    private let shadowOffset: CGFloat
}

// MARK: - PopupMenuMangaSeparatorView

private final class PopupMenuMangaSeparatorView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let color = isDark
            ? NSColor(srgbRed: 240 / 255, green: 234 / 255, blue: 224 / 255, alpha: 0.18)
            : NSColor(srgbRed: 18 / 255, green: 18 / 255, blue: 18 / 255, alpha: 0.18)
        color.setFill()
        dirtyRect.fill()
    }
}

// MARK: - PopupMenuBorderView

/// Draws a crisp rounded border inside the menu mask without fighting NSVisualEffectView's layer.
private final class PopupMenuBorderView: NSView {
    // MARK: Lifecycle

    init(frame: NSRect, cornerRadius: CGFloat, isMangaInk: Bool) {
        self.cornerRadius = cornerRadius
        self.isMangaInk = isMangaInk
        super.init(frame: frame)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: Internal

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func draw(_ dirtyRect: NSRect) {
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let lineWidth: CGFloat
        let borderColor: NSColor
        if isMangaInk {
            lineWidth = 1.8
            borderColor = isDark
                ? NSColor(srgbRed: 229 / 255, green: 222 / 255, blue: 201 / 255, alpha: 0.78)
                : NSColor(srgbRed: 18 / 255, green: 18 / 255, blue: 18 / 255, alpha: 1)
        } else {
            let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
            lineWidth = 1 / max(scale, 1)
            borderColor = isDark
                ? NSColor(white: 1, alpha: 0.14)
                : NSColor(white: 0, alpha: 0.10)
        }
        let insetRect = bounds.insetBy(dx: lineWidth / 2, dy: lineWidth / 2)
        let path = NSBezierPath(
            roundedRect: insetRect,
            xRadius: max(cornerRadius - lineWidth / 2, 0),
            yRadius: max(cornerRadius - lineWidth / 2, 0)
        )
        path.lineWidth = lineWidth
        borderColor.setStroke()
        path.stroke()
    }

    // MARK: Private

    private let cornerRadius: CGFloat
    private let isMangaInk: Bool
}

// MARK: - PopupMenuDocumentView

private final class PopupMenuDocumentView: NSView {
    override var isFlipped: Bool { true }
}

// MARK: - PopupMenuRow

private final class PopupMenuRow: NSView {
    // MARK: Lifecycle

    init(
        frame: NSRect,
        item: PopupMenuItem,
        index: Int,
        font: NSFont,
        checkColumn: CGFloat,
        imageSize: NSSize,
        imageGap: CGFloat,
        trailingInset: CGFloat,
        cornerRadius: CGFloat,
        isMangaInk: Bool,
        menu: PopupMenu
    ) {
        self.item = item
        self.index = index
        self.isMangaInk = isMangaInk
        self.ownerMenu = menu
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = cornerRadius
        toolTip = item.toolTip

        let check = NSImageView(frame: NSRect(x: 4, y: 0, width: checkColumn - 6, height: frame.height))
        check.image = NSImage(systemSymbol: .checkmark, accessibilityDescription: nil)
            .withSymbolConfiguration(.init(pointSize: 9.5, weight: isMangaInk ? .bold : .semibold))
        check.imageScaling = .scaleNone
        check.imageAlignment = .alignCenter
        check.contentTintColor = .labelColor
        check.isHidden = !item.isChecked
        addSubview(check)
        self.checkView = check

        var labelX = checkColumn
        if let image = item.image {
            let icon = NSImageView(frame: NSRect(
                x: labelX,
                y: floor((frame.height - imageSize.height) / 2),
                width: imageSize.width,
                height: imageSize.height
            ))
            icon.image = image
            icon.imageScaling = .scaleProportionallyUpOrDown
            icon.alphaValue = item.isEnabled ? 1 : 0.5
            addSubview(icon)
            labelX += imageSize.width + imageGap
        }

        let label = NSTextField(labelWithString: item.title)
        label.font = font
        label.textColor = item.isEnabled ? .labelColor : .secondaryLabelColor
        label.lineBreakMode = .byTruncatingTail
        label.sizeToFit()
        label.frame = NSRect(
            x: labelX,
            y: floor((frame.height - label.frame.height) / 2),
            width: frame.width - labelX - trailingInset,
            height: label.frame.height
        )
        addSubview(label)
        self.titleLabel = label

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

    override func mouseExited(with event: NSEvent) {
        ownerMenu?.rowDidUnhover(index)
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

    private let isMangaInk: Bool
    private weak var ownerMenu: PopupMenu?
    private weak var checkView: NSImageView?
    private weak var titleLabel: NSTextField?

    private func updateHighlight() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let active = isHighlighted && item.isEnabled
            if isMangaInk {
                let ink = isDark
                    ? NSColor(srgbRed: 240 / 255, green: 234 / 255, blue: 224 / 255, alpha: 1)
                    : NSColor(srgbRed: 18 / 255, green: 18 / 255, blue: 18 / 255, alpha: 1)
                let invertedInk = isDark
                    ? NSColor(srgbRed: 21 / 255, green: 20 / 255, blue: 18 / 255, alpha: 1)
                    : NSColor(srgbRed: 255 / 255, green: 253 / 255, blue: 246 / 255, alpha: 1)
                let secondaryInk = isDark
                    ? NSColor(srgbRed: 168 / 255, green: 160 / 255, blue: 146 / 255, alpha: 1)
                    : NSColor(srgbRed: 84 / 255, green: 79 / 255, blue: 69 / 255, alpha: 1)
                let accent = isDark
                    ? NSColor(srgbRed: 255 / 255, green: 90 / 255, blue: 54 / 255, alpha: 1)
                    : NSColor(srgbRed: 255 / 255, green: 74 / 255, blue: 36 / 255, alpha: 1)
                layer?.backgroundColor = active ? ink.cgColor : NSColor.clear.cgColor
                titleLabel?.textColor = active ? invertedInk : (item.isEnabled ? ink : secondaryInk)
                checkView?.contentTintColor = active ? invertedInk : accent
            } else {
                let fill = NSColor(white: isDark ? 1 : 0, alpha: isDark ? 0.14 : 0.08)
                layer?.backgroundColor = active ? fill.cgColor : NSColor.clear.cgColor
            }
        }
    }
}
