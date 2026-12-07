import AwaazCore
import AwaazRemote
import Foundation
import os

// ADR 0010 D100
final class RemoteDoor<Hearing: RemoteHearing> {
    private let server: RemoteServer<Hearing>
    private let folder: URL
    private(set) var settled: Task<Void, Never>?

    var allowed: Set<Access> = [] {
        didSet {
            // ADR 0015 D20
            let revoked = oldValue.subtracting(allowed)
            if !revoked.isEmpty { server.revoke(revoked) }
            // ADR 0015 D29
            let granted = allowed.subtracting(oldValue)
            if !granted.isEmpty { server.grant(granted) }
            isOpen = !allowed.isEmpty
        }
    }

    private var isOpen = false {
        didSet {
            guard isOpen != oldValue else { return }
            let (previous, server, folder, open) = (settled, server, folder, isOpen)
            settled = Task {
                await previous?.value
                await Self.set(server, open: open, in: folder)
            }
        }
    }

    var path: String { server.path }

    init(folder: URL, hearing: Hearing) {
        self.folder = folder
        server = RemoteServer(
            path: folder.appending(path: SocketPlace.fileName).path(percentEncoded: false),
            hearing: hearing)
    }

    @concurrent
    private static func set(
        _ server: RemoteServer<Hearing>, open: Bool, in folder: URL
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
