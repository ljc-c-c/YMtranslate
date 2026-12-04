//
//  ScreenshotOverlayView.swift
//  Easydict
//
//  Created by tisfeng on 2025/3/11.
//  Copyright © 2025 izual. All rights reserved.
//

import Defaults
import SwiftUI

// MARK: - ScreenshotOverlayView

struct ScreenshotOverlayView: View {
    // MARK: Lifecycle

    init(state: ScreenshotState) {
        self.state = state
        self.backgroundImage = NSImage(cgImage: state.displayImage, size: state.screen.frame.size)
    }

    // MARK: Internal

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            backgroundLayer
            selectionLayer
            ScreenshotCrosshairView(crosshair: state.crosshair)

            if state.isTipVisible {
                tipLayer
            }
        }
        .ignoresSafeArea()
    }

    // MARK: Private

    @ObservedObject private var state: ScreenshotState

    private let backgroundImage: NSImage

    @Default(.screenshotAccentColor) private var accentColorHex

    private var accentNSColor: NSColor {
        NSColor(screenshotHex: accentColorHex) ?? .white
    }

    private var accentColor: Color {
        Color(nsColor: accentNSColor)
    }

    /// Dark halo around light border colours, light halo around dark ones.
    private var accentHaloColor: Color {
        let color = accentNSColor.usingColorSpace(.sRGB) ?? .white
        let luminance = 0.2126 * color.redComponent + 0.7152 * color.greenComponent + 0.0722 * color.blueComponent
        return luminance > 0.5 ? Color.black.opacity(0.3) : Color.white.opacity(0.6)
    }

    // MARK: Gestures

    /// Drag gesture for selection
    private var drag: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged(handleDragChange)
            .onEnded(handleDragEnd)
    }

    // MARK: View Components

    /// Background screenshot with dark overlay
    private var backgroundLayer: some View {
        Group {
            Image(nsImage: backgroundImage)
                .resizable()
                .scaledToFit()

            Rectangle()
                .fill(Color.black.opacity(state.shouldHideDarkOverlay ? 0 : 0.3))
                .animation(.easeInOut, value: state.shouldHideDarkOverlay)
        }
    }

    /// Selection area and drag gesture handling
    private var selectionLayer: some View {
        GeometryReader { geometry in
            ZStack {
                if !state.selectedRect.isEmpty {
                    selectionRectangleView
                }
            }

            // Gesture recognition layer
            Rectangle()
                .fill(Color.clear)
                .frame(width: geometry.size.width, height: geometry.size.height)
                .contentShape(Rectangle())
                .gesture(drag)
        }
    }

    /// Visual representation of the selection area, like the system screenshot.
    ///
    /// A translucent grey fill shows the area on light backgrounds and the border (accent colour,
    /// white by default) outlines it on dark ones; a hairline in the opposite brightness just
    /// outside the border keeps any chosen colour visible on any background.
    private var selectionRectangleView: some View {
        let rect = state.selectedRect
        return ZStack(alignment: .topLeading) {
            Path { $0.addRect(rect) }
                .fill(Color.gray.opacity(0.3))
            Path { $0.addRect(rect.insetBy(dx: -1, dy: -1)) }
                .stroke(accentHaloColor, lineWidth: 1)
            Path { $0.addRect(rect) }
                .stroke(accentColor, lineWidth: 1)

            sizeBadge(for: rect)
        }
        .allowsHitTesting(false)
    }

    /// Tip layer at bottom-left corner
    private var tipLayer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if state.isKeyboardAvailable {
                Text("screenshot.tip.capture_last_area_desc")
                Divider()
                Text("screenshot.tip.cancel_capture_desc")
            } else {
                Text("screenshot.tip.keyboard_unavailable")
                    .frame(maxWidth: 420, alignment: .leading)
            }
        }
        .foregroundStyle(.white)
        .allowsHitTesting(false)
        .fixedSize(horizontal: true, vertical: false)
        .padding(.vertical, 12)
        .padding(.horizontal, 16)
        .background {
            GeometryReader { geometry in
                RoundedRectangle(cornerRadius: 5)
                    .fill(Color.black.opacity(0.8))
                    .overlay {
                        RoundedRectangle(cornerRadius: 5)
                            .strokeBorder(Color.white.opacity(0.5), lineWidth: 1)
                    }
                    // Get the tip frame
                    .onAppear {
                        state.tipFrame = CGRect(
                            x: state.screen.frame.minX,
                            y: state.screen.frame.minY,
                            width: geometry.size.width,
                            height: geometry.size.height
                        )
                    }
            }
        }
    }

    /// "W × H" above the selection (inside it when there is no room above).
    private func sizeBadge(for rect: CGRect) -> some View {
        let roomAbove = rect.minY > 26
        return Text(verbatim: "\(Int(rect.width)) × \(Int(rect.height))")
            .font(.system(size: 11, weight: .medium).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.75)))
            .fixedSize()
            .offset(x: rect.minX, y: roomAbove ? rect.minY - 24 : rect.minY + 6)
    }

    // MARK: Event Handlers

    /// Handle drag gesture change
    private func handleDragChange(_ value: DragGesture.Value) {
        // Cancel any pending preview screenshot if user starts dragging
        Screenshot.shared.cancelPreviewScreenshotTimer()

        let adjustedStartLocation = CGPoint(
            x: value.startLocation.x,
            y: value.startLocation.y
        )
        let adjustedLocation = CGPoint(
            x: value.location.x,
            y: value.location.y
        )

        // Calculate selection rectangle
        let origin = CGPoint(
            x: min(adjustedStartLocation.x, adjustedLocation.x),
            y: min(adjustedStartLocation.y, adjustedLocation.y)
        )
        let size = CGSize(
            width: abs(adjustedLocation.x - adjustedStartLocation.x),
            height: abs(adjustedLocation.y - adjustedStartLocation.y)
        )

        state.selectedRect = CGRect(origin: origin, size: size).integral
        state.isTipVisible = false
        state.crosshair.location = adjustedLocation
    }

    /// Handle drag gesture end
    private func handleDragEnd(_ value: DragGesture.Value? = nil) {
        // Cancel any pending preview screenshot (might be redundant here but safe)
        Screenshot.shared.cancelPreviewScreenshotTimer()

        state.isTipVisible = false

        let selectedRect = state.selectedRect
        NSLog("Drag ended, selected rect: \(selectedRect)")

        // Check if selection meets minimum size requirements
        if selectedRect.width > 10, selectedRect.height > 10 {
            // Call the centralized screenshot method
            Screenshot.shared.performScreenshot(screen: state.screen, rect: selectedRect)
        } else {
            NSLog("Screenshot cancelled - Selection too small (minimum: 10x10)")
            // Cancel the screenshot process directly
            Screenshot.shared.finishCapture(nil)
        }
    }
}

