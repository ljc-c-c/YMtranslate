//
//  Copyright © 2026 izual. All rights reserved.
//

import CoreGraphics
import Foundation

// MARK: - LocalOCRError

struct LocalOCRError: LocalizedError {
    let message: String

    var errorDescription: String? {
        message
    }
}

// MARK: - LocalOCREngine

/// Runs the on-device OCR models with ONNX Runtime.
/// Depends only on Foundation, CoreGraphics and `EZOnnxSession`, so it can be tested on its own.
final class LocalOCREngine {
    // MARK: Lifecycle

    init(directory: URL) {
        self.directory = directory
    }

    // MARK: Internal

    let directory: URL

    // MARK: Manga (manga-ocr-charspot-small)

    /// Reads Japanese manga text (vertical or horizontal) from a crop such as one speech bubble.
    func recognizeManga(_ image: CGImage) throws -> String {
        let session = try mangaSession()
        let vocabulary = try mangaVocabulary()
        let (input, width, height) = Self.mangaInput(image)
        let outputs = try session.run(
            withInputName: session.inputNames.first ?? "img",
            data: input,
            elementType: .float,
            shape: [1, 3, NSNumber(value: height), NSNumber(value: width)]
        )
        // Outputs: boxes, scores, ids, order. The model already decodes boxes, removes furigana
        // and sorts characters into reading order.
        func output(_ name: String, _ index: Int) -> EZOnnxTensor? {
            outputs.first { $0.name == name } ?? (index < outputs.count ? outputs[index] : nil)
        }
        guard let ids = output("ids", 2), let order = output("order", 3) else {
            throw LocalOCRError(message: "Unexpected manga model outputs")
        }
        let idValues = Self.integers(ids)
        return Self.integers(order).compactMap { index -> String? in
            guard index >= 0, index < idValues.count else { return nil }
            let id = idValues[index]
            return id >= 0 && id < vocabulary.count ? vocabulary[id] : nil
        }
        .joined()
    }

    // MARK: General (PP-OCRv5 mobile detection + PP-OCRv6 small recognition, as on Windows)

    /// Finds text lines with the PP-OCRv5 detector and reads each with the recognizer, in reading order.
    func recognizeGeneral(_ image: CGImage) async throws -> [String] {
        // (Again over the passes together: a band re-read can return a stray mark on its own.)
        try await readGeneral(image).map { (text: $0, box: CGRect.null) }.withoutStrayMarks.map(\.text)
    }

    // MARK: Private

    /// English words of one or two letters, as lettering reads them alone on a line or beside a gap.
    private static let shortWords: Set<String> = Set(
        "I A AH AM AN AS AT BE BY DO EH GO HA HE HI HM IF IN IS IT ME MY NO OF OH OK ON OR SO TO UH UM UP US WE YA YO"
            .split(separator: " ").map(String.init)
    )

    private let lock = NSLock()
    private var cachedMangaSession: EZOnnxSession?
    private var cachedMangaVocabulary: [String]?
    private var cachedGeneralSession: EZOnnxSession?
    private var cachedGeneralDetector: EZOnnxSession?
    private var cachedGeneralCharacters: [String]?

    /// Runs of ink rows no read line covers, at least `least` rows tall.
    private static func unreadRuns(_ rows: [Bool], _ boxes: [CGRect], least: CGFloat) -> [Range<Int>] {
        let mark = covered(rows, boxes)
        var runs: [Range<Int>] = [], start: Int?
        for row in 0 ... rows.count {
            let unread = row < rows.count && rows[row] && !mark[row]
            if unread, start == nil { start = row }
            if !unread, let begin = start {
                if CGFloat(row - begin) >= least { runs.append(begin ..< row) }
                start = nil
            }
        }
        return runs
    }

    /// Rows of the image holding dark (lettering) pixels, between columns `from` and `to`.
    private static func inkRows(_ image: CGImage, from: Int = 0, to: Int = .max) -> [Bool] {
        let width = image.width, height = image.height
        let pixels = rgbaPixels(image, width: width, height: height)
        let left = max(0, from), right = min(width, to)
        guard left < right else { return [Bool](repeating: false, count: height) }
        let need = max(2, Int((Double(right - left) * 0.01).rounded()))
        return (0 ..< height).map { row in
            var dark = 0
            for column in left ..< right {
                let index = (row * width + column) * 4
                if Int(pixels[index]) + Int(pixels[index + 1]) + Int(pixels[index + 2]) < 330 {
                    dark += 1
                    if dark >= need { return true }
                }
            }
            return false
        }
    }

