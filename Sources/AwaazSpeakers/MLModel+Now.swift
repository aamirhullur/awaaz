@preconcurrency import CoreML
import Foundation

extension MLModel {
    // ADR 0016 D27
    nonisolated func predictionNow(
        from input: any MLFeatureProvider, options: MLPredictionOptions
    ) throws -> any MLFeatureProvider {
        try pooled { try prediction(from: input, options: options) }
    }
}

private nonisolated let pools =
    ProcessInfo.processInfo.environment["AWAAZ_BENCH_LIFE"]?.contains("pooled") == true

nonisolated func pooled<Value>(_ body: () throws -> Value) throws -> Value {
    guard pools else { return try body() }
    return try autoreleasepool(invoking: body)
}
