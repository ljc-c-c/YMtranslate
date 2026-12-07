//
//  Copyright © 2026 izual. All rights reserved.
//

import CoreGraphics
import Foundation

/// BubblePop supplies the shape of speech balloons. Transcription still uses the user's OCR service.
struct BubblePop {
    // MARK: Lifecycle

    init(model: URL) throws {
        self.session = try EZOnnxSession(modelPath: model.path)
    }

    // MARK: Internal

    struct Mask {
        let width: Int
        let height: Int
        let grayscale: [UInt8]
        /// Positive entries mark bubble pixels and carry their combined mask and confidence score.
        let scores: [Float]
    }

    static var bundled: BubblePop? { bundledModel.value() }

    static func releaseBundled() { bundledModel.remove() }

    static func grayscale(_ image: CGImage, width: Int, height: Int) throws -> [UInt8] {
        var pixels = [UInt8](repeating: 255, count: width * height)
        try pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { throw CocoaError(.fileReadCorruptFile) }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return pixels
    }

    func mask(in image: CGImage) throws -> Mask {
        #if arch(arm64)
        // The upstream FP16 model uses letterboxed, normalized grayscale pixels in NHWC order.
        let inputWidth = 768, inputHeight = 1024
        let scale = min(Double(inputWidth) / Double(image.width), Double(inputHeight) / Double(image.height))
        let width = max(1, Int((Double(image.width) * scale).rounded()))
        let height = max(1, Int((Double(image.height) * scale).rounded()))
        let offsetX = (inputWidth - width) / 2, offsetY = (inputHeight - height) / 2
        let grayscale = try Self.grayscale(image, width: width, height: height)
        let white = Float16((1.0 - 0.449) / 0.226)
        var input = [Float16](repeating: white, count: inputWidth * inputHeight)
        for row in 0 ..< height {
            let source = row * width
            let target = (row + offsetY) * inputWidth + offsetX
            for column in 0 ..< width {
                let value = Float(grayscale[source + column]) / 255
                input[target + column] = Float16((value - 0.449) / 0.226)
            }
        }
        let data = input.withUnsafeBytes { Data($0) }
        // One page at a time, like the text detector: on a phone this bounds the memory that
        // pages translated ahead can use, and parallel runs would only share the same cores.
        let result = try Self.inferenceLock.withLock {
            try Task.checkCancellation()
            return try session.run(
                withInputName: "image", data: data, elementType: .float16,
                shape: [1, NSNumber(value: inputHeight), NSNumber(value: inputWidth), 1]
            ).first
        }
        guard let output = result, output.shape.map(\.intValue) == [1, inputHeight, inputWidth, 3],
              output.elementType == .float16,
              output.data.count == inputHeight * inputWidth * 3 * MemoryLayout<Float16>.stride
        else { throw CocoaError(.fileReadCorruptFile) }
        var scores = [Float](repeating: 0, count: width * height)
        output.data.withUnsafeBytes { bytes in
            let logits = bytes.bindMemory(to: Float16.self)
            for row in 0 ..< height {
                let start = ((row + offsetY) * inputWidth + offsetX) * 3
                for column in 0 ..< width {
                    let index = start + column * 3
                    let maskLogit = Float(logits[index])
                    guard maskLogit >= 0 else { continue }
                    scores[row * width + column] = (sigmoid(maskLogit) + sigmoid(Float(logits[index + 2]))) / 2
                }
            }
        }
        return Mask(width: width, height: height, grayscale: grayscale, scores: scores)
        #else
        throw CocoaError(.featureUnsupported)
        #endif
    }

    // MARK: Private

    private static let bundledModel = ReaderModelCache<BubblePop?> {
        #if arch(arm64)
        guard EZOnnxSession.isRuntimeAvailable(),
              let model = Bundle.main.url(forResource: "BubblePop", withExtension: "onnx", subdirectory: "Models")
        else { return nil }
        do {
            return try BubblePop(model: model)
        } catch {
            logInfo("BubblePop failed to load: \(error.localizedDescription)")
            return nil
        }
        #else
        return nil
        #endif
    }

    private static let inferenceLock = NSLock()

    private let session: EZOnnxSession

    private func sigmoid(_ value: Float) -> Float { 1 / (1 + exp(-value)) }
}
