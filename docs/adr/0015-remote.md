# ADR 0015: Outside API

Status: accepted.

Context: How other programs on the Mac ask the running app to hear a file: the `AwaazRemote` library (JSON lines over a Unix domain socket, its server and client) and the `awaaz` command. The app's side (the setting, the door, hearing a file) is in ADR 0010 D99 to D101 and ADR 0001 D66 to D68. Each decision below carries a pointer, `ADR 0015 Dn`, beside the code it governs.

## Decisions

### D1. The lock file is never removed

Where: `Sources/AwaazRemote/RemoteServer.swift` (RemoteServer.start)

One server per socket is kept by an exclusive `flock` on `remote.sock.lock`, taken before the socket is touched and held while the server listens. Stopping closes the lock but leaves the file. Removing it would let two launches hold the lock at once: one opens the old file just before it is unlinked, a third creates a new one, and each locks its own. A file that stays has one inode, so the lock means one holder.

### D2. The socket is bound beside its path and renamed into place

Where: `Sources/AwaazRemote/RemoteServer.swift` (RemoteServer.listen)

The server binds `remote.sock.new`, sets it to 0600, listens, and only then renames it over `remote.sock`. A client so finds either the old socket or a finished one, never one that is half made or briefly open to the default mode. Under the lock, a socket at either path is a stale one of this server's own and is replaced; anything else there (a file, a link, a folder) is refused as occupied and left alone, so starting the server can never delete a person's file.

### D3. The folder is checked and only the same user is admitted

Where: `Sources/AwaazRemote/RemoteServer.swift` (RemoteServer.acceptAll)

The socket's folder must be a real folder, not a link, owned by the user and closed to group and others (`Posix.requireOwnFolder`), and the lock file is opened without following a link. On top of the folder and the socket's own 0600 mode, every connection is checked with `getpeereid` and closed unless its user is the server's, so a socket reached some other way still answers no one else.

### D4. Descriptors are close-on-exec before the app can start a child

Where: `Sources/AwaazRemote/Posix.swift` (Posix.openLock)

The app starts other processes (the relaunch helper among them). A child that inherited the lock file would hold the lock after the app died, and the next launch would refuse with alreadyRunning until that child ended. The lock is opened with `O_CLOEXEC` in the same call, so no fork can come between the open and the flag. Sockets, accepted connections and received descriptors are marked right after the call that makes them (Darwin has no `SOCK_CLOEXEC` or `MSG_CMSG_CLOEXEC`); a child started in that moment holds a connection or a file open, not the lock.

### D5. Buffers in both directions are bounded

Where: `Sources/AwaazRemote/LineSocket.swift` (LineSocket.outboxLimit)

A client that stops reading would make the server keep every event it could not send. Past 1 MiB waiting, the server closes the connection, which cancels its request. The client's own event stream holds at most 1024 events a caller has not taken; past that it closes the connection and ends with tooManyEvents, rather than drop events silently.

### D6. Connect stays a blocking call

Where: `Sources/AwaazRemote/Posix.swift` (Posix.connect)

A reviewer asked whether `connect` blocks when the server's accept backlog is full. Measured 2026-11-29 on macOS 27 with a listener that never accepts: with a backlog of 1 and of 16, the connect past the backlog returned ECONNREFUSED in 0.007 to 0.010 ms, and each one before it connected in 0.002 to 0.013 ms. A Unix stream connect on macOS never waits for the backlog, so it needs no non-blocking dance; a full backlog reads as notRunning, which the server's eager accept makes rare.

### D7. A failure reason a client does not know reads as internal

Where: `Sources/AwaazRemote/Wire.swift` (Wire.Coded.init)

A newer app may end a request with a reason this client has never heard of, as `unsupportedLocale` was added after the first version 1 clients. Decoding it strictly would make the whole event unreadable, and the client would report that it and Awaaz do not understand each other. A reason it does not know reads as `internal`, so an older client still ends the request as a plain failure, exit code 1, with the line every client knows. A new reason so never needs a new protocol version.