    private static func covered(_ rows: [Bool], _ boxes: [CGRect]) -> [Bool] {
        var mark = [Bool](repeating: false, count: rows.count)
        for box in boxes {
            let top = max(0, Int(box.minY.rounded(.down))), bottom = min(rows.count, Int(box.maxY.rounded(.up)))
            if top < bottom { for row in top ..< bottom { mark[row] = true } }
        }
        return mark
    }

    private static func coveredRows(_ rows: [Bool], _ boxes: [CGRect]) -> Int {
        let mark = covered(rows, boxes)
        return rows.indices.filter { rows[$0] && mark[$0] }.count
    }

    /// The tallest run of ink rows no read line covers.
    private static func unreadRun(_ rows: [Bool], _ boxes: [CGRect]) -> CGFloat {
        let mark = covered(rows, boxes)
        var best = 0, run = 0
        for row in rows.indices {
            run = rows[row] && !mark[row] ? run + 1 : 0
            best = max(best, run)
        }
        return CGFloat(best)
    }

    /// Resize (aspect kept) so the 16 px grid fits 256 cells, pad with the median border colour,
    /// and return raw 0–255 RGB as float32 NCHW.
    private static func mangaInput(_ image: CGImage) -> (Data, Int, Int) {
        let cell = 16.0, budget = 256.0
        let width = Double(image.width), height = Double(image.height)
        var low = 1e-4, high = 1000.0
        for _ in 0 ..< 60 {
            let mid = (low + high) / 2
            if ceil(height * mid / 14) * ceil(width * mid / 14) <= budget { low = mid } else { high = mid }
        }
        let scale = low * cell / 14
        let gridHeight = Int(ceil(height * low / 14)), gridWidth = Int(ceil(width * low / 14))
        let canvasWidth = gridWidth * Int(cell), canvasHeight = gridHeight * Int(cell)
        let resizedWidth = max(1, min(canvasWidth, Int((width * scale).rounded())))
        let resizedHeight = max(1, min(canvasHeight, Int((height * scale).rounded())))
        let small = rgbaPixels(image, width: resizedWidth, height: resizedHeight)

        // Median colour of the outer rows and columns.
        var border: [[UInt8]] = [[], [], []]
        func addBorder(_ x: Int, _ y: Int) {
            let offset = (y * resizedWidth + x) * 4
            for channel in 0 ..< 3 { border[channel].append(small[offset + channel]) }
        }
        for x in 0 ..< resizedWidth { addBorder(x, 0); addBorder(x, resizedHeight - 1) }
        for y in 0 ..< resizedHeight { addBorder(0, y); addBorder(resizedWidth - 1, y) }
        let median = border.map { values -> Float in
            let sorted = values.sorted()
            let count = sorted.count
            return count % 2 == 1 ? Float(sorted[count / 2]) :
                (Float(sorted[count / 2 - 1]) + Float(sorted[count / 2])) / 2
        }.map { Float(UInt8($0)) }

        let plane = canvasWidth * canvasHeight
        var tensor = [Float](repeating: 0, count: plane * 3)
        for channel in 0 ..< 3 {
            for index in 0 ..< plane { tensor[channel * plane + index] = median[channel] }
        }
        for y in 0 ..< resizedHeight {
            for x in 0 ..< resizedWidth {
                let source = (y * resizedWidth + x) * 4
                let target = y * canvasWidth + x
                for channel in 0 ..< 3 { tensor[channel * plane + target] = Float(small[source + channel]) }
            }
        }
        return (tensor.withUnsafeBufferPointer { Data(buffer: $0) }, canvasWidth, canvasHeight)
    }

    private static func yamlScalar(_ raw: String) -> String {
        let scalars = raw.unicodeScalars
        if scalars.count >= 2, scalars.first == "'", scalars.last == "'" {
            let inner = String(String.UnicodeScalarView(scalars.dropFirst().dropLast()))
            return inner.replacingOccurrences(of: "''", with: "'")
        }
        if scalars.count >= 2, scalars.first == "\"", scalars.last == "\"",
           let value = try? JSONSerialization.jsonObject(with: Data(raw.utf8), options: .fragmentsAllowed) as? String {
            return value
        }
        return raw
    }

