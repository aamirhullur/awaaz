import Foundation

/// Runs `body` with a fresh empty directory under the system temporary directory, then removes it.
func withTemporaryDirectory<T>(_ body: (URL) throws -> T) throws -> T {
    let url = FileManager.default.temporaryDirectory.appending(
        path: "awaaz-store-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: url) }
    return try body(url)
}

/// `count` random bytes, for plaintexts and stand-in audio.
func randomBytes(_ count: Int) -> Data {
    Data((0..<count).map { _ in UInt8.random(in: .min ... .max) })
}

/// The POSIX permission bits of the item at `url`.
func posixPermissions(of url: URL) throws -> Int {
    let attributes = try FileManager.default.attributesOfItem(
        atPath: url.path(percentEncoded: false))
    guard let permissions = attributes[.posixPermissions] as? Int else {
        throw CocoaError(.fileReadUnknown)
    }
    return permissions
}
