//
//  Copyright © 2026 izual. All rights reserved.
//

import CoreGraphics
import Foundation
@preconcurrency import Vision

// MARK: - LocalOCRError

struct LocalOCRError: LocalizedError {
    let message: String

    var errorDescription: String? {
        message
    }
}

// MARK: - LocalOCREngine

/// Runs the downloadable on-device OCR models with ONNX Runtime.
/// Depends only on Foundation, CoreGraphics, Vision and `EZOnnxSession`, so it can be tested on its own.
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

    // MARK: General (PP-OCRv6 small recognition + Vision line detection)

    /// Finds text lines with Vision and recognizes each with PaddleOCR; returns lines top to bottom.
    func recognizeGeneral(_ image: CGImage) async throws -> [String] {
        let rects = try await Self.textLineRects(in: image)
        try Task.checkCancellation()
        let session = try generalSession()
        let characters = try generalCharacters()
        var lines: [String] = []
        for rect in rects {
            try Task.checkCancellation()
            guard let crop = image.cropping(to: rect) else { continue }
            let text = try Self.recognizeLine(crop, session: session, characters: characters)
            if !text.trimmingCharacters(in: .whitespaces).isEmpty {
                lines.append(text)
            }
        }
        // Beside lines of words, a line of a few marks and no letter ("7", "1", "4 / 1") is a bubble's
        // edge or a scrap of art the recognizer read surely as digits, not text.
        let lettered = { (line: String) in line.unicodeScalars.contains { CharacterSet.letters.contains($0) } }
        guard lines.contains(where: lettered) else { return lines }
        return lines.filter { lettered($0) || $0.filter { !$0.isWhitespace }.count > 4 }
    }

    /// Loads the model session ahead of the first page (iOS addition).
    func warmUp(manga: Bool) {
        if manga {
            _ = try? mangaSession()
            _ = try? mangaVocabulary()
        } else {
            _ = try? generalSession()
            _ = try? generalCharacters()
        }
    }

    // MARK: Private

    private static let textDetectorSlot = DispatchSemaphore(value: 1)

    private let lock = NSLock()
    private var cachedMangaSession: EZOnnxSession?
    private var cachedMangaVocabulary: [String]?
    private var cachedGeneralSession: EZOnnxSession?
    private var cachedGeneralCharacters: [String]?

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

    /// Line boxes (top-left origin, pixels) from Vision, in reading order.
    private static func textLineRects(in image: CGImage) async throws -> [CGRect] {
        // PaddleOCR needs only geometry. Running a second recognizer here can block Apple OCR too.
        let request = VNDetectTextRectanglesRequest()
        let cancelDetection: @Sendable () -> () = {
            DispatchQueue.global(qos: .userInitiated).async { request.cancel() }
        }
        let observations: [CGRect]
        do {
            observations = try await withTaskCancellationHandler {
                try Task.checkCancellation()
                return try await Task.withTimeout(seconds: 2) {
                    try await detectTextBoxes(request, in: image)
                }
            } onCancel: {
                cancelDetection()
            }
        } catch is TaskTimeoutError {
            cancelDetection()
            observations = []
        } catch {
            try Task.checkCancellation()
            throw error
        }
        try Task.checkCancellation()

        let width = CGFloat(image.width), height = CGFloat(image.height)
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        let boxes = observations.map { box in
            CGRect(
                x: box.minX * width, y: (1 - box.maxY) * height, width: box.width * width, height: box.height * height
            )
        }.filter { $0.width >= 4 && $0.height >= 4 }
        guard !boxes.isEmpty else {
            // A tight single-line crop may not be detected; read it as one line.
            return [bounds]
        }

        // The detector can split a line at spaces or punctuation. Keep large column gaps separate.
        var lines: [CGRect] = []
        for box in boxes.sorted(by: { $0.minX < $1.minX }) {
            if let index = lines.lastIndex(where: { line in
                let height = min(line.height, box.height)
                let verticalOverlap = min(line.maxY, box.maxY) - max(line.minY, box.minY)
                return verticalOverlap >= height * 0.6 && box.minX - line.maxX <= height * 2
            }) {
                lines[index] = lines[index].union(box)
            } else {
                lines.append(box)
            }
        }

        return lines.sorted { lhs, rhs in
            abs(lhs.midY - rhs.midY) < min(lhs.height, rhs.height) / 2 ? lhs.minX < rhs.minX : lhs.midY < rhs.midY
        }.map { line in
            let padding = max(2, line.height * 0.12)
            return line.insetBy(dx: -padding, dy: -padding).intersection(bounds).integral
        }
    }

    private static func detectTextBoxes(_ request: VNDetectTextRectanglesRequest, in image: CGImage)
        async throws -> [CGRect] {
        try await withCheckedThrowingContinuation { continuation in
            // If Vision has not responded to cancellation, don't enqueue more requests behind it.
            guard textDetectorSlot.wait(timeout: .now()) == .success else {
                continuation.resume(returning: [])
                return
            }
            DispatchQueue.global(qos: .userInitiated).async {
                defer { textDetectorSlot.signal() }
                do {
                    try VNImageRequestHandler(cgImage: image).perform([request])
                    continuation.resume(returning: (request.results ?? []).map(\.boundingBox))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// PP-OCRv6 recognition of one line (same input as PP-OCRv5): height 48, BGR normalised to [-1, 1], padded to ≥ 320 px, CTC decode.
    private static func recognizeLine(_ line: CGImage, session: EZOnnxSession, characters: [String]) throws -> String {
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
                if best != 0, best != previous, best < table.count { text += table[best] }
                previous = best
            }
            return text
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
