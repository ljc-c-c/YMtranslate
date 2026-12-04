//
//  Screenshot.swift
//  Easydict
//
//  Created by tisfeng on 2025/3/12.
//  Copyright © 2025 izual. All rights reserved.
//

import AppKit
import Defaults
import Foundation
import SwiftUI

// MARK: - Screenshot

@objc
class Screenshot: NSObject {
    // MARK: Public

    @objc public static let shared = Screenshot()

    @objc public private(set) var isTakingScreenshot = false

    @objc
    public func startCapture(completion: @escaping (NSImage?) -> ()) {
        if isTakingScreenshot {
            completion(nil)
            return
        }

        let hasScreenCapturePermission = CGPreflightScreenCaptureAccess()
        if !hasScreenCapturePermission {
            if !hasRequestedPermission {
                hasRequestedPermission = true
                /**
                 This method will prompt to get screen capture access if not already granted only once.

                 If you trigger the prompt and the user `denies` it, you cannot bring up the prompt again - the user must manually enable it in System Preferences.
                 */
                CGRequestScreenCaptureAccess()
            } else {
                showScreenCapturePermissionAlert()
            }
            completion(nil)
            return
        }

        isTakingScreenshot = true
        captureSessionID = UUID()
        pushCrosshairCursor()
        setupEventMonitor()
        showOverlayWindow(completion: completion)
    }

    // MARK: Internal

    var overlayWindows: [NSScreen: NSWindow] = [:]
    var overlayViewStates: [NSScreen: ScreenshotState] = [:]

    var eventMonitor: Any?
    let keyboardEventTap = ScreenshotKeyboardEventTap()
    var isKeyboardAvailable = true
    private(set) var captureSessionID: UUID?

    /// Work item for the delayed screenshot capture after pressing 'D' for preview.
    var previewScreenshotWorkItem: DispatchWorkItem?

    /// Finish screenshot capture and call the completion handler
    @objc
    func finishCapture(_ image: NSImage?) {
        guard isTakingScreenshot else { return }
        cancelPreviewScreenshotTimer()
        captureSessionID = nil
        isTakingScreenshot = false

        let completion = captureCompletionHandler
        captureCompletionHandler = nil
        hideAllOverlayWindows()
        popCrosshairCursor()
        removeEventMonitor()
        overlayViewStates.removeAll()

        if Defaults[.localAutoSave], let image {
            image.write(to: AppPathManager.current.snipImageFileURL, using: .png)
        }

        // Result windows may activate the app; no old capture cleanup runs after them.
        completion?(image)
    }

    /// Cancels the scheduled preview screenshot task, if any.
    func cancelPreviewScreenshotTimer() {
        previewScreenshotWorkItem?.cancel()
        previewScreenshotWorkItem = nil
    }

    /// Crops the picture under the selection without repainting the overlay first.
    func performScreenshot(screen: NSScreen, rect: CGRect) {
        guard let state = overlayViewStates[screen],
              let image = screen.cropScreenshot(state.displayImage, to: rect) else {
            finishCapture(nil)
            return
        }
        lastScreenshotRect = rect
        lastScreen = screen
        finishCapture(image)
    }

    /// Moves the drawn crosshair to the screen under the pointer and hides it on the others.
    func updateCrosshairs() {
        let location = NSEvent.mouseLocation
        for state in overlayViewStates.values {
            state.updateCrosshair(mouseLocation: location)
        }
    }

    // MARK: Private

    /// The completion handler passed from startCapture.
    private var captureCompletionHandler: ((NSImage?) -> ())?

    /// Tracks whether the crosshair cursor is currently pushed onto the cursor stack.
    private var hasPushedCrosshairCursor = false

    /// Applies the crosshair cursor immediately.
    private func updateCrosshairCursor() {
        NSCursor.crosshair.set()
    }

    private func pushCrosshairCursor() {
        guard !hasPushedCrosshairCursor else { return }
        ScreenshotCursor.hideSystemCursor()
        NSCursor.crosshair.push()
        updateCrosshairCursor()
        hasPushedCrosshairCursor = true
    }