// MARK: - ScreenshotOverlayHostingView

/// Ensures the cursor updates to a crosshair while hovering over the screenshot overlay.
final class ScreenshotOverlayHostingView<Content: View>: NSHostingView<Content> {
    // MARK: Internal

    var onMouseMoved: (() -> ())?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func updateTrackingAreas() {
        if let mouseTrackingArea { removeTrackingArea(mouseTrackingArea) }
        super.updateTrackingAreas()
        let area = NSTrackingArea(
            rect: .zero,
            options: [.activeAlways, .mouseMoved, .inVisibleRect, .enabledDuringMouseDrag],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        mouseTrackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        onMouseMoved?()
        super.mouseMoved(with: event)
    }

    /// Registers a crosshair cursor for the entire overlay area.
    override func resetCursorRects() {
        discardCursorRects()
        addCursorRect(bounds, cursor: .crosshair)
    }

    // MARK: Private

    private var mouseTrackingArea: NSTrackingArea?
}

// MARK: - ScreenshotCrosshair

/// Pointer position on one overlay, kept apart from `ScreenshotState` so mouse moves only
/// redraw the crosshair, not the whole overlay.
final class ScreenshotCrosshair: ObservableObject {
    /// In the overlay's coordinates (top-left origin); nil hides the crosshair.
    @Published var location: CGPoint?
}

// MARK: - ScreenshotCrosshairView

/// The system crosshair cursor image, drawn at the pointer while the real pointer is hidden
/// (see `ScreenshotCursor`), so it never flickers back to the arrow.
struct ScreenshotCrosshairView: View {
    @ObservedObject var crosshair: ScreenshotCrosshair

    var body: some View {
        Canvas { context, _ in
            guard let point = crosshair.location else { return }
            let cursor = NSCursor.crosshair
            let origin = CGPoint(x: point.x - cursor.hotSpot.x, y: point.y - cursor.hotSpot.y)
            context.draw(Image(nsImage: cursor.image), at: origin, anchor: .topLeading)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Screenshot accent colour

extension Defaults.Keys {
    /// Colour of the screenshot selection border, as "#RRGGBB". White reads on dark screens and the
    /// grey selection fill covers light ones.
    static let screenshotAccentColor = Key<String>("YMScreenshotAccentColor", default: "#FFFFFF")
}

extension NSColor {
    convenience init?(screenshotHex hex: String) {
        var text = hex.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        self.init(
            srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: 1
        )
    }

    var screenshotHex: String {
        let color = usingColorSpace(.sRGB) ?? self
        let r = Int((color.redComponent * 255).rounded())
        let g = Int((color.greenComponent * 255).rounded())
        let b = Int((color.blueComponent * 255).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}
