import Foundation

/// Where each app keeps its socket, so Awaaz and Awaaz Dev never share one.
public enum SocketPlace {
    /// The socket's file name inside an app's data folder.
    public static let fileName = "remote.sock"

    /// The data folder's name for an app with this bundle id.
    public static func folderName(bundleID: String) -> String {
        bundleID.hasSuffix(".dev") ? "Awaaz Dev" : "Awaaz"
    }

    /// The socket path for an app with this bundle id.
    public static func path(bundleID: String) -> String {
        URL.applicationSupportDirectory.appending(path: folderName(bundleID: bundleID))
            .appending(path: fileName).path(percentEncoded: false)
    }

    /// The socket path of the app bundle that holds this executable, or nil outside one.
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
