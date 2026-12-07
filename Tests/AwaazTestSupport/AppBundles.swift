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

    @discardableResult
    public func installChromium(_ name: String, id: String) throws -> URL {
        try install(name, id: id)
        let helpers = folder.appending(
            path:
                "\(name).app/Contents/Frameworks/Chromium Framework.framework/Versions/140.0.1/Helpers",
            directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: helpers, withIntermediateDirectories: true)
        let loader = helpers.appending(path: "app_mode_loader").path(percentEncoded: false)
        FileManager.default.createFile(
            atPath: loader, contents: Data(), attributes: [.posixPermissions: 0o755])
        return folder.appending(path: "\(name).app", directoryHint: .isDirectory)
    }

    public func path(_ name: String, _ inside: String) -> String {
        folder.appending(path: "\(name).app/\(inside)").path(percentEncoded: false)
    }

    public func remove() {
        try? FileManager.default.removeItem(at: folder)
    }
}
