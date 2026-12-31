# ADR 0015: Outside API

Status: accepted.

Context: How other programs on the Mac ask the running app to hear a file or read its meetings: the `AwaazRemote` library (JSON lines over a Unix domain socket, its server and client) and the `awaaz` command. The app's side (the setting, the door, hearing a file) is in ADR 0010 D99 to D101 and ADR 0001 D66 to D68. Each decision below carries a pointer, `ADR 0015 Dn`, beside the code it governs.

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

Where: `Sources/AwaazRemote/LineSocket.swift` (LineSocket.outboxLimit, LineSocket.hold), `Sources/AwaazRemote/RemoteClient.swift` (RemoteClient.heldEvents)

A client that stops reading would make the server keep every event it could not send. Past 8 MiB waiting, the server closes the connection, which cancels its request. The limit is twice the longest event line a client reads (D8), so the line that ends a request fits behind an update already partly sent, and a slow reader still gets its transcript; at 1 MiB a long live request that ended behind a partly sent update and the newest one held three copies of its text, and its finished line could be refused. A live update does not count against a slow client: it replaces an update still waiting unsent (D9). The client never drops an event or closes on a slow caller: once 1024 events wait that its caller has not taken, it stops reading the socket (`LineSocket.hold`) and starts again when half of them are taken, so the server's outbox fills instead and the whole chain moves at the caller's pace. It used to close the connection with tooManyEvents at 1024, which a meeting of 20,000 lines read (D15) hit whenever the caller's task ran a moment behind the socket's queue, as under a full test run.

### D6. Connect stays a blocking call

Where: `Sources/AwaazRemote/Posix.swift` (Posix.connect)

A reviewer asked whether `connect` blocks when the server's accept backlog is full. Measured 2026-11-29 on macOS 27 with a listener that never accepts: with a backlog of 1 and of 16, the connect past the backlog returned ECONNREFUSED in 0.007 to 0.010 ms, and each one before it connected in 0.002 to 0.013 ms. A Unix stream connect on macOS never waits for the backlog, so it needs no non-blocking dance; a full backlog reads as notRunning, which the server's eager accept makes rare.

### D7. A failure reason a client does not know reads as internal

Where: `Sources/AwaazRemote/Wire.swift` (Wire.Message.init)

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

### D13. A request the app cut off exits as busy, not as Control-C

Where: `Sources/AwaazCommand/Session.swift` (Session.run)

The wire ends a client's own cancel, a press that took the recognizer back (D67 of ADR 0001) and a meeting's end that took it back (D75 of ADR 0001) all as `failed` with reason `cancelled`, but the command knows whether it sent a cancel. A cancel it did not send can only be the app's, so it exits 5, busy, and says to try again when the take or the meeting's end is done; a script retries it as it retries a busy answer, and only Control-C exits 130.

### D14. Meetings are read only behind Read takes and meetings, through one access check

Where: `Sources/AwaazRemote/RemoteServer.swift` (RemoteServer.read), `Sources/Awaaz/App/AppHearing.swift` (AppHearing.allows), `Sources/Awaaz/App/MeetingReply.swift`

The store is sealed with a key the Secure Enclave keeps for the app, so no other program can read a meeting; `awaaz meetings` asks the running app instead, and the key never leaves it. Meeting text is more private than a file the caller already holds, so reading it has its own switch, Read takes and meetings, apart from Hear audio files (D18): the socket answers only the person's own user (D3) in a folder only they can open, but turning on hearing files must not also hand every transcript to whatever runs as them. A request only reads (nothing is written to the store and no text is logged). The server asks the app `allows(_:)` with what a request does before serving it, and the app answers from that kind's switch, so each new kind adds a case and no handler decides for itself. A request is refused as `failed` with reason `off`, which `awaaz` prints naming the switch; with every switch off there is no socket at all and `awaaz` says the same as not running. The store is read in a `@concurrent` function, never on the main actor, and the Markdown comes from `MeetingConversation.markdown()`, the one owner the Meetings page's Copy as Markdown also calls.

### D15. A read's answer is fed one event a line as the client reads, ended by done

