import Foundation

/// One model packed as a release carries it: one Apple Archive file, its SHA-256 and its size,
/// pinned by script/package-model.sh so the app knows exactly what to expect.
public struct ModelArchive: Equatable, Sendable {
    /// The model's folder name, as the bundle carries it.
    public let name: String
    /// The release asset's file name.
    public let fileName: String
    /// The archive's SHA-256, lowercase hex.
    public let sha256: String
    /// The archive's size in bytes.
    public let byteCount: Int64
    /// Where the release keeps it, unless a source override names another place.
    public let url: URL

    public init(name: String, fileName: String, sha256: String, byteCount: Int64, url: URL) {
        self.name = name
        self.fileName = fileName
        self.sha256 = sha256.lowercased()
        self.byteCount = byteCount
        self.url = url
    }

    /// The folder the model unpacks into, named after the archive's digest: a newer pin never
    /// takes an older model for its own, and the name never meets the build's own model folder
    /// (Application Support/awaaz/models is Awaaz's data folder on a case-insensitive disk).
    public var folderName: String {
        "\(name)-\(sha256.prefix(Self.digestPrefix))"
    }

    /// The download in progress, kept across launches so a quit resumes where it stopped.
    var partName: String {
        "\(folderName).aar.part"
    }

    static let digestPrefix = 12

    /// Whether `entry`, a name in the models folder, is this model's under another pin, or a
    /// part or staging folder left by one: the model's name, a hyphen, then a digest prefix.
    func isRetired(_ entry: String) -> Bool {
        guard entry.hasPrefix(name + "-"), entry != folderName, entry != partName else {
            return false
        }
        let digest = entry.dropFirst(name.count + 1).prefix(Self.digestPrefix)
        return digest.count == Self.digestPrefix && digest.allSatisfy(\.isHexDigit)
    }
}
