//
//  MangaWindowOverlay.swift
//  Easydict
//
//  The translations of a captured window, drawn over it in a click-through panel: each bubble's letters
//  covered (with the reader's erasure, else a plain paper) and its translation fitted inside. A click,
//  scroll or key press anywhere, or another app coming forward, takes it away: the page has moved on.
//

import AppKit

// MARK: - MangaWindowOverlay

@MainActor
final class MangaWindowOverlay {
    // MARK: Lifecycle

    /// `area`: the captured area, in screen points from the top left of the main display.
    init(area: CGRect) {
        let main = NSScreen.screens.first?.frame ?? .zero
        let frame = NSRect(x: area.minX, y: main.maxY - area.maxY, width: area.width, height: area.height)
        self.panel = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.fullScreenAuxiliary, .transient, .ignoresCycle]
        self.canvas = Canvas(frame: NSRect(origin: .zero, size: frame.size))
        panel.contentView = canvas

        hud.material = .hudWindow
        hud.state = .active
        hud.blendingMode = .withinWindow
        hud.wantsLayer = true
        hud.layer?.cornerRadius = 14
        hud.layer?.masksToBounds = true
        hud.isHidden = true
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        label.textColor = .labelColor
        label.alignment = .center
        label.lineBreakMode = .byTruncatingTail
        hud.addSubview(label)
        canvas.addSubview(hud)
    }

    // MARK: Internal

    var onClose: (() -> ())?

    func show() {
        guard !shown, !closed else { return }
        shown = true
        panel.orderFrontRegardless()
        let events: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel, .keyDown]
        monitor = NSEvent.addGlobalMonitorForEvents(matching: events) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
        activation = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
    }

    /// A line at the top; nil hides it. With `closesAfter`, it goes after that long, and the whole
    /// overlay too when no translation is shown.
    func status(_ text: String?, closesAfter seconds: Double? = nil) {
        hideTask?.cancel()
        guard let text, !closed else {
            hud.isHidden = true
            return
        }
        label.stringValue = text
        let width = min(canvas.bounds.width - 24, label.intrinsicContentSize.width + 32)
        hud.frame = NSRect(x: (canvas.bounds.width - width) / 2, y: 10, width: width, height: 28)
        label.frame = NSRect(x: 12, y: 5, width: width - 24, height: 18)
        hud.isHidden = false
        guard let seconds else { return }
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard let self, !Task.isCancelled else { return }
            if canvas.items.isEmpty { close() } else { hud.isHidden = true }
        }
    }

    func add(_ region: MangaTextRegion, erasure: MangaErasure?, text: String, in image: CGImage) {
        guard !closed else { return }
        let patch = erasure?.patch.flatMap(Self.image(fromDataURL:))
        let tone = Self.luminance(of: region.selectionArea, in: image)
        let dark = tone < 0.45
        let textArea = erasure?.shape.map(Self.textBox(in:)) ?? region.selectionArea.insetBy(fraction: 0.03)
        canvas.items.append(.init(
            patch: patch, patchArea: erasure?.patchArea ?? .zero,
            papers: patch == nil ? region.masks : [],
            paper: dark ? NSColor(white: 0.08, alpha: 1) : NSColor(white: 0.99, alpha: 1),
            textArea: textArea, text: text, ink: dark ? .white : NSColor(white: 0.07, alpha: 1)
        ))
        canvas.needsDisplay = true
    }

    func close() {
        guard !closed else { return }
        closed = true
        hideTask?.cancel()
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let activation { NSWorkspace.shared.notificationCenter.removeObserver(activation) }
        monitor = nil
        activation = nil
        panel.orderOut(nil)
        onClose?()
    }

    // MARK: Private

    private let panel: NSPanel
    private let canvas: Canvas
    private let hud = NSVisualEffectView()
    private let label = NSTextField(labelWithString: "")
    private var monitor: Any?
    private var activation: NSObjectProtocol?
    private var hideTask: Task<(), Never>?
    private var shown = false
    private var closed = false

    /// The largest rectangle inside the bubble's outline (its bands' usable spans), so a round bubble's
    /// text keeps off the outline at the corners.
    private static func textBox(in shape: MangaErasure.Shape) -> CGRect {
        let rows = shape.rows, count = Double(rows.count)
        var best = CGRect(x: 0.06, y: 0.06, width: 0.88, height: 0.88), largest = 0.0
        for top in rows.indices {
            var left = 0.0, right = 1.0
            for bottom in top ..< rows.count {
                left = max(left, rows[bottom].first ?? 1)
                right = min(right, rows[bottom].last ?? 0)
                guard right > left else { break }
                let height = Double(bottom - top + 1) / count
                if (right - left) * height > largest {
                    largest = (right - left) * height
                    best = CGRect(x: left, y: Double(top) / count, width: right - left, height: height)
                }
            }
        }
        let area = shape.area
        return CGRect(
            x: area.minX + best.minX * area.width, y: area.minY + best.minY * area.height,
            width: best.width * area.width, height: best.height * area.height
        )
    }

    private static func image(fromDataURL url: String) -> CGImage? {
        guard let comma = url.firstIndex(of: ","),
              let data = Data(base64Encoded: String(url[url.index(after: comma)...])),
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// Mean brightness (0…1) of a normalized area of the image: a dark caption box gets a dark paper.
    private static func luminance(of area: CGRect, in image: CGImage) -> CGFloat {
        let width = CGFloat(image.width), height = CGFloat(image.height)
        let pixels = CGRect(
            x: area.minX * width,
            y: area.minY * height,
            width: area.width * width,
            height: area.height * height
        )
        .integral.intersection(CGRect(x: 0, y: 0, width: width, height: height))
        guard pixels.width >= 1, pixels.height >= 1, let crop = image.cropping(to: pixels) else { return 1 }
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let context = CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return 1 }
        context.interpolationQuality = .medium
        context.draw(crop, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return (0.299 * CGFloat(pixel[0]) + 0.587 * CGFloat(pixel[1]) + 0.114 * CGFloat(pixel[2])) / 255
    }
}

