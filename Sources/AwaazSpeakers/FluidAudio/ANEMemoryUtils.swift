// Copied from FluidAudio 0.18.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FluidAudio/Shared/ANEMemoryUtils.swift.
// Awaaz copies the parts of FluidAudio's offline diarizer it uses rather than link the package.
// This copy stands apart from the FluidAudio 0.17.5 copy in AwaazParakeet: neither uses the
// other. Changes are marked Awaaz, and upstream's `#if Diarizer` guard is dropped; the rest is
// as upstream.

import Accelerate
import CoreML
import Darwin
import Foundation

/// Shared ANE optimization utilities for all ML pipelines
public enum ANEMemoryUtils {

    /// ANE requires 64-byte alignment for optimal DMA transfers
    public static let aneAlignment = 64

    /// ANE tile size for matrix operations
    public static let aneTileSize = 16

    /// Errors that can occur during ANE memory operations
    public enum ANEMemoryError: Error, LocalizedError {
        case allocationFailed
        case invalidShape
        case unsupportedDataType
        case invalidArrayBounds

        public var errorDescription: String? {
            switch self {
            case .allocationFailed:
                return "Failed to allocate ANE-aligned memory."
            case .invalidShape:
                return "Invalid shape for ANE-aligned array."
            case .unsupportedDataType:
                return "Unsupported MLMultiArray data type for ANE memory operation."
            case .invalidArrayBounds:
                return "Array bounds exceeded for zero-copy view."
            }
        }
    }

    /// Create ANE-aligned MLMultiArray with optimized memory layout
    public static func createAlignedArray(
        shape: [NSNumber],
        dataType: MLMultiArrayDataType,
        zeroClear: Bool = true
    ) throws -> MLMultiArray {
        // Calculate element size
        let elementSize = getElementSize(for: dataType)

        // Calculate optimal strides for ANE
        let strides = calculateOptimalStrides(for: shape)

        // Calculate actual elements needed based on strides (accounts for padding)
        // The total elements needed is the stride of the first dimension times the first dimension size
        let totalElementsNeeded: Int
        if !shape.isEmpty {
            totalElementsNeeded = strides[0].intValue * shape[0].intValue
        } else {
            totalElementsNeeded = 0
        }

        // Align the allocation size to ANE requirements
        let bytesNeeded = totalElementsNeeded * elementSize
        // Ensure at least one alignment unit is allocated even for empty arrays
        let alignedBytes = max(
            aneAlignment, ((bytesNeeded + aneAlignment - 1) / aneAlignment) * aneAlignment)

        if ProcessInfo.processInfo.environment["AWAAZ_GUARD_INPUTS"] == "1" {
            return try guardedArray(
                shape: shape, dataType: dataType, strides: strides, bytes: bytesNeeded)
        }

        // Allocate page-aligned memory for ANE DMA
        var alignedPointer: UnsafeMutableRawPointer?
        let result = posix_memalign(&alignedPointer, aneAlignment, alignedBytes)

        guard result == 0, let pointer = alignedPointer else {
            throw ANEMemoryError.allocationFailed
        }

        // Zero-initialize the memory if requested
        if zeroClear {
            memset(pointer, 0, alignedBytes)
        }

        // Create MLMultiArray with aligned memory
        let array = try MLMultiArray(
            dataPointer: pointer,
            shape: shape,
            dataType: dataType,
            strides: strides,
            deallocator: { bytes in
                // `posix_memalign` requires `free` for cleanup; `deallocate()` would trap.
                Darwin.free(bytes)
            }
        )

        return array
    }

    static func guardedArray(
        shape: [NSNumber], dataType: MLMultiArrayDataType, strides: [NSNumber], bytes: Int
    ) throws -> MLMultiArray {
        let page = Int(getpagesize())
        let used = max(aneAlignment, (bytes + aneAlignment - 1) / aneAlignment * aneAlignment)
        let dataPages = (used + page - 1) / page * page
        let total = dataPages + page
        guard let base = mmap(nil, total, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0),
            base != UnsafeMutableRawPointer(bitPattern: -1)
        else { throw ANEMemoryError.allocationFailed }
        let guardPage = base + dataPages
        guard mprotect(guardPage, page, PROT_NONE) == 0 else {
            munmap(base, total)
            throw ANEMemoryError.allocationFailed
        }
        let start = guardPage - used
        let baseAddress = Int(bitPattern: base)
        return try MLMultiArray(
            dataPointer: start, shape: shape, dataType: dataType, strides: strides,
            deallocator: { _ in
                munmap(UnsafeMutableRawPointer(bitPattern: baseAddress), total)
            })
    }

    /// Calculate optimal strides for ANE tile processing
    public static func calculateOptimalStrides(for shape: [NSNumber]) -> [NSNumber] {
        var strides: [Int] = []
        var currentStride = 1

        // Calculate strides from last dimension to first
        for i in (0..<shape.count).reversed() {
            strides.insert(currentStride, at: 0)
            let dimSize = shape[i].intValue

            // Align dimension stride to ANE tile boundaries when beneficial
            if i == shape.count - 1 && dimSize % aneTileSize != 0 {
                // Pad the innermost dimension to tile boundary
                let paddedSize = ((dimSize + aneTileSize - 1) / aneTileSize) * aneTileSize
                currentStride *= paddedSize
            } else {
                currentStride *= dimSize
            }
        }

        return strides.map { NSNumber(value: $0) }
    }

    /// Get element size in bytes for a given data type
    public static func getElementSize(for dataType: MLMultiArrayDataType) -> Int {
        switch dataType {
        case .float16:
            return 2
        case .float32, .float:
            return 4
        case .float64, .double:
            return 8
        case .int32:
            return MemoryLayout<Int32>.stride
        @unknown default:
            return MemoryLayout<Float>.stride
        }
    }

    // Awaaz: no zero-copy views, float16 conversion or stride-aware copies; the diarizer
    // makes aligned arrays only.
}
