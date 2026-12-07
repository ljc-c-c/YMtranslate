//
//  Copyright © 2026 izual. All rights reserved.
//

import CoreGraphics
import Foundation

// MARK: - ComicTextDetector

/// Queries the text-block head of Comic Text Detector. The OCR service still transcribes each crop.
final class ComicTextDetector {
    // MARK: Lifecycle

    init(model: URL, coreMLCache: URL?) throws {
        self.session = try EZOnnxSession(modelPath: model.path, coreMLCachePath: coreMLCache?.path)
    }

    // MARK: Internal

    static var bundled: ComicTextDetector? { bundledModel.value() }

    static func releaseBundled() { bundledModel.remove() }

    func blocks(in image: CGImage) throws -> [CGRect] {
        let sourceWidth = CGFloat(image.width)
        let sourceHeight = CGFloat(image.height)
        let scale = CGFloat(inputSize) / max(sourceWidth, sourceHeight)
        let width = max(1, Int((sourceWidth * scale).rounded()))
        let height = max(1, Int((sourceHeight * scale).rounded()))
        // A shared session bounds the memory used by double spreads and pretranslation.
        let output = try inferenceLock.withLock {
            try Task.checkCancellation()
            let tensor = try inputTensor(image, width: width, height: height)
            return try session.run(
                withInputName: "images", data: tensor, elementType: .float,
                shape: [1, 3, NSNumber(value: inputSize), NSNumber(value: inputSize)]
            ).first
        }
        try Task.checkCancellation()
        guard let output, output.name == "blk", output.elementType == .float,
              output.shape.map(\.intValue) == [1, 64_512, 7],
              output.data.count == 64_512 * 7 * MemoryLayout<Float>.stride
        else { throw CocoaError(.fileReadCorruptFile) }

        let scaleX = sourceWidth / CGFloat(width)
        let scaleY = sourceHeight / CGFloat(height)
        let page = CGRect(x: 0, y: 0, width: sourceWidth, height: sourceHeight)
        var candidates: [(box: CGRect, score: Float)] = []
        output.data.withUnsafeBytes { bytes in
            let rows = bytes.bindMemory(to: Float.self)
            for index in stride(from: 0, to: rows.count, by: 7) {
                let score = rows[index + 4] * max(rows[index + 5], rows[index + 6])
                // Stylized English, particularly text drawn across panel boundaries, scores
                // lower than typeset dialogue in the manga samples.
                guard score >= 0.07, score.isFinite else { continue }
                let width = CGFloat(rows[index + 2]) * scaleX
                let height = CGFloat(rows[index + 3]) * scaleY
                let x = CGFloat(rows[index]) * scaleX - width / 2
                let y = CGFloat(rows[index + 1]) * scaleY - height / 2
                let box = CGRect(x: x, y: y, width: width, height: height).intersection(page)
                guard !box.isNull, box.width >= 4, box.height >= 4 else { continue }
                candidates.append((box, score))
            }
        }
        var selected: [CGRect] = []
        for (box, _) in candidates.sorted(by: { $0.score > $1.score }) {
            if !selected.contains(where: { overlap($0, box) > 0.35 }) { selected.append(box) }
        }
        return selected
    }

    // MARK: Private

    private static let bundledModel = ReaderModelCache<ComicTextDetector?> {
        #if arch(arm64)
        guard EZOnnxSession.isRuntimeAvailable(),
              let model = Bundle.main.url(
                  forResource: "ComicTextDetector",
                  withExtension: "onnx",
                  subdirectory: "Models"
              )
        else { return nil }
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let cache = caches.appendingPathComponent("comic-text-detector", isDirectory: true)
        let preparedCache = (try? FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true))
            == nil ? nil : cache
        do {
            return try ComicTextDetector(model: model, coreMLCache: preparedCache)
        } catch {
            logInfo("ComicTextDetector failed to load: \(error.localizedDescription)")
            return nil
        }
        #else
        return nil
        #endif
    }

    private let session: EZOnnxSession
    private let inferenceLock = NSLock()
    private let inputSize = 1024

    private func inputTensor(_ image: CGImage, width: Int, height: Int) throws -> Data {
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        try rgba.withUnsafeMutableBytes { bytes in
            let bitmap = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
            guard let context = CGContext(
                data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: bitmap
            ) else { throw CocoaError(.fileReadCorruptFile) }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        // Upstream letterboxing pads the right and bottom in black and uses planar RGB.
        let count = inputSize * inputSize
        var planar = [Float](repeating: 0, count: count * 3)
        for row in 0 ..< height {
            for column in 0 ..< width {
                let source = (row * width + column) * 4
                let target = row * inputSize + column
                planar[target] = Float(rgba[source]) / 255
                planar[count + target] = Float(rgba[source + 1]) / 255
                planar[count * 2 + target] = Float(rgba[source + 2]) / 255
            }
        }
        return planar.withUnsafeBytes { Data($0) }
    }

    private func overlap(_ first: CGRect, _ second: CGRect) -> CGFloat {
        let common = first.intersection(second)
        let area = common.width * common.height
        return area / (first.width * first.height + second.width * second.height - area)
    }
}

// MARK: - ReaderModelCache

/// Serializes model creation so simultaneously decoded pages share one loaded model.
final class ReaderModelCache<Model>: @unchecked Sendable {
    // MARK: Lifecycle

    init(_ load: @escaping () -> Model) {
        self.load = load
    }

    // MARK: Internal

    func value() -> Model {
        loadLock.withLock {
            let (cached, generation) = stateLock.withLock { (self.cached, self.generation) }
            if let cached { return cached }
            let model = load()
            stateLock.withLock {
                if self.generation == generation, !Task.isCancelled { self.cached = model }
            }
            return model
        }
    }

    func remove() {
        stateLock.withLock {
            generation &+= 1
            cached = nil
        }
    }

    // MARK: Private

    private let load: () -> Model
    private let loadLock = NSLock()
    private let stateLock = NSLock()
    private var generation = 0
    private var cached: Model?
}
