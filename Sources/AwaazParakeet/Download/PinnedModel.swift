import Foundation

// ADR 0014 D22
extension ModelArchive {
    /// Parakeet Unified as the release carries it, for a build without it in the bundle.
    public static let english = ModelArchive(
        name: "parakeet-unified-en-0.6b", fileName: "parakeet-unified-en-0.6b.aar",
        sha256: "823a752d315c9d01cc9b7f17bb200081aedd2e1626e7f835eb3bc87ec346f9e3",
        byteCount: 552794375,
        url: URL(
            string:
                "https://github.com/aamirhullur/awaaz/releases/download/model-parakeet-unified-en-0.6b-823a752d315c/parakeet-unified-en-0.6b.aar"
        )!)
}
