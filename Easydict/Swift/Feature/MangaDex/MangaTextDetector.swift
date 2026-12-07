//
//  Copyright © 2026 izual. All rights reserved.
//

import CoreGraphics
import Foundation
import Vision

// MARK: - MangaTextRegion

struct MangaTextRegion {
    enum Kind {
        case bubble, narration, heading
    }

    let crop: CGImage
    let fallbackCrop: CGImage?
    let textArea: CGRect
    let masks: [CGRect]
    let kind: Kind
    var usesPaperOverlay = false
    var limitsPaperToMasks = false

    var selectionArea: CGRect {
        masks.reduce(textArea) { $0.union($1) }
    }
}

// MARK: - MangaTextDetector

/// Locates lettering using geometry only. Transcription is done by the selected OCR on each crop.
struct MangaTextDetector {
    // MARK: Internal

    /// Share the loaded models across concurrent scans while the reader session is open.
    final class Models {
        // MARK: Internal

        func resolve() throws -> (comic: ComicTextDetector?, bubbles: BubblePop?) {
            try lock.withLock {
                try Task.checkCancellation()
                if let loaded { return loaded }
                let models = (comic: ComicTextDetector.loadBundled(), bubbles: BubblePop.loadBundled())
                loaded = models
                return models
            }
        }

        // MARK: Private

        private let lock = NSLock()
        private var loaded: (comic: ComicTextDetector?, bubbles: BubblePop?)?
    }

    func regions(in image: CGImage, models: Models) throws -> [MangaTextRegion] {
        let models = try models.resolve()
        try Task.checkCancellation()
        if let detector = models.comic {
            let blocks = try? detector.blocks(in: image)
            try Task.checkCancellation()
            if let blocks, !blocks.isEmpty {
                return try comicRegions(in: image, blocks: blocks, model: models.bubbles)
            }
        }
        let lines = try pageTextLines(in: image)
        let bubbles = try MangaBubbleDetector().bubbles(in: image, model: models.bubbles, lines: lines)
        let canvas = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let outsideBubbles = lines.filter { line in
            let area = normalized(line, in: canvas)
            return !bubbles.contains { bubble in
                bubble.masks.contains { $0.intersects(area) }
            }
        }
        return bubbles + groups(of: outsideBubbles).compactMap { region(for: $0, in: image, canvas: canvas) }
    }