    /// DB text detection as in PaddleOCR: probability map at `ratio` (sides rounded to 32), connected regions over 0.3,
    /// kept when their mean is at least 0.6, grown back by the unclip ratio, then merged into lines.
    private static func textLineRects(in image: CGImage, ratio: Double, detector: EZOnnxSession) throws -> [CGRect] {
        let width = image.width, height = image.height
        let inputWidth = max(32, Int((Double(width) * ratio / 32).rounded()) * 32)
        let inputHeight = max(32, Int((Double(height) * ratio / 32).rounded()) * 32)
        let pixels = rgbaPixels(image, width: inputWidth, height: inputHeight)
        let plane = inputWidth * inputHeight
        let mean: [Float] = [0.485, 0.456, 0.406], std: [Float] = [0.229, 0.224, 0.225]
        var tensor = [Float](repeating: 0, count: plane * 3)
        for index in 0 ..< plane {
            let offset = index * 4
            // BGR order with the ImageNet mean/std applied in that order, as PaddleOCR does.
            tensor[index] = (Float(pixels[offset + 2]) / 255 - mean[0]) / std[0]
            tensor[plane + index] = (Float(pixels[offset + 1]) / 255 - mean[1]) / std[1]
            tensor[2 * plane + index] = (Float(pixels[offset]) / 255 - mean[2]) / std[2]
        }
        let outputs = try detector.run(
            withInputName: detector.inputNames.first ?? "x",
            data: tensor.withUnsafeBufferPointer { Data(buffer: $0) },
            elementType: .float,
            shape: [1, 3, NSNumber(value: inputHeight), NSNumber(value: inputWidth)]
        )
        guard let output = outputs.first, output.elementType == .float, output.shape.count == 4 else {
            throw LocalOCRError(message: "Unexpected detection model output")
        }
        let mapHeight = output.shape[2].intValue, mapWidth = output.shape[3].intValue
        let count = mapWidth * mapHeight
        guard count > 0, output.data.count >= count * MemoryLayout<Float>.stride else {
            throw LocalOCRError(message: "Unexpected detection model output")
        }
        var probability = [Float](repeating: 0, count: count)
        _ = probability
            .withUnsafeMutableBytes { output.data.copyBytes(to: $0, count: count * MemoryLayout<Float>.stride) }

        let threshold: Float = 0.3
        let scaleX = Double(width) / Double(mapWidth), scaleY = Double(height) / Double(mapHeight)
        var seen = [Bool](repeating: false, count: count)
        var stack: [Int] = []
        var boxes: [CGRect] = []
        for start in 0 ..< count where !seen[start] && probability[start] > threshold {
            var minX = mapWidth, minY = mapHeight, maxX = 0, maxY = 0, sum: Float = 0, area = 0
            seen[start] = true
            stack.append(start)
            func visit(_ point: Int) {
                if !seen[point], probability[point] > threshold {
                    seen[point] = true
                    stack.append(point)
                }
            }
            while let point = stack.popLast() {
                let x = point % mapWidth, y = point / mapWidth
                sum += probability[point]
                area += 1
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
                if x > 0 { visit(point - 1) }
                if x < mapWidth - 1 { visit(point + 1) }
                if y > 0 { visit(point - mapWidth) }
                if y < mapHeight - 1 { visit(point + mapWidth) }
            }
            let boxWidth = Double(maxX - minX + 1), boxHeight = Double(maxY - minY + 1)
            guard min(boxWidth, boxHeight) >= 3, sum / Float(area) >= 0.6 else { continue }
            // Unclip: grow the shrunk text kernel back by area * ratio / perimeter.
            let grow = boxWidth * boxHeight * 1.5 / (2 * (boxWidth + boxHeight))
            let left = max(0, (Double(minX) - grow) * scaleX), top = max(0, (Double(minY) - grow) * scaleY)
            let right = min(Double(width), (Double(maxX + 1) + grow) * scaleX)
            let bottom = min(Double(height), (Double(maxY + 1) + grow) * scaleY)
            boxes.append(CGRect(x: left, y: top, width: right - left, height: bottom - top))
        }
        return mergedLines(boxes)
    }

