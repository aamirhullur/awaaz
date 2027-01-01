import Foundation

// ADR 0016 D3
struct WindowAnalysis: Sendable {
    struct Voice: Sendable {
        let speaker: Int
        let embedding: [Float]
        let rho: [Double]
    }

    static let speakers = 3

    let offset: TimeInterval
    let frameDuration: TimeInterval
    let mask: [UInt8]
    let voices: [Voice]
}
