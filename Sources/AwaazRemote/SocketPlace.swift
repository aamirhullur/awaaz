import AwaazCore
import Foundation

/// Where each app keeps its socket, so Awaaz and Awaaz Dev never share one.
public enum SocketPlace {
    /// The socket's file name inside an app's data folder.
    public static let fileName = "remote.sock"

    /// The socket path for the Awaaz app with this bundle id, or nil for any other app.
    public static func path(bundleID: String) -> String? {
        guard let folder = DataFolder(bundleID: bundleID) else { return nil }
        return URL.applicationSupportDirectory.appending(path: folder.name)
            .appending(path: fileName).path(percentEncoded: false)
    }

    /// The socket path of the Awaaz app bundle that holds this executable, or nil outside one.
    public static func path(executable: URL) -> String? {
        var folder = executable.resolvingSymlinksInPath().deletingLastPathComponent()
        while folder.pathComponents.count > 1 {
            if folder.pathExtension == "app" {
                guard let id = Bundle(url: folder)?.bundleIdentifier else { return nil }
                return path(bundleID: id)
            }
            folder = folder.deletingLastPathComponent()
        }
        return nil
    }
}
