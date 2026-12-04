//
//  NSScreen+Extention.swift
//  Easydict
//
//  Created by tisfeng on 2025/3/20.
//  Copyright © 2025 izual. All rights reserved.
//

import AppKit

extension NSScreen {
    /// Captures the display before any screenshot overlays are shown.
    func captureDisplayImage() -> CGImage? {
        let screenNumber = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        guard let displayID = screenNumber?.uint32Value else {
            NSLog("Failed to get display ID for screen")
            return nil
        }

        return CGDisplayCreateImage(displayID)
    }

    /// Crops the displayed snapshot using coordinates measured from its top-left corner.
    func cropScreenshot(_ displayImage: CGImage, to rect: CGRect) -> NSImage? {
        let cropRect = rect.intersection(bounds)
        guard !cropRect.isEmpty else { return nil }
        let horizontalScale = CGFloat(displayImage.width) / bounds.width
        let verticalScale = CGFloat(displayImage.height) / bounds.height
        let scaledCropRect = CGRect(
            x: cropRect.minX * horizontalScale,
            y: cropRect.minY * verticalScale,
            width: cropRect.width * horizontalScale,
            height: cropRect.height * verticalScale
        ).integral
        guard let croppedImage = displayImage.cropping(to: scaledCropRect) else { return nil }
        if croppedImage.width == displayImage.width, croppedImage.height == displayImage.height {
            return NSImage(cgImage: displayImage, size: .zero)
        }
        // A cropped CGImage still references the full-resolution display snapshot.
        let selection = croppedImage.copyScreenshotPixels() ?? croppedImage
        return NSImage(cgImage: selection, size: .zero)
    }

    var bounds: CGRect {
        CGRect(origin: .zero, size: frame.size)
    }

    /// Adjust last screenshot rect to fit within the current screen bounds
    /// - Parameters: lastRect Last screenshot rect, `top-left` origin
    /// - Parameters: currentScreenFrame: Screen where the current screenshot is being taken, `bottom-left` origin
    /// - Returns: Adjusted rect that fits within the current screen, `top-left` origin
    /// - Note: If `currentScreen` contains `lastRect`, the adjusted rect will be the same as lastRect.
    ///        Otherwise, if `lastRect` size is larger than `currentScreen`, the adjusted rect will be scaled down to fit within the screen.
    ///        Else, the adjusted rect location to fit within the screen.
    func adjustedScreenshotRect(_ lastRect: CGRect) -> CGRect {
        NSLog("Adjusting last screenshot rect: \(lastRect)")

        let screenFrame = frame
        NSLog("Current screen frame: \(screenFrame)")

        if lastRect.isEmpty {
            NSLog("Last rect is empty, cannot adjust")
            return .zero
        }

        // Convert lastRect from top-left to bottom-left origin for comparison with screen frames
        let lastRectScreenCoordinate = CGRect(
            x: lastRect.origin.x,
            y: screenFrame.height - lastRect.origin.y - lastRect.height,
            width: lastRect.width,
            height: lastRect.height
        )

        // Check if the last rect is completely within current screen's bounds
        let currentScreenBounds = CGRect(origin: .zero, size: screenFrame.size)
        if currentScreenBounds.contains(lastRectScreenCoordinate) {
            NSLog("Last rect is within the current screen")
            return lastRect
        }

        // If lastRect size is larger than current screen, scale down to fit within the screen
        if lastRect.width > screenFrame.width || lastRect.height > screenFrame.height {
            NSLog("Last rect is larger than current screen, scaling down")

            let widthRatio = screenFrame.width / lastRect.width
            let heightRatio = screenFrame.height / lastRect.height
            let scale = min(widthRatio, heightRatio) * 0.9 // Use 90% of screen to leave margin

            let newSize = CGSize(
                width: lastRect.width * scale,
                height: lastRect.height * scale
            )

            // Center in current screen (in top-left coordinates)
            let newX = (screenFrame.width - newSize.width) / 2
            let newY = (screenFrame.height - newSize.height) / 2

            return CGRect(
                x: newX,
                y: newY,
                width: newSize.width,
                height: newSize.height
            )
        }

        // Adjust position to fit within screen
        NSLog("Adjusting last rect position to fit within screen")
        var adjustedRect = lastRect

        // Adjust X position
        if adjustedRect.minX < 0 {
            adjustedRect.origin.x = 0
        } else if adjustedRect.maxX > screenFrame.width {
            adjustedRect.origin.x = screenFrame.width - adjustedRect.width
        }

        // Adjust Y position
        if adjustedRect.minY < 0 {
            adjustedRect.origin.y = 0
        } else if adjustedRect.maxY > screenFrame.height {
            adjustedRect.origin.y = screenFrame.height - adjustedRect.height
        }

        NSLog("Adjusted rect (top-left): \(adjustedRect)")
        return adjustedRect.integral
    }

    /// Get the current mouse screen
    class func currentMouseScreen() -> NSScreen? {
        screens.first { $0.frame.contains(NSEvent.mouseLocation) }
    }
}

extension CGImage {
    fileprivate func copyScreenshotPixels() -> CGImage? {
        let space = colorSpace ?? CGColorSpaceCreateDeviceRGB()
        let nativeContext = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: bitsPerComponent,
            bytesPerRow: 0, space: space, bitmapInfo: bitmapInfo.rawValue
        )
        let fallbackSpace = space.model == .rgb ? space : CGColorSpaceCreateDeviceRGB()
        guard let context = nativeContext ?? CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: 0, space: fallbackSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        context.setBlendMode(.copy)
        context.interpolationQuality = .none
        context.draw(self, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }
}

extension NSScreen {
    /// Device description string
    var deviceDescriptionString: String {
        // Sort keys to ensure consistent order
        let sortedKeys = deviceDescription.keys.sorted { $0.rawValue < $1.rawValue }

        var description = ""
        for key in sortedKeys {
            if let value = deviceDescription[key] {
                description += "\(key.rawValue): \(value)\n"
            }
        }
        return "{\n\(description)}"
    }

    func isSameScreen(_ other: NSScreen?) -> Bool {
        deviceDescriptionString == other?.deviceDescriptionString
    }
}
