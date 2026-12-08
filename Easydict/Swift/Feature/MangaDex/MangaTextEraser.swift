//
//  Copyright © 2026 izual. All rights reserved.
//

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// MARK: - MangaErasure

/// What replaces the lettering of a white speech bubble: a patch of the bubble's own paper over the
/// letters only, keeping its outline and tail, plus the bubble's shape for laying out the translation.
struct MangaErasure {
    struct Shape {
        /// The inside of the bubble, normalized to the page image.
        let area: CGRect
        /// Usable span of each band from top to bottom, as fractions of `area.width`.
        let rows: [[Double]]
    }

    /// PNG data URL, transparent except where letters were replaced; nil when nothing needs covering.
    let patch: String?
    /// The patch's place, normalized to the page image.
    let patchArea: CGRect
    let shape: Shape?
}

// MARK: - MangaTextEraser

/// Light, local image processing: flood fills, small dilations and a pyramid fill. No model runs here.
/// Paper replacement uses balloons with a model-detected interior. Heuristic crops still serve OCR.
enum MangaTextEraser {
    // MARK: Internal

    static func erasure(for region: MangaTextRegion, in image: CGImage) -> MangaErasure? {
        guard region.usesPaperOverlay else { return nil }
        let width = CGFloat(image.width), height = CGFloat(image.height)
        let page = CGRect(x: 0, y: 0, width: width, height: height)
        let selection = pixels(region.selectionArea, width: width, height: height)
        let margin = max(selection.width, selection.height) * 0.2 + 4
        let bounds = selection.insetBy(dx: -margin, dy: -margin).integral.intersection(page)
        guard bounds.width >= 8, bounds.height >= 8,
              var canvas = Canvas(image: image, bounds: bounds) else { return nil }
        let seeds = region.masks.map {
            pixels($0, width: width, height: height).offsetBy(dx: -bounds.minX, dy: -bounds.minY)
        }
        guard let bubble = whiteBubble(in: &canvas, seeds: seeds, limitsPaperToSeeds: region.limitsPaperToMasks)
        else { return nil }
        return finish(canvas, bounds: bounds, page: page, fill: bubble.fill, shape: bubble.shape)
    }

    // MARK: Private

    /// RGBA and gray pixels of one crop of the page.
    private struct Canvas {
        // MARK: Lifecycle

        init?(image: CGImage, bounds: CGRect) {
            guard let crop = image.cropping(to: bounds) else { return nil }
            let width = crop.width, height = crop.height
            var rgba = [UInt8](repeating: 255, count: width * height * 4)
            let drawn = rgba.withUnsafeMutableBytes { buffer -> Bool in
                guard let context = CGContext(
                    data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                ) else { return false }
                context.draw(crop, in: CGRect(x: 0, y: 0, width: width, height: height))
                return true
            }
            guard drawn else { return nil }
            var values = [UInt8](repeating: 255, count: width * height)
            for index in 0 ..< width * height {
                let offset = index * 4
                let red = Int(rgba[offset]) * 299
                let green = Int(rgba[offset + 1]) * 587
                let blue = Int(rgba[offset + 2]) * 114
                values[index] = UInt8((red + green + blue) / 1000)
            }
            self.width = width
            self.height = height
            self.rgba = rgba
            self.gray = values
        }

        // MARK: Internal

        let width: Int
        let height: Int
        var rgba: [UInt8]
        let gray: [UInt8]

        func contains(_ x: Int, _ y: Int) -> Bool {
            x >= 0 && y >= 0 && x < width && y < height
        }
    }

    // MARK: White bubbles