Where: `Sources/AwaazRemote/LineSocket.swift` (LineSocket.write(answer:accepted:drained:), LineSocket.refill), `Sources/AwaazRemote/Reply.swift` (Reply.pieceLimit)

A meeting has no length limit, so one line carrying a whole meeting could pass the client's 4 MiB line limit (D8), and writing every line of a long one at once could pass the 8 MiB outbox (D5) and close the connection. A read's answer is a list of events, each sent as its own line, ended by `done`: a meeting list sends one `meeting` per meeting, a meeting's lines one `line` per line, and Markdown or any long text goes as `text` pieces of at most 16 KiB, cut only between characters, which join with nothing between them. A piece of 16 KiB needs at most 96 KiB as JSON, and a stored line is one piece of speech a few seconds long, so every line stays far under D8's limit whatever the meeting's length. The app encodes the whole answer off the socket's queue and hands it to the connection, which holds one answer at a time (D16) and moves its lines into the outbox only while less than 64 KiB waits unsent there. The answer counts against D5's 8 MiB limit together with the outbox, and a connection whose answer would pass it is closed. A generated three-hour meeting of 2,700 lines is 590 KB as lines and 290 KB as Markdown, 7% and 4% of the limit; the largest E2E fixture meeting is 1.6 KB. A failure ends a read with `failed` and no `done`. The next step, if meetings ever near the limit, is to read pages from the store as the socket drains instead of the whole answer at once.

### D16. One request at a time per connection, and no connection hogs the server

Where: `Sources/AwaazRemote/RemoteServer.swift` (RemoteServer.State.claim, RemoteServer.reply, RemoteServer.cancel), `Sources/AwaazRemote/LineSocket.swift` (LineSocket.write(answer:), LineSocket.cancelAnswer, LineSocket.flush, LineSocket.drain, LineSocket.turnLimit)

A connection has one request slot, which a transcribe or a read claims with a token and only that token frees: a transcribe when its ending is sent, a read when everything queued behind its answer has moved into the outbox, or at once when it is cancelled before its answer is handed over. Before this, a transcribe sent behind a read on one connection was stored over the read's task and the read's end cleared it, so a later cancel or disconnect stopped nothing and the recognizer could stay held for the two hours a file may run; its events also landed inside the read's lines. A request on a busy connection is answered `busy`, and while a read's answer has not been handed over every reply to that connection (busy, status, a rejection) waits and goes after its `done`; once handed over, a reply queues behind the answer. The hand-over runs on the socket's queue, where the server's reader also handles a cancel: it checks the read's token there and loads the answer in the same turn, so a cancel comes wholly before it (the answer is dropped and the read ends `failed cancelled` with the waiting replies after it) or wholly after it. When the hand-over checked the token on the task and loaded the answer in a later turn, a cancel between the two freed the slot and sent `failed cancelled`, and then the whole answer and its `done` went out after it, where the next read's client took them for its own. The socket marks which queued lines are the answer's, both those still waiting to move into the outbox and those already in it, and a cancel after the hand-over replaces every answer line not yet started on the socket with `failed cancelled`, keeping the replies queued behind them; a line partly written finishes first, so the client never gets half a line. A cancel that once emptied the whole queue threw those replies away, and a client that had asked for a status waited forever; one that dropped only the lines still waiting outside the outbox let up to 64 KiB and one line of up to 4 MiB through, `done` among them, so a slow reader got the whole meeting after its cancel. A cancel that comes once the answer's last line has started on the socket changes nothing, and the read ends with `done`. Because the slot is held until the cancel's ending has left the queue, a request the server reads in the same turn as a late cancel is answered `busy` after `failed cancelled`. One that arrives in a later read, after a flush turn has moved the ending into the outbox, finds the slot free and is answered as usual, behind the ending; a client waits for a read's last event before its next request. The test that pins `busy` sends the cancel and the read in one write, so the server reads both in one turn: sent as two writes, the server read them in separate turns in 2 of 37 runs of the suite on 2026-12-07 with every core busy, and on CI runners the same day. Control-C on `awaaz meetings` keeps its default action: the command exits at once and the server, seeing the connection close, cancels the read, so only `transcribe` catches the signal to send `cancel`. The answer's place at the front of the queue is asserted where it is queued. The server's `handing` hook, empty in the app, lets a test hold a read between building its answer and handing it over. Every connection shares the server's queue, and a client that read as fast as the server wrote kept one flush writing its whole answer, 5 MB of 20,000 lines, before the queue read anything else: a cancel on that connection arrived after `done`, and every other connection waited. A flush now writes at most 256 KiB, then gives the queue back and carries on in a new turn. Reading is bounded the same way: a socket reads at most 256 KiB in one turn and its read source fires again for the rest. The client read a fast server's whole 5 MB answer in one turn on the queue it also writes from, so its own cancel left only after the last line had arrived, and its hold at 1024 events (D5) took effect only after the turn ended. Only a read's answer holds the replies behind it: a status is answered once the app has said how it is, from a task of its own, while a line that cannot be read is rejected at once, so replies to requests sent back to back on one connection can come in either order. The wire carries no request id, so a client reads a request's last event before it sends another request that is answered, as the command does with its one request (ADR 0013 D394). A cancel is the exception, sent while the request it stops runs, and a Meet signal gets no reply unless it is refused, so the Meet helper sends its signals without waiting.