    /// The detector can split a line at spaces or punctuation: join pieces of one horizontal line, keep
    /// vertical columns apart, and sort into reading order (columns right to left).
    private static func mergedLines(_ boxes: [CGRect]) -> [CGRect] {
        // A lone narrow glyph ("I", "A") set apart from the rest of its line is taller than wide, but
        // no taller than the line beside it on its row: a word of that line, not a vertical column
        // (read turned, it came out as noise and was dropped).
        let flat = boxes.filter { $0.height <= $0.width * 1.5 }
        // ...or alone on its row ("I" / "DIDN'T"), but the height of the lines around it.
        let flatHeights = flat.map(\.height).sorted()
        let lineHeight = flatHeights.count >= 2 ? flatHeights[flatHeights.count / 2] : 0
        func glyph(_ box: CGRect) -> Bool {
            if lineHeight > 0, box.height <= lineHeight * 1.4, box.height >= lineHeight * 0.6 { return true }
            return flat.contains { line in
                let overlap = min(line.maxY, box.maxY) - max(line.minY, box.minY)
                let gap = max(line.minX, box.minX) - min(line.maxX, box.maxX)
                return box.height <= line.height * 1.4 && overlap >= min(line.height, box.height) * 0.6
                    && gap <= line.height * 2
            }
        }
        func isVertical(_ rect: CGRect) -> Bool { rect.height > rect.width * 1.5 && !glyph(rect) }
        var lines: [CGRect] = []
        for box in boxes.sorted(by: { $0.minX < $1.minX }) {
            if isVertical(box) {
                lines.append(box)
                continue
            }
            if let index = lines.firstIndex(where: { line in
                guard !isVertical(line) else { return false }
                let height = min(line.height, box.height)
                let overlap = min(line.maxY, box.maxY) - max(line.minY, box.minY)
                return overlap >= height * 0.6 && box.minX - line.maxX <= height * 2
            }) {
                lines[index] = lines[index].union(box)
            } else {
                lines.append(box)
            }
        }
        let vertical = lines.filter(isVertical), horizontal = lines.filter { !isVertical($0) }
        // Vertical text (manga, Japanese books): columns right to left.
        if vertical.count > horizontal.count {
            return lines.sorted { lhs, rhs in
                if isVertical(lhs), isVertical(rhs) { return lhs.minX > rhs.minX }
                return rowOrder(lhs, rhs)
            }
        }
        return orderedBlock(horizontal, depth: 0) + vertical.sorted { $0.minX > $1.minX }
    }

    private static func rowOrder(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
        let sameRow = abs(lhs.midY - rhs.midY) < min(lhs.height, rhs.height) / 2
        return sameRow ? lhs.minX < rhs.minX : lhs.midY < rhs.midY
    }

    /// Reading order of horizontal lines. A clear vertical gutter (a sidebar beside content, newspaper
    /// columns) is read one column at a time, unless the two sides line up row by row like labels and
    /// their values; large vertical gaps split the page into sections first. Otherwise row by row.
    private static func orderedBlock(_ lines: [CGRect], depth: Int) -> [CGRect] {
        guard lines.count > 2, depth < 8 else { return lines.sorted(by: rowOrder) }
        let heights = lines.map(\.height).sorted()
        let lineHeight = heights[heights.count / 2]

        // Vertical gutter: the widest x range no line crosses.
        var spans: [(start: CGFloat, end: CGFloat)] = []
        for line in lines.sorted(by: { $0.minX < $1.minX }) {
            if let last = spans.last, line.minX <= last.end {
                spans[spans.count - 1].end = max(last.end, line.maxX)
            } else {
                spans.append((line.minX, line.maxX))
            }
        }
        // Try each wide enough gap, widest first: the widest may only set off a few right-aligned values.
        let gutters = spans.indices.dropFirst()
            .map { (start: spans[$0 - 1].end, end: spans[$0].start) }
            .filter { $0.end - $0.start >= lineHeight * 2 }
            .sorted { $0.end - $0.start > $1.end - $1.start }
        for gutter in gutters {
            let left = lines.filter { $0.maxX <= gutter.start }, right = lines.filter { $0.minX >= gutter.end }
            if isColumnSplit(left, right) {
                return orderedBlock(left, depth: depth + 1) + orderedBlock(right, depth: depth + 1)
            }
        }

        // Sections: split where the vertical gap between lines is clearly larger than line spacing.
        var bands: [[CGRect]] = []
        var bandBottom = -CGFloat.infinity
        for line in lines.sorted(by: { $0.minY < $1.minY }) {
            if bands.isEmpty || line.minY - bandBottom >= lineHeight * 1.2 {
                bands.append([line])
            } else {
                bands[bands.count - 1].append(line)
            }
            bandBottom = max(bandBottom, line.maxY)
        }
        if bands.count > 1 { return bands.flatMap { orderedBlock($0, depth: depth + 1) } }
        return lines.sorted(by: rowOrder)
    }