    func preparedOCRImage(_ image: CGImage, scale preferredScale: CGFloat? = nil) -> CGImage {
        // Vision can miss both lines of a low-resolution bubble when the glyphs are only a few pixels high.
        let scale = preferredScale ?? max(1, min(4, 320 / CGFloat(max(image.width, image.height))))
        let width = Int((CGFloat(image.width) * scale).rounded())
        let height = Int((CGFloat(image.height) * scale).rounded())
        guard let context = CGContext(
            data: nil, width: width + padding * 2, height: height + padding * 2, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return image }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: padding, y: padding, width: width, height: height))
        return context.makeImage() ?? image
    }

    func textLines(in image: CGImage) throws -> [CGRect] {
        let request = VNDetectTextRectanglesRequest()
        request.reportCharacterBoxes = false
        try VNImageRequestHandler(cgImage: image).perform([request])
        let width = CGFloat(image.width), height = CGFloat(image.height)
        return (request.results ?? []).map { observation in
            let box = observation.boundingBox
            return CGRect(
                x: box.minX * width, y: (1 - box.maxY) * height,
                width: box.width * width, height: box.height * height
            )
        }.filter { $0.width >= 4 && $0.height >= 4 }
    }

    // MARK: Private

    private let padding = 12

    private func comicRegions(in image: CGImage, blocks: [CGRect], model: BubblePop?) throws -> [MangaTextRegion] {
        let bubbles = try MangaBubbleDetector().bubbles(in: image, model: model, lines: blocks, splitConnected: true)
        let canvas = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let outside = blocks.compactMap { block -> MangaTextRegion? in
            let area = normalized(block, in: canvas)
            let isInBubble = bubbles.contains { bubble in
                let representedArea = bubble.masks.reduce(CGFloat.zero) { overlap, mask in
                    let intersection = mask.intersection(area)
                    return overlap + intersection.width * intersection.height
                }
                return representedArea >= area.width * area.height * 0.4
            }
            guard !isInBubble else { return nil }
            // The predicted block can clip ascenders at the first line or ruby beside a column.
            let margin = min(block.width, block.height) * 0.13
            let bounds = block.insetBy(dx: -margin, dy: -margin).integral.intersection(canvas)
            guard let raw = image.cropping(to: bounds) else { return nil }
            let clean = MangaLettering().isolateInk(in: raw, lineHeight: min(block.width, block.height) * 0.25)
            let layout = normalized(bounds, in: canvas)
            return MangaTextRegion(
                crop: preparedOCRImage(raw), fallbackCrop: clean.map { preparedOCRImage($0) },
                textArea: layout, masks: [layout], kind: area.midY > 0.93 ? .heading : .narration
            )
        }
        return bubbles + outside.sorted { $0.textArea.midY < $1.textArea.midY }
    }

    private func pageTextLines(in image: CGImage) throws -> [CGRect] {
        let lines = try textLines(in: image)
        let width = CGFloat(image.width), height = CGFloat(image.height)
        guard !lines.contains(where: { $0.midY > height * 0.93 && $0.width > width * 0.075 }) else { return lines }

        // An isolated, magnified margin keeps small chapter labels visible to the line detector.
        let footer = CGRect(x: 0, y: floor(height * 0.91), width: width, height: ceil(height * 0.09))
        guard let crop = image.cropping(to: footer) else { return lines }
        let enlarged = preparedOCRImage(crop, scale: 2)
        guard enlarged.width > crop.width else { return lines }
        let footerLines = try textLines(in: enlarged).map { line in
            CGRect(
                x: (line.minX - CGFloat(padding)) / 2, y: (line.minY - CGFloat(padding)) / 2 + footer.minY,
                width: line.width / 2, height: line.height / 2
            )
        }.filter { line in
            line.midY > height * 0.93 && line.width > width * 0.075 &&
                !lines.contains { $0.intersects(line) }
        }
        return lines + footerLines
    }

    private func groups(of lines: [CGRect]) -> [[CGRect]] {
        var groups: [[CGRect]] = []
        for line in lines.sorted(by: { $0.minY < $1.minY }) {
            let index = groups.lastIndex { group in
                guard let previous = group.last else { return false }
                let overlap = min(previous.maxX, line.maxX) - max(previous.minX, line.minX)
                let gap = line.minY - previous.maxY
                let scale = max(previous.height, line.height)
                return overlap >= min(previous.width, line.width) * 0.4 &&
                    min(previous.height, line.height) >= scale * 0.35 && gap <= scale * 1.35
            }
            if let index {
                groups[index].append(line)
            } else {
                groups.append([line])
            }
        }
        return groups
    }

    private func region(for lines: [CGRect], in image: CGImage, canvas: CGRect) -> MangaTextRegion? {
        let bounds = lines.reduce(CGRect.null) { $0.union($1) }
        let lineHeight = lines.map(\.height).max() ?? 0
        let isHeading = lines.count == 1
        if isHeading {
            guard bounds.width >= max(canvas.width * 0.075, bounds.height * 5),
                  bounds.height >= canvas.height * 0.009 else { return nil }
        } else {
            guard bounds.height <= canvas.height * 0.45, bounds.width >= lineHeight * 2 else { return nil }
        }
        let area = bounds.insetBy(
            dx: -lineHeight * 0.24, dy: -lineHeight * (isHeading ? 0.22 : 0.9)
        ).integral.intersection(canvas)
        guard let raw = image.cropping(to: area) else { return nil }
        let normalizedArea = normalized(area, in: canvas)
        let clean = isHeading ? nil : MangaLettering().isolateInk(in: raw, lineHeight: lineHeight)
        return MangaTextRegion(
            crop: preparedOCRImage(clean ?? raw),
            fallbackCrop: clean == nil ? nil : preparedOCRImage(raw),
            textArea: normalizedArea, masks: [normalizedArea], kind: isHeading ? .heading : .narration
        )
    }

    private func normalized(_ rect: CGRect, in canvas: CGRect) -> CGRect {
        CGRect(
            x: rect.minX / canvas.width, y: rect.minY / canvas.height,
            width: rect.width / canvas.width, height: rect.height / canvas.height
        )
    }
}

// MARK: - MangaLettering

private struct MangaLettering {
    /// Drops connected ink that is too large to be lettering, such as a panel border crossing a caption.
    func isolateInk(in image: CGImage, lineHeight: CGFloat) -> CGImage? {
        let width = image.width, height = image.height
        guard let pixels = try? BubblePop.grayscale(image, width: width, height: height) else { return nil }
        var ink = pixels.map { $0 < 76 }
        var clean = [UInt8](repeating: 255, count: pixels.count)
        var component: [Int] = []
        for start in ink.indices where ink[start] {
            component.removeAll(keepingCapacity: true)
            component.append(start)
            ink[start] = false
            var left = width, right = 0, top = height, bottom = 0
            var index = 0
            while index < component.count {
                let offset = component[index]
                index += 1
                let x = offset % width, y = offset / width
                left = min(left, x)
                right = max(right, x)
                top = min(top, y)
                bottom = max(bottom, y)
                for neighborY in max(0, y - 1) ... min(height - 1, y + 1) {
                    for neighborX in max(0, x - 1) ... min(width - 1, x + 1) {
                        let neighbor = neighborY * width + neighborX
                        guard ink[neighbor] else { continue }
                        ink[neighbor] = false
                        component.append(neighbor)
                    }
                }
            }
            let span = CGFloat(right - left + 1), inkHeight = CGFloat(bottom - top + 1)
            guard inkHeight >= lineHeight * 0.055, inkHeight <= lineHeight * 0.73,
                  span >= 2, span <= lineHeight * 1.13,
                  inkHeight < lineHeight * 0.2 || span >= inkHeight * 0.11,
                  CGFloat(component.count) >= lineHeight * lineHeight * 0.002 else { continue }
            for offset in component { clean[offset] = pixels[offset] }
        }
        guard clean.contains(where: { $0 < 255 }),
              let provider = CGDataProvider(data: Data(clean) as CFData) else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
        )
    }
}
