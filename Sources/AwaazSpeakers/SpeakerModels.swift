import AwaazParakeet
import Foundation

/// The speaker models: where the app carries them and how a pass loads them.
public enum SpeakerModels {
    /// The models' folder, inside the app bundle's Resources/Models.
    public static let folderName = "speaker-diarization"

    /// The bundle's copy of the speaker models, nil in a build without them.
    public static func bundled(in bundle: Bundle = .main) -> URL? {
        ModelLocation.bundledDirectory(named: folderName, in: bundle)
    }

    // ADR 0016 D9
    @concurrent
    static func load(from directory: URL) async throws -> OfflineDiarizerModels {
        try OfflineDiarizerModels.load(from: await ModelHome.settled(directory))
    }
}
