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

    /// A small page enlarged for detection: the detectors' pixel thresholds (an outline's width, the
    /// least line height) are tuned on pages about 2000 px tall, and a data-saver page (700 px wide)
    /// reads a letter's stroke as a gutter. The regions are in unit coordinates, so they fit the
    /// original page as they are.
    static func detectionImage(_ image: CGImage) -> CGImage {
        // Only a whole page: a small crop (a strip, one balloon) does not gain from it.
        let long = CGFloat(max(image.width, image.height)), short = CGFloat(min(image.width, image.height))
        guard long >= 600, long < 1_600, short >= 500 else { return image }
        let scale = min(3, 1_900 / long)
        let width = Int((CGFloat(image.width) * scale).rounded()),
            height = Int((CGFloat(image.height) * scale).rounded())
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return image }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? image
    }

    func regions(in image: CGImage, models: Models) throws -> [MangaTextRegion] {
        let image = Self.detectionImage(image)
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
        // No blocks (lettering small for the page): the lines, grouped into texts, stand in for them, so
        // joined balloons still split (single lines would split a balloon between its own lines).
        let texts = groups(of: lines).map { $0.reduce(CGRect.null) { $0.union($1) } }
        let bubbles = try MangaBubbleDetector().bubbles(
            in: image, model: models.bubbles, lines: texts, splitConnected: !texts.isEmpty, pageLines: lines
        )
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
        // One line scan for the page, shared by the bubbles and the captions outside them.
        let scanned = (try? textLines(in: image)) ?? []
        let bubbles = try MangaBubbleDetector().bubbles(
            in: image, model: model, lines: blocks, splitConnected: true, pageLines: scanned
        )
        let canvas = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        // Two caption boxes side by side (overlapping like steps) can come back as one block.
        var pageLines: [CGRect]?
        let candidates = blocks.flatMap { block -> [CGRect] in
            let inBubble = coversBubble(normalized(block, in: canvas), bubbles: bubbles)
            guard !inBubble, block.width > block.height * 0.6,
                  block.width * block.height > canvas.width * canvas.height * 0.01 else { return [block] }
            if pageLines == nil { pageLines = scanned.filter { $0.height >= 8 } }
            let captions = CaptionSplitter.split(block, lines: pageLines ?? [], in: image)
            return captions.count > 1 ? captions : splitColumns(block, lines: pageLines ?? [])
        }
        // One block inside another would read the same words twice (the block detector can return
        // both): keep the tighter one when the wider adds nothing but art beside a narrow box, the
        // wider one when it holds more of the text.
        let size = { (rect: CGRect) in rect.isNull ? 0 : rect.width * rect.height }
        func addsText(_ outer: CGRect, to inner: CGRect) -> Bool {
            let grown = inner.insetBy(dx: -inner.height * 0.1, dy: -inner.height * 0.1)
            return scanned.contains {
                outer.contains(CGPoint(x: $0.midX, y: $0.midY)) && !grown.contains(CGPoint(x: $0.midX, y: $0.midY))
            }
        }
        let kept = candidates.filter { block in
            !candidates.contains { other in
                guard other != block else { return false }
                if size(other) < size(block), size(other.intersection(block)) >= size(other) * 0.85 {
                    return !addsText(block, to: other)
                }
                if size(other) > size(block), size(other.intersection(block)) >= size(block) * 0.85 {
                    return addsText(other, to: block)
                }
                return false
            }
        }
        let outside = kept.compactMap { block -> MangaTextRegion? in
            let area = normalized(block, in: canvas)
            guard !coversBubble(area, bubbles: bubbles) else { return nil }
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
        // Lines of text the block detector missed (a caption outlined in white on screentone): two or
        // more lines in a group that no balloon or caption takes in are read as a caption of their own.
        // Such a "balloon" inside a caption the page keeps reads only a piece of the caption's words.
        let balloons = bubbles.filter { bubble in
            let letters = bubble.masks.reduce(CGFloat.zero) { $0 + size($1) }
            return !outside.contains { caption in
                let inside = bubble.masks.reduce(CGFloat.zero) { $0 + size($1.intersection(caption.textArea)) }
                return letters > 0 && inside >= letters * 0.8 && inside < size(caption.textArea) * 0.2
            }
        }
        let taken = (balloons + outside).flatMap { $0.masks + [$0.textArea] }
        let missed = scanned.filter { line in
            line.height >= 8 && !taken.contains { $0.intersects(normalized(line, in: canvas)) }
        }
        let recovered = groups(of: missed).filter { $0.count >= 2 }
            .compactMap { region(for: $0, in: image, canvas: canvas) }
        return balloons + (outside + recovered).sorted { $0.textArea.midY < $1.textArea.midY }
    }

    /// One block over the text of two or more balloons (or boxes) offset side by side or staggered,
    /// outside any detected bubble: the block of each text column, or the block itself.
    private func splitColumns(_ block: CGRect, lines pageLines: [CGRect]) -> [CGRect] {
        let size = { (rect: CGRect) in rect.isNull ? 0 : rect.width * rect.height }
        let lines = pageLines.filter { size($0.intersection(block)) >= size($0) * 0.6 }
        guard lines.count >= 2 else { return [block] }
        let all = lines.map(\.height).sorted()
        let rows = lines.filter { $0.height <= all[all.count / 2] * 1.6 }
        let seeds = rows.count >= 2 ? MangaBubbleDetector.lineSeeds(rows) : []
        guard seeds.count >= 2 else { return [block] }
        return seeds.map { group in
            let pad = (group.map(\.height).min() ?? 0) * 0.3
            return group.reduce(CGRect.null) { $0.union($1) }.insetBy(dx: -pad, dy: -pad).intersection(block)
        }
    }

    /// A block mostly on a bubble's lettering is that bubble's text; so is one wrapping the whole
    /// lettering of a bubble (a whole-page scan can add a block around two neighbouring balloons).
    private func coversBubble(_ area: CGRect, bubbles: [MangaTextRegion]) -> Bool {
        let size = { (rect: CGRect) in rect.isNull ? 0 : rect.width * rect.height }
        let inside = bubbles.map { bubble in bubble.masks.reduce(CGFloat.zero) { $0 + size($1.intersection(area)) } }
        if inside.reduce(0, +) >= size(area) * 0.4 || inside.contains(where: { $0 >= size(area) * 0.4 }) { return true }
        // A block taking in whole balloons' lettering is theirs: a whole-page scan's block round two or more
        // balloons. Round one, only if its lettering is a good part of the block: a letter or two that a
        // piece of white panel ground read as a balloon round does not make a caption beside it that
        // balloon's text.
        let wrapped = zip(bubbles, inside).filter { bubble, lettering in
            lettering >= bubble.masks.reduce(CGFloat.zero) { $0 + size($1) } * 0.6
        }
        return wrapped.count >= 2 || wrapped.contains { $0.1 >= size(area) * 0.2 }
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

// MARK: - CaptionSplitter

/// Two caption boxes that touch or overlap like steps: each one's text is centred in its own box,
/// and the line detector joins the rows they share into one long line ("ACCORDING TO THE COMING
/// OVER TO"). The rows that belong to one caption only show where the border runs; each joined row
/// is cut at its word gap nearest that border. Anything less clear-cut keeps the block whole.
enum CaptionSplitter {
    // MARK: Internal

    static func split(_ block: CGRect, lines pageLines: [CGRect], in image: CGImage) -> [CGRect] {
        guard let pieces = pieces(block, lines: pageLines, in: image) else { return [block] }
        let canvas = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        return pieces.map { $0.reduce(CGRect.null) { $0.union($1) }.integral.intersection(canvas) }
    }

    /// The line pieces of each of the two captions, or nil when the block is not two captions.
    static func pieces(_ block: CGRect, lines pageLines: [CGRect], in image: CGImage) -> [[CGRect]]? {
        let grown = block.insetBy(dx: -block.height * 0.1, dy: -block.height * 0.1)
        let lines = pageLines.filter { grown.contains(CGPoint(x: $0.midX, y: $0.midY)) }
        guard lines.count >= 4, let widest = lines.map(\.width).max() else { return nil }
        let joined = lines.filter { $0.width >= widest * 0.8 }
        let single = lines.filter { $0.width < widest * 0.8 }
        guard !joined.isEmpty, single.count >= 2 else { return nil }
        let span = joined.reduce(CGRect.null) { $0.union($1) }
        let left = single.filter { $0.midX < span.midX }, right = single.filter { $0.midX >= span.midX }
        guard let leftEdge = left.map(\.maxX).max(), let rightEdge = right.map(\.minX).min(),
              leftEdge - rightEdge <= span.width * 0.15 else { return nil }
        let border = (leftEdge + rightEdge) / 2
        var leftParts = left, rightParts = right
        for line in joined {
            let gap = inkGaps(in: line, image: image)
                .filter { $0.upperBound - $0.lowerBound >= line.height * 0.25 &&
                    abs(($0.lowerBound + $0.upperBound) / 2 - border) <= span.width * 0.2
                }
                .min {
                    abs(($0.lowerBound + $0.upperBound) / 2 - border) <
                        abs(($1.lowerBound + $1.upperBound) / 2 - border)
                }
            guard let gap else { return nil }
            leftParts.append(CGRect(x: line.minX, y: line.minY, width: gap.lowerBound - line.minX, height: line.height))
            rightParts.append(CGRect(
                x: gap.upperBound,
                y: line.minY,
                width: line.maxX - gap.upperBound,
                height: line.height
            ))
        }
        // Two captions' text barely overlaps; halves that do were not two captions.
        let halves = [leftParts, rightParts].map { $0.reduce(CGRect.null) { $0.union($1) } }
        let overlap = halves[0].intersection(halves[1])
        let smaller = min(halves[0].width * halves[0].height, halves[1].width * halves[1].height)
        guard overlap.isNull || overlap.width * overlap.height <= smaller * 0.1 else { return nil }
        // Each caption's lines stand in one column (centred, or flush left or right); text stepping
        // across in a diagonal is one jagged balloon's ("EVERY-THING ELSE / IS NOTHING / LIKE YOU!").
        func column(_ parts: [CGRect]) -> Bool {
            guard parts.count >= 2, let widest = parts.map(\.width).max() else { return true }
            let spread = { (values: [CGFloat]) in (values.max() ?? 0) - (values.min() ?? 0) }
            return min(spread(parts.map(\.minX)), spread(parts.map(\.midX)), spread(parts.map(\.maxX))) <= widest * 0.35
        }
        guard column(leftParts), column(rightParts) else { return nil }
        return [leftParts, rightParts]
    }

    // MARK: Private

    /// Runs of ink-free columns inside a line box (x ranges in image pixels).
    private static func inkGaps(in line: CGRect, image: CGImage) -> [ClosedRange<CGFloat>] {
        let box = line.integral.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard box.width >= 2, box.height >= 1, let crop = image.cropping(to: box) else { return [] }
        let width = Int(box.width), height = Int(box.height)
        var pixels = [UInt8](repeating: 255, count: width * height)
        guard let context = CGContext(
            data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return [] }
        context.draw(crop, in: CGRect(x: 0, y: 0, width: width, height: height))
        var gaps: [ClosedRange<CGFloat>] = []
        var start: Int?
        for x in 0 ... width {
            let ink = x < width && (0 ..< height).contains { pixels[$0 * width + x] < 110 }
            if !ink, x < width {
                if start == nil { start = x }
            } else if let first = start {
                if first > 0, x < width { gaps.append(box.minX + CGFloat(first) ... box.minX + CGFloat(x)) }
                start = nil
            }
        }
        return gaps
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
