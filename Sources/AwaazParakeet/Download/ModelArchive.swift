import Foundation

// ADR 0014 D98
/// One model packed as a release carries it: one Apple Archive file, its SHA-256 and its size.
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

    // ADR 0002 D150
    /// The folder the model unpacks into, named after the archive's digest.
    public var folderName: String {
        "\(name)-\(sha256.prefix(Self.digestPrefix))"
    }

    // ADR 0014 D15
    var partName: String {
        "\(folderName).aar.part"
    }

    static let digestPrefix = 12

    // ADR 0014 D16
    func isRetired(_ entry: String) -> Bool {
        guard entry.hasPrefix(name + "-"), entry != folderName, entry != partName else {
            return false
        }
        let digest = entry.dropFirst(name.count + 1).prefix(Self.digestPrefix)
        return digest.count == Self.digestPrefix && digest.allSatisfy(\.isHexDigit)
    }
}
