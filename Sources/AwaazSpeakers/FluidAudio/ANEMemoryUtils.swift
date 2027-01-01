// From FluidAudio 0.18.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FluidAudio/Shared/ANEMemoryUtils.swift,
// rewritten by Awaaz to the part its speaker pass runs, with upstream's numbers. ADR 0016 D1

import CoreML
import Foundation

extension MLMultiArray {
    /// `values` in memory the Neural Engine reads directly: 64-byte aligned, each row padded to 16
    /// values. The rows are copied in one piece, so give one row, or rows that need no padding.
    static func aligned(_ values: [Float], shape: [Int]) throws -> MLMultiArray {
        guard values.count == shape.reduce(1, *) else {
            throw OfflineDiarizationError.processingFailed(
                "\(values.count) values do not fill \(shape)")
        }
        let padded = Array(shape.dropLast()) + [(shape[shape.count - 1] + 15) / 16 * 16]
        var strides = [1]
        for size in padded.dropFirst().reversed() { strides.insert(strides[0] * size, at: 0) }
        let room = padded.reduce(1, *)
        let memory = UnsafeMutableRawPointer.allocate(
            byteCount: room * MemoryLayout<Float>.stride, alignment: 64)
        let floats = memory.initializeMemory(as: Float.self, repeating: 0, count: room)
        floats.update(from: values, count: values.count)
        return try MLMultiArray(
            dataPointer: memory, shape: shape.map { NSNumber(value: $0) }, dataType: .float32,
            strides: strides.map { NSNumber(value: $0) }, deallocator: { $0.deallocate() })
    }

    var floats: [Float] {
        let first = dataPointer.assumingMemoryBound(to: Float.self)
        return Array(UnsafeBufferPointer(start: first, count: count))
    }
}

extension MLDictionaryFeatureProvider {
    convenience init(_ arrays: [String: MLMultiArray]) throws {
        try self.init(dictionary: arrays.mapValues { MLFeatureValue(multiArray: $0) })
    }
}

extension MLFeatureProvider {
    func array(_ name: String) throws -> MLMultiArray {
        guard let array = featureValue(for: name)?.multiArrayValue else {
            throw OfflineDiarizationError.processingFailed("no \(name) among \(featureNames)")
        }
        return array
    }
}
