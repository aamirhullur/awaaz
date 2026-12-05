import Foundation

public struct AppBundles {
    public let folder: URL

    public init() throws {
        folder = FileManager.default.temporaryDirectory.appending(
            path: "AppBundles-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    public func install(_ name: String, id: String) throws {
        let contents = folder.appending(path: "\(name).app/Contents", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let info = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": id, "CFBundlePackageType": "APPL"],
            format: .xml, options: 0)
        try info.write(to: contents.appending(path: "Info.plist"))
    }

    public func path(_ name: String, _ inside: String) -> String {
        folder.appending(path: "\(name).app/\(inside)").path(percentEncoded: false)
    }

    public func remove() {
        try? FileManager.default.removeItem(at: folder)
    }
}