### D17. A terminal never gets a control character from meeting text

Where: `Sources/AwaazCore/Printable.swift` (Printable.cleaned, Printable.hides), `Sources/AwaazCommand/Answer.swift` (Answer.escaped), `Sources/AwaazCommand/Session.swift` (Session.writeJSON)

Meeting titles, names and lines come from a call and from what a person typed, so they can hold an escape sequence that would retitle or rewrite a terminal. `awaaz meetings list` always prints titles with control characters (Unicode Cc, including ESC, BEL and the C1 range) every format character (Unicode Cf, which holds the direction overrides and marks such as U+202E and U+200E, the zero-width space U+200B, the word joiner U+2060, the byte order mark U+FEFF and the invisible tag characters from U+E0000) and the line and paragraph separators (U+2028, U+2029) as U+FFFD, and newlines as spaces. `awaaz meetings show` does the same to its Markdown, keeping newlines and tabs, only when standard output is a terminal, so piped output stays exactly what Copy as Markdown gives. Only the non-joiner and joiner (U+200C, U+200D) stay, so emoji and scripts such as Devanagari and Persian print whole. The line and paragraph separators once stayed too, and a caller's name holding one broke its Recent requests row and VoiceOver label in two; the other format characters can hide text or make two names look alike. A flag drawn with tag characters, such as a subdivision flag, prints as its base flag and replacement characters. `awaaz transcribe` prints its text and live line the same way on a terminal. Every `--json` output (`meetings`, `status`, `transcribe`) goes through one writer, `Session.writeJSON`, which writes every character the terminal output replaces as a `\uXXXX` escape, always; the wire's bytes are unchanged for other clients: `JSONEncoder` escapes only U+0000 to U+001F, so DEL, the C1 range and the direction overrides went out raw, and an escape is lossless for any JSON reader and safe on a terminal, so JSON needs no terminal check.

### D18. Every kind of request is checked against its own switch where it is served

Where: `Sources/AwaazRemote/RemoteServer.swift` (RemoteServer.transcribe, RemoteServer.read), `Sources/AwaazRemote/Ask.swift` (Ask.What.access), `Sources/AwaazCommand/Outcome.swift` (Outcome.off)

A transcribe used to be served whenever the socket was open, because the socket existed only while its one switch was on. With a switch per kind the socket can be open for reading meetings while hearing files is off, so the server asks the app about every request that needs a switch, the transcribe included, after it claims the connection's slot and before the hearing starts; refused, the request ends `failed` with reason `off` and the slot and recognizer are free at once. Each request maps to exactly one kind in `Ask.What.access`, a switch over every case, so a new request cannot compile without one. The wire keeps reason `off` and adds no field: a client knows what it asked for, and `awaaz` names the switch of its own request, so an older command or a script reading `reason` keeps working.

### D19. The caller is the program that ran the command, as the socket tells it