    /// The bubble's inside (keeping its outline and tail) and the letters in it.
    private static func whiteBubble(
        in canvas: inout Canvas, seeds: [CGRect], limitsPaperToSeeds: Bool
    )
        -> (fill: [Bool], shape: MangaErasure.Shape?)? {
        let width = canvas.width, height = canvas.height
        var seedPixels: [Int] = []
        for rect in seeds {
            let clipped = rect.integral.intersection(CGRect(x: 0, y: 0, width: width, height: height))
            guard !clipped.isNull else { continue }
            for y in Int(clipped.minY) ..< Int(clipped.maxY) {
                for x in Int(clipped.minX) ..< Int(clipped.maxX) { seedPixels.append(y * width + x) }
            }
        }
        guard seedPixels.count >= 16 else { return nil }
        // The paper is the bright end of the inside; letters are the dark end.
        let paper = percentile(seedPixels.map { canvas.gray[$0] }, 0.9)
        guard paper >= 150 else { return nil }
        let light = canvas.gray.map { Int($0) >= Int(paper) - 45 }

        // Paper reachable from inside the bubble, without crossing its outline.
        var paperArea = [Bool](repeating: false, count: width * height)
        var queue = seedPixels.filter { light[$0] }
        for pixel in queue { paperArea[pixel] = true }
        var head = 0
        var leaks = false
        while head < queue.count {
            let pixel = queue[head]
            head += 1
            let x = pixel % width, y = pixel / width
            if x == 0 || y == 0 || x == width - 1 || y == height - 1 { leaks = true }
            for (nx, ny) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)] where canvas.contains(nx, ny) {
                let next = ny * width + nx
                if light[next], !paperArea[next] {
                    paperArea[next] = true
                    queue.append(next)
                }
            }
        }
        // An open balloon runs into the page: keep to the detected strips.
        var inside = [Bool](repeating: false, count: width * height)
        if leaks || limitsPaperToSeeds {
            for pixel in seedPixels { inside[pixel] = true }
            strayMarks(
                &inside,
                paperArea: paperArea,
                gray: canvas.gray,
                width: width,
                height: height,
                paper: Int(paper),
                lines: seeds
            )
        } else {
            // Everything not reachable from the crop's edge without crossing paper is inside the
            // outline: the paper plus the letters on it. The outline and the tail's line stay outside.
            var outside = [Bool](repeating: false, count: width * height)
            var border: [Int] = []
            for x in 0 ..< width { border += [x, (height - 1) * width + x] }
            for y in 0 ..< height { border += [y * width, y * width + width - 1] }
            border = border.filter { !paperArea[$0] }
            for pixel in border { outside[pixel] = true }
            head = 0
            while head < border.count {
                let pixel = border[head]
                head += 1
                let x = pixel % width, y = pixel / width
                for (nx, ny) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)] where canvas.contains(nx, ny) {
                    let next = ny * width + nx
                    if !paperArea[next], !outside[next] {
                        outside[next] = true
                        border.append(next)
                    }
                }
            }
            inside = outside.map { !$0 }
        }

        // Letters: the dark parts of the inside, widened a little for their soft edges.
        let letters = (0 ..< width * height).map { inside[$0] && Int(canvas.gray[$0]) < Int(paper) - 28 }
        let fill = dilate(letters, width: width, height: height, radius: 2).enumerated()
            .map { $0.element && inside[$0.offset] }
        let source = (0 ..< width * height).map { inside[$0] && !fill[$0] && paperArea[$0] }
        pyramidFill(&canvas.rgba, width: width, height: height, fill: fill, source: source)
        let outline = leaks || limitsPaperToSeeds ? nil : shape(of: inside, width: width, height: height)
        return (fill, outline)
    }

    /// Small marks just beside a line, wholly on paper (the last dot of a "…" the line detector left
    /// out): given to the inside so they are covered too. Anything running on past that reach or
    /// touching anything but the balloon's paper, like the outline, is left alone.
    private static func strayMarks(
        _ inside: inout [Bool], paperArea: [Bool], gray: [UInt8], width: Int, height: Int, paper: Int,
        lines: [CGRect]
    ) {
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        var zone = [Bool](repeating: false, count: width * height)
        for line in lines {
            let reach = line.insetBy(dx: -line.height * 0.6, dy: 0).integral.intersection(bounds)
            guard !reach.isNull else { continue }
            for y in Int(reach.minY) ..< Int(reach.maxY) {
                for x in Int(reach.minX) ..< Int(reach.maxX) { zone[y * width + x] = true }
            }
        }
        let dark = { (pixel: Int) in Int(gray[pixel]) < paper - 28 }
        let cap = max(16, Int(lines.map { $0.height * $0.height * 0.25 }.max() ?? 0))
        var seen = [Bool](repeating: false, count: width * height)
        for start in 0 ..< width * height where zone[start] && !inside[start] && !seen[start] && dark(start) {
            var mark = [start]
            seen[start] = true
            var escapes = false
            var head = 0
            search: while head < mark.count {
                let pixel = mark[head]
                head += 1
                let x = pixel % width, y = pixel / width
                for (nx, ny) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)] {
                    guard nx >= 0, ny >= 0, nx < width, ny < height else { escapes = true; break search }
                    let next = ny * width + nx
                    guard !seen[next] else { continue }
                    // Wholly on the balloon's paper: a fragment of the outline has the page on one side.
                    guard dark(next) else {
                        if !paperArea[next] { escapes = true; break search }
                        continue
                    }
                    if !zone[next], !inside[next] { escapes = true; break search }
                    seen[next] = true
                    mark.append(next)
                }
                if mark.count > cap { escapes = true; break }
            }
            guard !escapes else { continue }
            // A dot is round and well under a letter's height; a sliver of a thin outline is long.
            let xs = mark.map { $0 % width }, ys = mark.map { $0 / width }
            let box = CGRect(
                x: xs.min()!,
                y: ys.min()!,
                width: xs.max()! - xs.min()! + 1,
                height: ys.max()! - ys.min()! + 1
            )
            let lineHeight = lines.filter { line in
                box.minX >= line.minX - line.height && box.maxX <= line.maxX + line.height
                    && box.minY >= line.minY - 2 && box.maxY <= line.maxY + 2
            }.map(\.height).max() ?? 0
            let long = max(box.width, box.height), short = min(box.width, box.height)
            // Specks (screentone, a jagged outline's anti-aliasing) are a pixel or two; a printed dot is not.
            guard lineHeight > 0, long <= lineHeight * 0.4, long <= short * 2, short >= max(3, lineHeight * 0.1)
            else { continue }
            // A printed dot stands alone on clean paper: a ring 2-3 px out is white (or lettering already
            // covered). The tip of an outline or a screentone dot has more strokes or dots beside it.
            let inner = box.insetBy(dx: -1, dy: -1), outer = box.insetBy(dx: -3, dy: -3)
            let clean = (Int(outer.minY) ..< Int(outer.maxY)).allSatisfy { y in
                (Int(outer.minX) ..< Int(outer.maxX)).allSatisfy { x in
                    if inner.contains(CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(y) + 0.5)) { return true }
                    guard x >= 0, y >= 0, x < width, y < height else { return false }
                    return Int(gray[y * width + x]) >= paper - 20 || inside[y * width + x]
                }
            }
            guard clean else { continue }
            for pixel in mark {
                let x = pixel % width, y = pixel / width
                for ny in max(0, y - 3) ... min(height - 1, y + 3) {
                    for nx in max(0, x - 3) ... min(width - 1, x + 3) { inside[ny * width + nx] = true }
                }
            }
        }
    }

    /// Usable width band by band, so the translation follows a round balloon instead of a rectangle.
    private static func shape(of inside: [Bool], width: Int, height: Int) -> MangaErasure.Shape? {
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0 ..< height {
            for x in 0 ..< width where inside[y * width + x] {
                minX = min(minX, x)
                maxX = max(maxX, x)
                minY = min(minY, y)
                maxY = max(maxY, y)
            }
        }
        guard maxX - minX >= 8, maxY - minY >= 8 else { return nil }
        let boxWidth = Double(maxX - minX + 1)
        let centerX = (minX + maxX) / 2
        let bands = 20
        var rows: [[Double]] = []
        for band in 0 ..< bands {
            let top = minY + (maxY - minY + 1) * band / bands
            let bottom = max(top + 1, minY + (maxY - minY + 1) * (band + 1) / bands)
            var left = Double(minX), right = Double(maxX)
            for y in top ..< bottom {
                let row = y * width
                guard inside[row + centerX] else { left = right; break }
                var start = centerX, end = centerX
                while start > minX, inside[row + start - 1] { start -= 1 }
                while end < maxX, inside[row + end + 1] { end += 1 }
                left = max(left, Double(start))
                right = min(right, Double(end))
            }
            // Keep a little paper between the letters and the outline.
            let inset = boxWidth * 0.06
            let span = right - left - inset * 2
            rows.append(span > 0
                ? [(left + inset - Double(minX)) / boxWidth, (right - inset - Double(minX)) / boxWidth]
                : [0.5, 0.5])
        }
        let area = CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
        return MangaErasure.Shape(area: area, rows: rows)
    }

    // MARK: Pixel helpers

    private static func pixels(_ rect: CGRect, width: CGFloat, height: CGFloat) -> CGRect {
        CGRect(x: rect.minX * width, y: rect.minY * height, width: rect.width * width, height: rect.height * height)
    }

    /// Square dilation in two passes.
    private static func dilate(_ mask: [Bool], width: Int, height: Int, radius: Int) -> [Bool] {
        guard radius > 0 else { return mask }
        var horizontal = [Bool](repeating: false, count: mask.count)
        for y in 0 ..< height {
            var last = -Int.max / 2
            let row = y * width
            for x in 0 ..< width {
                if mask[row + x] { last = x }
                if x - last <= radius { horizontal[row + x] = true }
            }
            last = Int.max / 2
            for x in stride(from: width - 1, through: 0, by: -1) {
                if mask[row + x] { last = x }
                if last - x <= radius { horizontal[row + x] = true }
            }
        }
        var result = [Bool](repeating: false, count: mask.count)
        for x in 0 ..< width {
            var last = -Int.max / 2
            for y in 0 ..< height {
                if horizontal[y * width + x] { last = y }
                if y - last <= radius { result[y * width + x] = true }
            }
            last = Int.max / 2
            for y in stride(from: height - 1, through: 0, by: -1) {
                if horizontal[y * width + x] { last = y }
                if last - y <= radius { result[y * width + x] = true }
            }
        }
        return result
    }

    /// Fills `fill` from `source` through an image pyramid: smooth, fast, and local to the hole.
    private static func pyramidFill(
        _ rgba: inout [UInt8], width: Int, height: Int, fill: [Bool], source: [Bool]
    ) {
        guard fill.contains(true), source.contains(true) else { return }
        struct Level {
            var width: Int
            var height: Int
            var color: [Float]
            var weight: [Float]
        }
        var base = Level(
            width: width,
            height: height,
            color: [Float](repeating: 0, count: width * height * 3),
            weight: [Float](repeating: 0, count: width * height)
        )
        for index in 0 ..< width * height where source[index] && !fill[index] {
            base.weight[index] = 1
            for channel in 0 ..< 3 { base.color[index * 3 + channel] = Float(rgba[index * 4 + channel]) }
        }
        var levels = [base]
        while let last = levels.last, last.width > 1 || last.height > 1 {
            let nextWidth = (last.width + 1) / 2, nextHeight = (last.height + 1) / 2
            var next = Level(
                width: nextWidth,
                height: nextHeight,
                color: [Float](repeating: 0, count: nextWidth * nextHeight * 3),
                weight: [Float](repeating: 0, count: nextWidth * nextHeight)
            )
            for y in 0 ..< last.height {
                for x in 0 ..< last.width {
                    let from = y * last.width + x, to = (y / 2) * nextWidth + x / 2
                    let weight = last.weight[from]
                    guard weight > 0 else { continue }
                    next.weight[to] += weight
                    for channel in 0 ..< 3 { next.color[to * 3 + channel] += last.color[from * 3 + channel] * weight }
                }
            }
            for index in 0 ..< nextWidth * nextHeight where next.weight[index] > 0 {
                for channel in 0 ..< 3 { next.color[index * 3 + channel] /= next.weight[index] }
                next.weight[index] = min(1, next.weight[index])
            }
            levels.append(next)
        }
        // Back down: each level keeps what it knows and takes the rest from the level above.
        for depth in stride(from: levels.count - 2, through: 0, by: -1) {
            let coarse = levels[depth + 1]
            var level = levels[depth]
            for y in 0 ..< level.height {
                for x in 0 ..< level.width {
                    let index = y * level.width + x
                    let weight = level.weight[index]
                    guard weight < 1 else { continue }
                    let parent = (y / 2) * coarse.width + x / 2
                    for channel in 0 ..< 3 {
                        level.color[index * 3 + channel] = level.color[index * 3 + channel] * weight +
                            coarse.color[parent * 3 + channel] * (1 - weight)
                    }
                    level.weight[index] = 1
                }
            }
            levels[depth] = level
        }
        let filled = levels[0]
        for index in 0 ..< width * height where fill[index] {
            for channel in 0 ..< 3 {
                rgba[index * 4 + channel] = UInt8(max(0, min(255, filled.color[index * 3 + channel].rounded())))
            }
        }
    }

    /// Encodes the filled pixels, transparent everywhere else, cropped to what changed.
    private static func finish(
        _ canvas: Canvas, bounds: CGRect, page: CGRect, fill: [Bool], shape: MangaErasure.Shape?
    )
        -> MangaErasure {
        let width = canvas.width
        var minX = width, minY = canvas.height, maxX = -1, maxY = -1
        for index in fill.indices where fill[index] {
            let x = index % width, y = index / width
            minX = min(minX, x)
            maxX = max(maxX, x)
            minY = min(minY, y)
            maxY = max(maxY, y)
        }
        let normalize = { (rect: CGRect) in
            CGRect(
                x: (rect.minX + bounds.minX) / page.width,
                y: (rect.minY + bounds.minY) / page.height,
                width: rect.width / page.width,
                height: rect.height / page.height
            )
        }
        let normalizedShape = shape.map { MangaErasure.Shape(area: normalize($0.area), rows: $0.rows) }
        guard maxX >= minX else {
            return MangaErasure(patch: nil, patchArea: .zero, shape: normalizedShape)
        }
        let patchWidth = maxX - minX + 1, patchHeight = maxY - minY + 1
        var patch = [UInt8](repeating: 0, count: patchWidth * patchHeight * 4)
        for y in 0 ..< patchHeight {
            for x in 0 ..< patchWidth {
                let from = (y + minY) * width + x + minX
                guard fill[from] else { continue }
                let to = (y * patchWidth + x) * 4
                for channel in 0 ..< 3 { patch[to + channel] = canvas.rgba[from * 4 + channel] }
                patch[to + 3] = 255
            }
        }
        let area = normalize(CGRect(x: minX, y: minY, width: patchWidth, height: patchHeight))
        return MangaErasure(
            patch: png(patch, width: patchWidth, height: patchHeight),
            patchArea: area,
            shape: normalizedShape
        )
    }

    private static func png(_ rgba: [UInt8], width: Int, height: Int) -> String? {
        guard let provider = CGDataProvider(data: Data(rgba) as CFData),
              let image = CGImage(
                  width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                  space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
              ) else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return "data:image/png;base64," + (data as Data).base64EncodedString()
    }

    private static func percentile(_ values: [UInt8], _ fraction: Double) -> UInt8 {
        guard !values.isEmpty else { return 255 }
        let sorted = values.sorted()
        return sorted[min(sorted.count - 1, Int(Double(sorted.count - 1) * fraction))]
    }
}
