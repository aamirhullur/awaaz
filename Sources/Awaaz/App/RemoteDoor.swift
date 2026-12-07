import AwaazCore
import AwaazRemote
import Foundation
import os

// ADR 0010 D100
final class RemoteDoor {
    private let server: RemoteServer<AppHearing>
    private let folder: URL
    private(set) var settled: Task<Void, Never>?

    var isOpen = false {
        didSet {
            guard isOpen != oldValue else { return }
            let (previous, server, folder, open) = (settled, server, folder, isOpen)
            settled = Task {
                await previous?.value
                await Self.set(server, open: open, in: folder)
            }
        }
    }

    // ADR 0010 D104
    static func opens(for settings: Settings) -> Bool {
        settings.answersOtherApps || settings.namesFromMeet
    }

    init(folder: URL, hearing: AppHearing) {
        self.folder = folder
        server = RemoteServer(
            path: folder.appending(path: SocketPlace.fileName).path(percentEncoded: false),
            hearing: hearing)
    }

    @concurrent
    private static func set(
        _ server: RemoteServer<AppHearing>, open: Bool, in folder: URL
    ) async {
        guard open else {
            server.stop()
            return Logger.app.notice("other apps can no longer ask")
        }
        do {
            try StoreOpener.prepareFolder(folder)
            try server.start()
            Logger.app.notice("other apps can ask at the socket in the data folder")
        } catch {
            Logger.app.error("could not let other apps ask: \(error)")
        }
    }
}