Where: `Sources/AwaazRemote/Posix.swift` (Posix.caller(of:))

Recent requests name who asked. At accept the server reads the peer's process id from the socket (`LOCAL_PEERPID`; the peer is the same user, D3) and its name with `proc_pidinfo`, once per connection, before any line is read, so a program that exits quickly is still named. When the peer is the `awaaz` command itself, every request would read as awaaz, so the name is that of the command's parent, the shell, script or agent that ran it. Above the command, known shells and launchers (sh, bash, zsh, fish, dash, login, env) are walked past too, so a request an agent makes through a shell names the agent, not the shell. When the socket cannot tell, the caller is unknown and the list says a program. The name is what the process calls itself, and any program can call itself anything, so it can be spoofed: it informs the person and decides nothing, and no switch or check reads it. Since it comes from another program, it is cleaned as meeting text is for a terminal (D17, `Printable.cleaned`) before Settings shows it, so a control character or direction override cannot rearrange the row. It is shown only in Settings for this session and never logged or stored.

### D20. Turning a switch off stops what is running under it

Where: `Sources/AwaazRemote/RemoteServer.swift` (RemoteServer.revoke), `Sources/Awaaz/App/RemoteDoor.swift` (RemoteDoor.allowed)

A request's switch is checked once, as it starts (D18). With one switch, turning it off stopped the server, which ended every connection; with a switch per kind the socket stays open while another switch is on, so a slow reader would keep receiving meeting text, a store read allowed just before the switch went off would still be sent, and a two-hour transcribe would run on with Hear audio files off. So the door hands the server the kinds that went from on to off, and the server ends each running request of those kinds with `failed` `off`, as a cancel ends it (D16): a read not yet handed over is dropped and its waiting replies follow the `off`; a read already handed over has its lines still queued replaced by `off`, keeping replies queued behind them; a transcribe's task is cancelled, which frees the recognizer, and its ending is `off`, not `cancelled`. A live update the recognizer sends after the revoke, before its task sees the cancel, is dropped: each update is checked on the server's queue against the request's token and its revoked mark before it is queued, since the revoke runs on that queue too. Lines already started on the socket cannot be taken back, and D16 says how the answer's other lines are dropped. A request that claims its slot after the switch went off is refused by its own check, because the app's settings change before the door tells the server, and the slot is claimed before the check, so no request falls between the two.

### D21. Stopping the server ends running requests with off and lets those lines leave

Where: `Sources/AwaazRemote/RemoteServer.swift` (RemoteServer.stop), `Sources/AwaazRemote/LineSocket.swift` (LineSocket.finish, LineSocket.finishLimit)

Turning the last switch off revokes its kinds (D20) and stops the server. The two ran apart: the revoke ran on the server's queue while the stop cleared the connections and closed them at once, so a revoke that came after the clear found nothing to end, and one that came before had its `off` dropped with the rest of the queue; a slow reader saw the connection close and no reason. Now the stop itself ends every running request with `failed` `off` on the queue, the way the revoke does, skipping a read the revoke already ended, and then finishes each connection instead of closing it: it stops reading, takes no new line, and closes once its queued lines have left, or after one second, whichever is first, so a reader that stopped reading cannot keep a connection of a stopped server open. The one second is the only timer the remote code runs, and only once per connection while the server stops. A transcribe's own ending, which comes after the stop, is dropped, so its `off` is the last line.

### D22. The helper serves only the Meet extension's origin, named once

Where: `Sources/AwaazCommand/MeetHost.swift` (MeetHost.extensionID, MeetHost.serve, MeetHost.manifest)

A browser starts a native messaging host with the calling extension's origin as its first argument, and only for an origin the host's manifest lists. The id comes from the extension's fixed public key (Extensions/meet, ADR 0018), so it is the same wherever the folder is loaded from. It is written once, in `MeetHost.extensionID`; `awaaz meet-manifest` prints the manifest from it, with the path of the helper that printed it, and the helper refuses to read anything when started for any other origin (exit 2). The browser's own check and the helper's agree because both come from the one constant.

### D23. A Meet message is checked whole before it is relayed

