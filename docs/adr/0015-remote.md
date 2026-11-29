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

A client that stops reading would make the server keep every event it could not send. Past 8 MiB waiting, the server closes the connection, which cancels its request. The limit is twice the longest event line a client reads (D8), so the line that ends a request fits behind an update already partly sent, and a slow reader still gets its transcript; at 1 MiB a long live request that ended behind a partly sent update and the newest one held three copies of its text, and its finished line could be refused. A live update does not count against a slow client: it replaces an update still waiting unsent (D9). The client's own event stream holds at most 1024 events a caller has not taken; past that it closes the connection and ends with tooManyEvents, rather than drop events silently.

### D6. Connect stays a blocking call

Where: `Sources/AwaazRemote/Posix.swift` (Posix.connect)

A reviewer asked whether `connect` blocks when the server's accept backlog is full. Measured 2026-11-29 on macOS 27 with a listener that never accepts: with a backlog of 1 and of 16, the connect past the backlog returned ECONNREFUSED in 0.007 to 0.010 ms, and each one before it connected in 0.002 to 0.013 ms. A Unix stream connect on macOS never waits for the backlog, so it needs no non-blocking dance; a full backlog reads as notRunning, which the server's eager accept makes rare.

### D7. A failure reason a client does not know reads as internal

Where: `Sources/AwaazRemote/Wire.swift` (Wire.Coded.init)

A newer app may end a request with a reason this client has never heard of, as `unsupportedLocale` was added after the first version 1 clients. Decoding it strictly would make the whole event unreadable, and the client would report that it and Awaaz do not understand each other. A reason it does not know reads as `internal`, so an older client still ends the request as a plain failure, exit code 1, with the line every client knows. A new reason so never needs a new protocol version.

### D8. Each side bounds the lines it reads by what the other may send

Where: `Sources/AwaazRemote/LineSocket.swift` (LineSocket.requestLineLimit, LineSocket.eventLineLimit)

The server reads lines from any program the user runs, and a request is a few dozen bytes, so it refuses a line over 64 KB rather than hold what a peer sends without a newline. The client reads lines from the app it chose, and an event carries the whole transcript in one line: with the old 64 KB limit on both sides a file of about 11,000 words made the finished line too long, and the client lost a transcript the app had heard. The client's limit is 4 MiB. Two hours of audio (D69 of ADR 0001) at a fast 200 words a minute is 24,000 words, about 145 KB at the 6 bytes a word measured above, and a script outside ASCII takes at most three times that, so the limit is over nine times the longest transcript and only stops a peer that never ends a line. The server's outbox is sized from it (D5).

### D9. The newest live update, or the end, replaces an update not yet sent

Where: `Sources/AwaazRemote/LineSocket.swift` (LineSocket.write)

Each update carries all the text so far and replaces the one before it, so an update still waiting unsent is worthless once a newer one comes. Queuing them all grew what a slow reader made the server hold with the square of the text's length, and a long live request into a reader that kept up only now and then passed the 1 MiB limit and was dropped. An update replaces the last item in the outbox only when that item is an update none of whose bytes has gone out yet, so the line on the wire is never cut. The line that ends the request (`finished` or `failed`) replaces such an update too, since `finished` carries the whole text, but is never replaced itself, and neither is an answer to another request on the connection. An update that carries a descriptor is never replaceable, so a replaced item never holds an open file.

### D10. Descriptors without a line close the connection past four

Where: `Sources/AwaazRemote/LineSocket.swift` (LineSocket.drain)

A descriptor that arrives is kept for the line it came with, and a line that has not ended yet keeps collecting them. A client that sent descriptors and never a newline could make the app hold every one of them and run it out of descriptors. More than four waiting for one line is never a request (a transcribe carries exactly one), so the connection is closed and every one of them with it.

### D11. A connection's descriptor closes after all its sources have cancelled

Where: `Sources/AwaazRemote/LineSocket.swift` (LineSocket.shut)

Dispatch requires every source on a descriptor to finish cancelling before the descriptor is closed; closing it sooner lets its number be reused while a source still watches it. A connection has a read source and, while its outbox waits, a write source, each cancelled in its own time, and the read source's cancel handler used to close the descriptor while the write source could still be live. Each source enters a group when it is made and leaves it from its cancel handler, and the descriptor closes when the group empties.

### D12. A live line never wraps

Where: `Sources/AwaazCommand/LiveLine.swift` (LiveLine.fitting)

`--live` redraws the text in place with a carriage return and a clear of the line, which reaches only the row the cursor is on; once the text wrapped past one row, every redraw left the rows above it, and the screen filled with copies. The live line so shows only the end of the text that fits in one row less a column, behind `...` when the row has room for more than it, with newlines, control and format characters as spaces (a format character such as U+202E would reorder the rest of the row). Any character outside ASCII counts as two columns, so a wide one can never push the line onto a second row; the finished text prints whole.

### D13. A request a take cut off exits as busy, not as Control-C

Where: `Sources/AwaazCommand/Session.swift` (Session.run)

The wire ends both a client's own cancel and a press that took the recognizer back (D67 of ADR 0001) as `failed` with reason `cancelled`, but the command knows whether it sent a cancel. A cancel it did not send can only be the app's, so it exits 5, busy, and says to try again when the take ends; a script retries it as it retries a busy answer, and only Control-C exits 130.