    /// Pops the crosshair cursor from the cursor stack after capture finishes.
    private func popCrosshairCursor() {
        guard hasPushedCrosshairCursor else { return }
        NSCursor.pop()
        ScreenshotCursor.showSystemCursor()
        hasPushedCrosshairCursor = false
    }

    private func showOverlayWindow(completion: @escaping (NSImage?) -> ()) {
        // Store the completion handler
        captureCompletionHandler = completion

        overlayViewStates.removeAll()
        hideAllOverlayWindows()

        let displays = NSScreen.screens.compactMap { screen in
            screen.captureDisplayImage().map { (screen, $0) }
        }
        guard !displays.isEmpty else {
            finishCapture(nil)
            return
        }
        for (screen, image) in displays {
            createOverlayWindow(for: screen, displayImage: image)
        }
        updateCrosshairs()
    }

    private func createOverlayWindow(for screen: NSScreen, displayImage: CGImage) {
        let window = ScreenshotOverlayWindow(
            contentRect: screen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        window.level = .screenSaver
        window.acceptsMouseMovedEvents = true
        window.backgroundColor = .clear
        window.isOpaque = false
        // Keep the full-screen snapshot stationary when the panel appears or disappears.
        window.animationBehavior = .none
        window.hidesOnDeactivate = false
        window.becomesKeyOnlyIfNeeded = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let state = ScreenshotState(screen: screen, displayImage: displayImage)
        state.isKeyboardAvailable = isKeyboardAvailable
        let contentView = ScreenshotOverlayView(state: state)
        let hostingView = ScreenshotOverlayHostingView(rootView: contentView)
        hostingView.onMouseMoved = { [weak self, weak state] in
            state?.handleMouseMoved()
            self?.updateCrosshairs()
        }
        window.contentView = hostingView
        if let contentView = window.contentView {
            window.invalidateCursorRects(for: contentView)
        }

        overlayWindows[screen] = window
        overlayViewStates[screen] = state
        window.orderFrontRegardless()
    }

    private func hideAllOverlayWindows() {
        for (_, window) in overlayWindows {
            window.orderOut(nil)
        }
        overlayWindows.removeAll()
    }
}

// MARK: - ScreenshotCursor

/// Hides the real pointer during a capture; the overlay draws the system crosshair image instead.
///
/// The overlay panel never activates the app (so the frontmost app keeps focus). A background app's
/// cursor changes are overridden by the frontmost app on every mouse move, so setting the crosshair
/// cursor flickers between it and the arrow. Hiding the pointer (allowed for a background app via the
/// window server property `SetsCursorInBackground`) and drawing the crosshair avoids that.
enum ScreenshotCursor {
    // MARK: Internal

    static func hideSystemCursor() {
        guard !isHidden else { return }
        setsCursorInBackground(true)
        isHidden = CGDisplayHideCursor(CGMainDisplayID()) == .success
    }

    static func showSystemCursor() {
        if isHidden {
            CGDisplayShowCursor(CGMainDisplayID())
            isHidden = false
        }
        setsCursorInBackground(false)
    }

    // MARK: Private

    private typealias DefaultConnection = @convention(c) () -> Int32
    private typealias SetConnectionProperty = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32

    private static var isHidden = false

    private static let defaultConnection: DefaultConnection? = symbol("_CGSDefaultConnection")
    private static let setConnectionProperty: SetConnectionProperty? = symbol("CGSSetConnectionProperty")

    private static func setsCursorInBackground(_ enabled: Bool) {
        guard let setConnectionProperty, let defaultConnection else { return }
        let connection = defaultConnection()
        let value = (enabled ? kCFBooleanTrue : kCFBooleanFalse) as CFTypeRef
        _ = setConnectionProperty(connection, connection, "SetsCursorInBackground" as CFString, value)
    }

    private static func symbol<T>(_ name: String) -> T? {
        guard let pointer = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) else { return nil }
        return unsafeBitCast(pointer, to: T.self)
    }
}

// MARK: - ScreenshotOverlayWindow

/// Receives screenshot mouse input while preserving the frontmost application.
final class ScreenshotOverlayWindow: NSPanel {
    override var canBecomeKey: Bool {
        false
    }

    override var canBecomeMain: Bool {
        false
    }
}