Where: `Sources/AwaazRemote/MeetSignal.swift` (MeetSignal), `Sources/AwaazCommand/NativeFrames.swift` (NativeFrames.limit), `Sources/AwaazRemote/Wire.swift` (Wire.decode)

The helper reads what a web page fed to an extension, so every message is held to the shape the extension's README promises, and one that is not is dropped without an answer: a frame over 64 KB (the server's request line limit, D8) is skipped without being held, and so is a frame or line that is not valid UTF-8 or holds a zero byte (JSONDecoder would otherwise guess UTF-16 or UTF-32 from the first bytes and read a roster sent in either, found by review on 2026-12-07; ASCII sent as UTF-16 without a byte order mark is valid UTF-8 apart from its zero bytes, which JSON never carries raw), and so is anything that is not a JSON object of a known `type` with its fields of the right kind. A name is 1 to 200 characters with no space at either end and no control, format or separator characters, so no name can carry a newline into a line or reorder text (D12); a roster has at most 1000 names, the most Meet admits to one call; a code is up to 64 letters, digits, hyphens and underscores; a time is a whole number of milliseconds from 1970 to 2100. Keys the extension may add later are ignored, so a newer extension still sends names. The server checks a `meet` line by the same code, since any program the user runs can send one, and answers a line that fails it `unreadableLine`. The names are never logged, by the helper or the app.

### D24. A connection that sent Meet signals ends its call when it goes

Where: `Sources/AwaazRemote/RemoteServer.swift` (RemoteServer.Peer.end)

Each connection that sends Meet signals is one call, and the app holds what it said until the call is left. If the helper dies, the browser quits or the app stops the server before `left` arrives, the server hands the app `left` itself, so no call stays open in the app and no speaking turn stays open forever. The helper also sends `left` when its input ends without one, as the extension's README asks.

### D25. Meet signals reach the app in the order sent, and a flood closes the connection

Where: `Sources/AwaazRemote/RemoteServer.swift` (RemoteServer.meetBacklog, RemoteServer.meetBudget, RemoteServer.meet)

A speaking mark means something only beside the marks around it, so the signals of one connection go through one stream that a single task hands to the app in order, never a task per line, which could run them out of order. At most 1024 signals of one connection, and 4096 across all connections, may wait for the app; a client that gets that far ahead is not the extension, which sends a few a second, and its connection is closed. A signal is counted when it is queued and uncounted when the task takes it to hand to the app, both under the server's lock, so the count is always the live queue: an earlier version kept the room the stream reported at the last queueing, which went stale once a burst drained, so the next ordinary signal closed the connection and the reconnect split the call (found by review on 2026-12-07). One place in the stream is always kept free, so the `left` that closing hands the app (D24) still fits.

### D26. The helper keeps the roster and mute and sends them again on a new connection

Where: `Sources/AwaazCommand/MeetHost.swift` (MeetHost.run, MeetHost.connect), `Sources/AwaazRemote/RemoteClient.swift` (RemoteClient.offer)

The extension sends the roster on joining and then only when it changes, and the mute only when it toggles. If Awaaz was not running, or Names from Meet was off, when the call began, those first messages found no socket and were dropped, and the app would know no names until someone joined or left. So the helper keeps the last roster and mute and sends them first on every new connection. It connects again when a message comes and finds no open connection, and also as soon as its connection closes, since the app closes it on purpose when Names from Meet turns on (D29): waiting for the next message lost that message, because the helper only learned of the close when its reply task saw it, and anything sent in between went to a shut socket (found by review on 2026-12-07). `offer` now says when the socket is already closed, so a message is sent again on a new connection instead. A close followed by a failed or immediately closed reconnect waits for the next message, so a gone app cannot make the helper spin. Connecting never happens on a timer. The helper's reply task writes the app's replies to stdout with a blocking write; a browser that stops reading them stalls that task, which only delays noticing a close. Speaking marks are not kept: a mark from before the app listened has no meeting to belong to.

### D27. Any program the person runs may speak for a Meet call

Where: `Sources/AwaazRemote/RemoteServer.swift` (RemoteServer.acceptAll), `Sources/Awaaz/Meetings/MeetCalls.swift` (MeetCalls)