    /// Columns, not a label/value table: each side has lines, and they do not share rows (a label and
    /// its value sit on the same centre line; separate columns only meet by chance), or both sides are
    /// prose (most lines run the full column width).
    private static func isColumnSplit(_ left: [CGRect], _ right: [CGRect]) -> Bool {
        guard left.count >= 3, right.count >= 3 else { return false }
        let (fewer, more) = left.count <= right.count ? (left, right) : (right, left)
        let aligned = fewer.filter { line in
            more.contains { abs($0.midY - line.midY) < min($0.height, line.height) / 4 }
        }.count
        if Double(aligned) / Double(fewer.count) < 0.7 { return true }
        func isProse(_ side: [CGRect]) -> Bool {
            let widths = side.map(\.width).sorted()
            return side.count >= 3 && widths[widths.count / 2] >= widths[widths.count - 1] * 0.75
        }
        return isProse(left) && isProse(right)
    }

    /// The image with `margin` px on every side in the median colour of its outer pixels.
    private static func padded(_ image: CGImage, by margin: Int) -> CGImage? {
        let width = image.width, height = image.height
        let pixels = rgbaPixels(image, width: width, height: height)
        var border: [[UInt8]] = [[], [], []]
        func add(_ x: Int, _ y: Int) {
            let offset = (y * width + x) * 4
            for channel in 0 ..< 3 { border[channel].append(pixels[offset + channel]) }
        }
        for x in 0 ..< width { add(x, 0); add(x, height - 1) }
        for y in 0 ..< height { add(0, y); add(width - 1, y) }
        let median = border.map { CGFloat($0.sorted()[$0.count / 2]) / 255 }
        guard let context = CGContext(
            data: nil, width: width + margin * 2, height: height + margin * 2, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.setFillColor(CGColor(red: median[0], green: median[1], blue: median[2], alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width + margin * 2, height: height + margin * 2))
        context.draw(image, in: CGRect(x: margin, y: margin, width: width, height: height))
        return context.makeImage()
    }

    /// Turned 90° counter-clockwise, so top-to-bottom text reads left to right.
    private static func rotatedCounterClockwise(_ image: CGImage) -> CGImage? {
        let width = image.width, height = image.height
        guard let context = CGContext(
            data: nil, width: height, height: width, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        // Bottom-left origin: (x, y) -> (height - y, x).
        context.concatenate(CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: CGFloat(height), ty: 0))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    /// PP-OCRv6 recognition of one line (same input as PP-OCRv5): height 48, BGR normalised to [-1, 1], padded to ≥ 320 px, CTC decode.
    /// Returns the text and the mean score of its characters.
    private static func recognizeLine(
        _ line: CGImage,
        session: EZOnnxSession,
        characters: [String]
    ) throws
        -> (String, Float) {
        let targetHeight = 48
        let ratio = Double(line.width) / Double(max(line.height, 1))
        let resizedWidth = min(3200, max(1, Int(ceil(Double(targetHeight) * ratio))))
        let inputWidth = min(3200, max(320, resizedWidth))
        let pixels = rgbaPixels(line, width: resizedWidth, height: targetHeight)

        let plane = inputWidth * targetHeight
        var tensor = [Float](repeating: 0, count: plane * 3)
        for y in 0 ..< targetHeight {
            for x in 0 ..< resizedWidth {
                let source = (y * resizedWidth + x) * 4
                let target = y * inputWidth + x
                // BGR order, as the model was trained on OpenCV images.
                tensor[target] = (Float(pixels[source + 2]) / 255 - 0.5) / 0.5
                tensor[plane + target] = (Float(pixels[source + 1]) / 255 - 0.5) / 0.5
                tensor[2 * plane + target] = (Float(pixels[source]) / 255 - 0.5) / 0.5
            }
        }
        let outputs = try session.run(
            withInputName: session.inputNames.first ?? "x",
            data: tensor.withUnsafeBufferPointer { Data(buffer: $0) },
            elementType: .float,
            shape: [1, 3, NSNumber(value: targetHeight), NSNumber(value: inputWidth)]
        )
        guard let output = outputs.first, output.elementType == .float,
              output.shape.count == 3, output.shape[0].intValue == 1 else {
            throw LocalOCRError(message: "Unexpected recognition model output")
        }
        let steps = output.shape[1].intValue, classes = output.shape[2].intValue
        let data = output.data
        let byteWidth = MemoryLayout<Float>.stride
        let valueCount = data.count / byteWidth
        guard steps >= 0, classes > 0, data.count % byteWidth == 0,
              valueCount / classes == steps, valueCount % classes == 0 else {
            throw LocalOCRError(message: "Unexpected recognition model output")
        }

        // Index 0 is the CTC blank; a trailing extra class is the space character.
        var table = ["" /* blank */ ] + characters
        if classes == characters.count + 2 { table.append(" ") }

        // Borrow the output bytes to avoid copying the full probability tensor.
        return data.withUnsafeBytes { bytes in
            var text = "", previous = -1
            var scoreSum: Float = 0, scored = 0
            for step in 0 ..< steps {
                let rowStart = step * classes * byteWidth
                var best = 0
                var bestScore = bytes.loadUnaligned(fromByteOffset: rowStart, as: Float.self)
                for index in 1 ..< classes {
                    let score = bytes.loadUnaligned(fromByteOffset: rowStart + index * byteWidth, as: Float.self)
                    if bestScore < score {
                        best = index
                        bestScore = score
                    }
                }
                if best != 0, best != previous, best < table.count {
                    text += table[best]
                    scoreSum += bestScore
                    scored += 1
                }
                previous = best
            }
            return (text, scored > 0 ? scoreSum / Float(scored) : 0)
        }
    }

    /// Draws the image at the given size (high-quality interpolation) and returns RGBA bytes, top row first.
    private static func rgbaPixels(_ image: CGImage, width: Int, height: Int) -> [UInt8] {
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return }
            context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return pixels
    }

    private static func integers(_ tensor: EZOnnxTensor) -> [Int] {
        tensor.data.withUnsafeBytes { buffer -> [Int] in
            switch tensor.elementType {
            case .int64: return buffer.bindMemory(to: Int64.self).map { Int($0) }
            case .int32: return buffer.bindMemory(to: Int32.self).map { Int($0) }
            case .float: return buffer.bindMemory(to: Float.self).map { Int($0) }
            default: return buffer.bindMemory(to: UInt8.self).map { Int($0) }
            }
        }
    }

    private func readGeneral(_ image: CGImage) async throws -> [String] {
        let detector = try generalDetector()
        let session = try generalSession()
        let characters = try generalCharacters()
        // Tight single-line crops are hard for the detector; give them some margin.
        let margin = min(image.width, image.height) < 96 ? 24 : 0
        let work = margin > 0 ? (Self.padded(image, by: margin) ?? image) : image
        // As PaddleOCR's pipeline does: detect at the image's own size (shrunk past 960 px, enlarged
        // only below 64 px). Enlarging a small crop such as one speech bubble to 960 px thickens the
        // strokes until neighbouring lines merge into one box. A crop that reads nothing that way, or
        // leaves whole rows of ink unread (lines the native pass missed), gets a second pass at the
        // model's 960 px size; the reading that covers more of the ink wins.
        let longSide = Double(max(work.width, work.height)), shortSide = Double(min(work.width, work.height))
        let native = min(1, 960 / longSide) * max(1, 64 / shortSide)
        let lines = try readLines(in: work, ratio: native, detector: detector, session: session, characters: characters)
        let full = 960 / longSide
        guard abs(full - native) > 0.05 else { return lines.map(\.text) }
        // Only the columns the read lines span: an outline or tail beside them is no unread line.
        let span = lines.map(\.box).reduce(CGRect.null) { $0.union($1) }
        let ink = span.isNull ? Self.inkRows(work)
            : Self.inkRows(work, from: Int(span.minX), to: Int(span.maxX.rounded(.up)))
        let heights = lines.map(\.box.height).sorted()
        let missed = lines.isEmpty || Self
            .unreadRun(ink, lines.map(\.box)) >= (heights.isEmpty ? 0 : heights[heights.count / 2]) * 0.4
        guard missed else { return lines.map(\.text) }
        if lines.isEmpty {
            let second = try readLines(
                in: work,
                ratio: full,
                detector: detector,
                session: session,
                characters: characters
            )
            return second.map(\.text)
        }
        // Read again only the rows of ink no line covers, at the 960 px scale, and add what they hold
        // to the lines already read: re-reading the whole crop cost as much again for one line.
        let lineHeight = heights[heights.count / 2]
        let pad = Int((lineHeight * 0.6).rounded())
        var fresh: [(text: String, box: CGRect)] = []
        // Padded runs that touch are one band, read once.
        var bands: [(top: Int, bottom: Int)] = []
        for run in Self.unreadRuns(ink, lines.map(\.box), least: lineHeight * 0.4) {
            let top = max(0, run.lowerBound - pad), bottom = min(work.height, run.upperBound + pad)
            if let last = bands.last, top <= last.bottom {
                bands[bands.count - 1].bottom = max(last.bottom, bottom)
            } else {
                bands.append((top, bottom))
            }
        }
        for (top, bottom) in bands {
            guard bottom > top, let band = work.cropping(to: CGRect(
                x: 0,
                y: top,
                width: work.width,
                height: bottom - top
            ))
            else { continue }
            let found = try readLines(
                in: band, ratio: full, detector: detector, session: session, characters: characters, wholeIfNone: false
            )
            fresh += found.map { ($0.text, $0.box.offsetBy(dx: 0, dy: CGFloat(top))) }
        }
        // A band reaches into the lines read beside it: keep only lines on rows not read yet (and of two
        // band lines on the same rows, the taller, more complete one).
        let overlaps = { (lhs: CGRect, rhs: CGRect) in
            min(lhs.maxY, rhs.maxY) - max(lhs.minY, rhs.minY) >= min(lhs.height, rhs.height) * 0.5
        }
        var kept: [(text: String, box: CGRect)] = []
        for line in fresh.sorted(by: { $0.box.height > $1.box.height })
            where !lines.contains(where: { overlaps($0.box, line.box) }) && !kept.contains(where: { overlaps(
                $0.box,
                line.box
            ) }) {
            kept.append(line)
        }
        fresh = kept
        guard !fresh.isEmpty else { return lines.map(\.text) }
        var merged = lines
        for line in fresh.sorted(by: { $0.box.midY < $1.box.midY }) {
            merged.insert(line, at: merged.firstIndex { $0.box.midY > line.box.midY } ?? merged.endIndex)
        }
        let better = Self.coveredRows(ink, merged.map(\.box)) > Self.coveredRows(ink, lines.map(\.box))
        return (better ? merged : lines).map(\.text)
    }

    private func readLines(
        in work: CGImage,
        ratio: Double,
        detector: EZOnnxSession,
        session: EZOnnxSession,
        characters: [String],
        wholeIfNone: Bool = true
    ) throws
        -> [(text: String, box: CGRect)] {
        let bounds = CGRect(x: 0, y: 0, width: work.width, height: work.height)
        var boxes = try Self.textLineRects(in: work, ratio: ratio, detector: detector)
        // The whole image as one line when the detector finds none; not for a band re-read, where
        // that line would be pieces of the lines read above and below.
        if boxes.isEmpty, wholeIfNone { boxes = [bounds] }
        var lines: [(text: String, box: CGRect)] = []
        let rowHeights = boxes.filter { $0.height <= $0.width * 1.5 }.map(\.height).sorted()
        let lineHeight = rowHeights.count >= 2 ? rowHeights[rowHeights.count / 2] : 0
        for box in boxes {
            try Task.checkCancellation()
            let padding = max(2, min(box.width, box.height) * 0.12)
            let rect = box.insetBy(dx: -padding, dy: -padding).intersection(bounds).integral
            guard rect.width >= 2, rect.height >= 2, var crop = work.cropping(to: rect) else { continue }
            // Vertical text (top to bottom) is turned to read left to right.
            if rect.height >= rect.width * 1.5, let turned = Self.rotatedCounterClockwise(crop) { crop = turned }
            let (text, confidence) = try Self.recognizeLine(crop, session: session, characters: characters)
            let trimmed = text.trimmingCharacters(in: .whitespaces)
            // Drop icon noise: low confidence, or a short, nearly square box read as one or two glyphs.
            // A sliver of a balloon's outline or tail at the crop's edge reads as junk such as
            // "(cid:)": a box narrower than tall, touching the side, read without confidence.
            let edgeNoise = box.width < box.height && confidence < 0.9
                && (box.minX <= bounds.width * 0.05 || box.maxX >= bounds.width * 0.95)
            // A one- or two-letter word ("I", "A", "OK") the height of the other lines is lettering.
            // At the crop's edge only beside the next word of its row, top and bottom in line with it:
            // a sliver of the outline there reads as "I" too.
            let besideWord = boxes.contains { other in
                other != box && abs(other.minY - box.minY) <= box.height * 0.25
                    && abs(other.maxY - box.maxY) <= box.height * 0.25
                    && max(other.minX, box.minX) - min(other.maxX, box.maxX) <= box.height
            }
            let letters = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: ".,!?…"))
            let word = Self.shortWords.contains(letters.uppercased()) && letters != "a" && trimmed.count <= letters
                .count + 4
                && lineHeight > 0 && box.height >= lineHeight * 0.6 && box.height <= lineHeight * 1.4
                && (!edgeNoise || besideWord)
            let iconLike = !word &&
                ((trimmed.count <= 2 && box.width < box.height * 2.2 && confidence < 0.9) || edgeNoise)
            // (Read less surely, too: "I..." comes back at about 0.5.)
            if !trimmed.isEmpty, confidence >= (word ? 0.4 : 0.6), !iconLike { lines.append((trimmed, box)) }
        }
        return lines.withoutStrayMarks
    }

    // MARK: Manga helpers

    private func mangaSession() throws -> EZOnnxSession {
        try cached(\.cachedMangaSession) {
            try EZOnnxSession(modelPath: directory.appendingPathComponent("model.onnx").path)
        }
    }

    private func mangaVocabulary() throws -> [String] {
        try cached(\.cachedMangaVocabulary) {
            let data = try Data(contentsOf: directory.appendingPathComponent("vocab.json"))
            let config = (try? JSONSerialization.jsonObject(
                with: Data(contentsOf: directory.appendingPathComponent("config.json"))
            )) as? [String: Any]
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let characters = json["characters"] as? [String] else {
                throw LocalOCRError(message: "vocab.json is invalid")
            }
            let classCount = config?["n_cls"] as? Int ?? characters.count
            // Tate-chu-yoko glyph combinations follow the regular classes (same as the reference code).
            let marks = ["!", "?"]
            let pairs = marks.flatMap { a in marks.map { a + $0 } }
            let triples = marks.flatMap { a in marks.flatMap { b in marks.map { a + b + $0 } } }
            return characters + Array(repeating: "", count: max(0, classCount - characters.count)) + pairs + triples
        }
    }

    // MARK: General helpers

    private func generalDetector() throws -> EZOnnxSession {
        try cached(\.cachedGeneralDetector) {
            try EZOnnxSession(modelPath: directory.appendingPathComponent("det.onnx").path)
        }
    }

    private func generalSession() throws -> EZOnnxSession {
        try cached(\.cachedGeneralSession) {
            try EZOnnxSession(modelPath: directory.appendingPathComponent("inference.onnx").path)
        }
    }

    /// `PostProcess.character_dict` from inference.yml.
    private func generalCharacters() throws -> [String] {
        try cached(\.cachedGeneralCharacters) {
            let text = try String(contentsOf: directory.appendingPathComponent("inference.yml"), encoding: .utf8)
            var characters: [String] = []
            var inDictionary = false
            for line in text.components(separatedBy: "\n") {
                if !inDictionary {
                    inDictionary = line.trimmingCharacters(in: .whitespaces) == "character_dict:"
                    continue
                }
                // Compare bytes, not graphemes: an entry may be a combining mark that merges with the space.
                guard line.utf8.starts(with: "  - ".utf8) else { break }
                characters.append(Self.yamlScalar(String(decoding: line.utf8.dropFirst(4), as: UTF8.self)))
            }
            guard !characters.isEmpty else { throw LocalOCRError(message: "inference.yml has no character_dict") }
            return characters
        }
    }

    // MARK: Shared helpers

    private func cached<T>(
        _ keyPath: ReferenceWritableKeyPath<LocalOCREngine, T?>,
        _ make: () throws -> T
    ) throws
        -> T {
        lock.lock()
        defer { lock.unlock() }
        if let value = self[keyPath: keyPath] { return value }
        let value = try make()
        self[keyPath: keyPath] = value
        return value
    }
}

extension [(text: String, box: CGRect)] {
    /// Beside lines of words, a line of a few marks and no letter ("7", "1", "4 / 1") is a bubble's
    /// edge or a scrap of art the recognizer read surely as digits, not text.
    fileprivate var withoutStrayMarks: Self {
        let lettered = { (text: String) in text.unicodeScalars.contains { CharacterSet.letters.contains($0) } }
        guard contains(where: { lettered($0.text) }) else { return self }
        return filter { lettered($0.text) || $0.text.filter { !$0.isWhitespace }.count > 4 }
    }
}