// MARK: - Canvas

private final class Canvas: NSView {
    // MARK: Internal

    struct Item {
        let patch: CGImage?
        let patchArea: CGRect
        let papers: [CGRect]
        let paper: NSColor
        let textArea: CGRect
        let text: String
        let ink: NSColor
    }

    override var isFlipped: Bool { true }

    var items: [Item] = []

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        for item in items {
            if let patch = item.patch {
                let area = scaled(item.patchArea)
                context.saveGState()
                context.translateBy(x: area.minX, y: area.maxY)
                context.scaleBy(x: 1, y: -1)
                context.draw(patch, in: CGRect(origin: .zero, size: area.size))
                context.restoreGState()
            }
            item.paper.setFill()
            for paper in item.papers {
                NSBezierPath(roundedRect: scaled(paper).insetBy(dx: -2, dy: -2), xRadius: 6, yRadius: 6).fill()
            }
            let box = scaled(item.textArea)
            let text = fitted(item.text, in: box, ink: item.ink)
            let height = text.boundingRect(
                with: NSSize(width: box.width, height: .greatestFiniteMagnitude),
                options: options
            ).height
            text.draw(
                with: NSRect(x: box.minX, y: box.midY - height / 2, width: box.width, height: height),
                options: options
            )
        }
    }

    // MARK: Private

    private let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]

    private func scaled(_ area: CGRect) -> CGRect {
        CGRect(
            x: area.minX * bounds.width, y: area.minY * bounds.height,
            width: area.width * bounds.width, height: area.height * bounds.height
        )
    }

    /// The largest size, from 26 pt down to 8, at which the translation fits the box.
    private func fitted(_ text: String, in box: CGRect, ink: NSColor) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byWordWrapping
        paragraph.lineHeightMultiple = 0.95
        var size = min(26, max(8, box.height * 0.45))
        while true {
            let font = NSFont(name: "PingFangSC-Semibold", size: size) ?? .boldSystemFont(ofSize: size)
            let attributed = NSAttributedString(
                string: text, attributes: [.font: font, .foregroundColor: ink, .paragraphStyle: paragraph]
            )
            let needed = attributed.boundingRect(
                with: NSSize(width: box.width, height: .greatestFiniteMagnitude),
                options: options
            )
            if size <= 8 || (needed.height <= box.height && needed.width <= box.width + 0.5) { return attributed }
            size -= 0.5
        }
    }
}

extension CGRect {
    fileprivate func insetBy(fraction: CGFloat) -> CGRect {
        insetBy(dx: width * fraction, dy: height * fraction)
    }
}