Two connections can name the same meeting code, and the app takes the roster from whichever spoke last (ADR 0017 D38), so a second program could supply a call's names. Decided 2026-12-07: the trust boundary for Meet signals is the one this record already draws for every request, the person's own user (the socket is 0600 in a folder only they can open, D2, and the server checks the peer's user id, D3). A program running as the person can already read the meetings, transcribe their audio and drive their browser, so checking which program sent a roster would add no protection, and there is no per-connection authentication. What the server does bound is how much any one sender, or all of them together, can make the app hold (D25).

### D28. The helper drops what the socket cannot take and gives the app two seconds after left

Where: `Sources/AwaazCommand/MeetHost.swift` (MeetHost.relay, MeetHost.run, MeetHost.drainLimit), `Sources/AwaazRemote/RemoteClient.swift` (RemoteClient.offer, RemoteClient.finish)

The helper relays with `offer`, which drops a message when the connection already holds 8 MiB unsent rather than closing it: an app that stops reading for a while should lose some speaking marks, not split the call into two connections. After `left` it finishes the connection the way a stopping server does (D21): it stops reading and closes once what it sent has left, or after two seconds, then exits, so an app that stopped reading cannot keep a helper process alive for the browser's lifetime. The two seconds is the helper's only timer, runs once per call at its end, and is injected in tests. Connecting stays a blocking call, as D6 measured that a Unix connect on macOS never waits.

### D29. Names from Meet is checked once per connection and kept current by closing it

Where: `Sources/AwaazRemote/RemoteServer.swift` (RemoteServer.Permit, RemoteServer.openCall, RemoteServer.revoke, RemoteServer.grant), `Sources/Awaaz/App/RemoteDoor.swift` (RemoteDoor.allowed), `Sources/AwaazRemote/Ask.swift` (Ask.What.meetCall)

A Meet connection sends a few signals a second for an hour, and every check of a switch is noted in Recent requests (ADR 0010 D105), so its switch is asked once, as the connection's first signal arrives, and that one answer serves the whole connection: allowed, its signals reach the app in order (D25); refused, each is answered `off`. The switch can change mid-call, so the answer lives in a small permit object the connection's task and the switch changes share, read for every signal, and the connection is closed when the answer goes stale. Turning Names from Meet off marks every Meet connection refused at once and closes it, as the revoke does for running requests (D20): a signal already queued is not handed over even if the switch comes back on before the task reaches it, and only the `left` that ends a call the app was allowed to hear still is. An answer that comes back after the switch went off changes nothing: the permit stays refused, so none of the call's signals reach the app, and as the app never heard the call its `left` is not owed either (a test that assumed the check always answers before the switch goes off hung under load on 2026-12-08). The app itself also drops any signal that arrives while the switch is off and ends its records at once (ADR 0010 D106). Turning it on closes every refused Meet connection, so its helper connects again at once and sends the call's roster and mute first (D26); left open, it would stay refused for the rest of the call. A connection whose ask is still in flight is not closed then, as an answer of allowed would lose its call's turns to a new record; it is marked, and closed only if its answer comes back refused (both races found by review on 2026-12-07). Closing rather than asking for each signal keeps Recent requests to one line per call.


### D30. The helper says when it has handled each step, so a test can wait for it

Where: `Sources/AwaazCommand/MeetHost.swift` (MeetHost.handled), `Tests/AwaazRemoteTests/MeetHostTests.swift` (MeetHostTests.theRosterAndMuteAreSentAgainWhenTheAppComesUpMidCall)

The helper reads frames on one task and handles them, connecting and sending, on another, so knowing that it has read a frame says nothing about whether it has acted on it. The test of an app that comes up mid call started the app's socket once the reader had asked for more input, while the handler could still be on the earlier frames; when it was, the late `stopped` for the earlier speaker connected first and arrived ahead of the expected signals (run 47997381804; starting the socket straight after the frames fails the same two checks every time). Nothing was lost: every signal still reached the app. `handled` is called after each step, does nothing in the app, and the test waits for it once per frame before it starts the socket.
