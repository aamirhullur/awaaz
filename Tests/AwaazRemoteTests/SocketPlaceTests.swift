import AwaazRemote
import Foundation
import Testing

@Suite struct SocketPlaceTests {
    @Test(arguments: [
        ("com.razah.awaaz", "Awaaz"), ("com.razah.awaaz.dev", "Awaaz Dev"),
    ])
    func theCommandInsideEachAppFindsOnlyThatApp(bundleID: String, folder: String) throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let contents = root.appending(path: "\(folder).app/Contents")
        let helpers = contents.appending(path: "Helpers")
        try FileManager.default.createDirectory(at: helpers, withIntermediateDirectories: true)
        let info = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": bundleID, "CFBundlePackageType": "APPL"],
            format: .xml, options: 0)
        try info.write(to: contents.appending(path: "Info.plist"))
        let expected = URL.applicationSupportDirectory.appending(path: folder)
            .appending(path: SocketPlace.fileName).path(percentEncoded: false)
        #expect(SocketPlace.path(executable: helpers.appending(path: "awaaz")) == expected)
    }

    @Test(arguments: ["com.razah.awaaz.e2e.dev", "com.example.other", "com.example.other.dev", ""])
    func anyOtherBundleHasNoSocket(bundleID: String) {
        #expect(SocketPlace.path(bundleID: bundleID) == nil)
    }

    @Test func eachKnownAppKeepsItsSocketInItsOwnDataFolder() {
        #expect(SocketPlace.path(bundleID: "com.razah.awaaz") == socket(in: "Awaaz"))
        #expect(SocketPlace.path(bundleID: "com.razah.awaaz.dev") == socket(in: "Awaaz Dev"))
    }

    func socket(in folder: String) -> String {
        URL.applicationSupportDirectory.appending(path: folder).appending(
            path: SocketPlace.fileName
        )
        .path(percentEncoded: false)
    }

    @Test func aCommandOutsideAnAppHasNoDefault() {
        #expect(SocketPlace.path(executable: URL(filePath: "/usr/local/bin/awaaz")) == nil)
    }
}
