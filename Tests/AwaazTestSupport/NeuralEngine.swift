import CoreML

// ADR 0016 D20
public enum NeuralEngine {
    public static let isPresent = MLComputeDevice.allComputeDevices.contains {
        if case .neuralEngine = $0 { true } else { false }
    }
}
