# Asking Awaaz from other apps

Any script, agent or app on your Mac can ask the running Awaaz to hear an audio file with the models it already has loaded and get the text back, or read the meetings it recorded. Nothing leaves the Mac: the request travels over a Unix domain socket in Awaaz's own data folder, a file only your user can open, not a network port. Each kind of request has its own switch, and every one is off until you turn it on.

## Turn it on

Open Awaaz, then Settings, General, and under **Other apps** turn on the kinds of request you want to allow:

- **Hear audio files** lets programs send an audio file and get its text (`awaaz transcribe`).
- **Read takes and meetings** lets programs list your meetings and read every word of them (`awaaz meetings`).

Turning on one never allows the other: a program that may hear files cannot read your meetings. No switch lets a program read your snippets back, take audio out of Awaaz or delete anything, and no request can turn a switch on. The switches are kept in Awaaz's preferences, though, so a program running as you can still edit those and relaunch Awaaz with a switch on; they will move into Awaaz's sealed store. Turning a switch off ends a request of that kind that is still running, with `failed` reason `off`, also when it is the last switch and the socket goes away: the `off` is sent before the connection closes. If you had the earlier single switch, Let other apps use awaaz, on, Awaaz now starts with Hear audio files on and Read takes and meetings off.

While at least one switch is on, Awaaz makes `remote.sock` in its data folder (`~/Library/Application Support/Awaaz`, or `~/Library/Application Support/Awaaz Dev` for the development build, Awaaz Dev) and listens there. Turn every switch off and the socket is gone. The switches survive a restart. Beside the socket, `remote.sock.lock` stays in the folder for good: its lock keeps two copies of the app from listening on one socket. Quitting Awaaz leaves `remote.sock` behind, answering no one (a command finds it not running, exit code 3), until the next launch replaces it.

The command ships inside the app at `Awaaz.app/Contents/Helpers/awaaz` and finds the socket of the app it sits in, so the copy inside Awaaz Dev.app talks only to Awaaz Dev. To call it by name, link it onto your path:

```sh
ln -s /Applications/Awaaz.app/Contents/Helpers/awaaz /usr/local/bin/awaaz
```

## Commands

`awaaz status [--json]` says whether Awaaz is reachable, its version, whether its English models are ready, and whether a take or another request holds the recognizer.

```console
$ awaaz status
Awaaz 0.1.0, protocol 1: English models ready, idle
$ awaaz status --json
{"app":"0.1.0","english":"ready","take":false,"type":"status","v":1}
```

`awaaz transcribe <file> [--raw] [--locale <id>] [--live] [--json]` opens an audio file (any format macOS reads: wav, aiff, m4a, mp3, caf), hands the open file to Awaaz, and prints the text. Awaaz never opens a path itself, so it can hear only a file you could open. By default the text goes through your dictionary words, replacements and spoken commands as a take's does, but never expands snippets, so no program can read your snippets back by playing their triggers; `--raw` prints what the recognizer heard. `--locale en-US` picks the language, otherwise Awaaz uses its own. Awaaz hears English with its own models, and another language only when macOS has a speech model for it installed; any other locale ends with `Awaaz cannot hear fr-FR on this Mac.` Awaaz hears files up to two hours long; a longer one ends with `This file is longer than the 2 hours Awaaz hears in one request.` `--live` redraws the end of the text on one line as it is heard when the output is a terminal; with `--json` every event is one JSON line, and a file the command itself cannot open is one `failed` line with reason `fileUnreadable` too. Press Control-C to cancel: the request stops at once, and Awaaz is free for the next take or request within about a tenth of a second (on a 265 s file, Control-C ended the command in 13 to 62 ms and Awaaz was idle again within 82 ms; measured on Awaaz Dev, 2026-11-29).

```console
$ say -o hello.aiff "Testing one two three"
$ awaaz transcribe hello.aiff
Testing 123
$ awaaz transcribe hello.aiff --live --json
{"text":"Testing 123","type":"update","v":1}
{"engine":"parakeet","heard":1.497625,"text":"Testing 123","type":"finished","v":1}
```

The models stay loaded in the app, so a short file comes back in 0.1 to 0.2 s, where `Awaaz.app/Contents/MacOS/Awaaz --transcribe <file>` starts a second process that loads them first and takes about 0.9 s.

`--socket <path>` before or after the command connects to another socket, for a copy of `awaaz` outside the app.

`awaaz meetings list [--limit <n>] [--json]` lists recent meetings, newest first, 20 unless `--limit` says otherwise: each one's id, start time, length in minutes, state (`recording`, `sorting`, `ready` or `interrupted`), number of lines and title (or the call app's name). `awaaz meetings show <id|last> [--json]` prints one meeting, `last` being the one that started last, as exactly the Markdown that Copy as Markdown on the Meetings page gives, each piece as it arrives. On a terminal, control characters and direction overrides in meeting text print as U+FFFD, so a title cannot rewrite your terminal; piped, the Markdown is byte for byte what the page copies. With `--json` those characters are always written as `\uXXXX` escapes, which any JSON reader turns back into the same text; this holds for every `--json` output, `status` and `transcribe` included, and `transcribe` text on a terminal is cleaned the same way. Control-C ends a meetings command at once, and Awaaz stops the read when the connection closes. An Awaaz older than the command answers a meetings request with `The running Awaaz is older than this awaaz command; update Awaaz.` With `--json`, `list` prints one JSON array and `show` one JSON object: the meeting's fields, `marks` (the moments you marked, in seconds from the start) and `lines`, each with `start` and `end` in seconds from the meeting's start, `track` (`you` for your microphone, `them` for the call), `speaker` (the name the Meetings page shows, such as You, Priya, Speaker 2 or Them), `speakerID` once the voices are sorted, `text`, and the `marks` made while it was said. The store's key never leaves Awaaz: the running app reads the meetings for the command, never writes to them and never logs their text.

```console
$ awaaz meetings list
E2E00000-0000-4000-9000-000000000001  2026-12-04 14:00:00  24 min  ready  8 lines  Safari call
E2E00000-0000-4000-9000-000000000002  2026-12-03 10:30:00  8 min  ready  5 lines  FaceTime call
$ awaaz meetings show last --json | jq -r '.lines[] | "\(.start)\t\(.speaker)\t\(.text)"'
4	You	Hi both, can you hear me all right?
8	Priya	Loud and clear. Shall we start with the release date?
```

A request never pastes, never reads the app in front and never saves a take. If you press the dictation key while a request runs, your take wins: the request ends and the take goes ahead, and `awaaz` exits 5 as for busy, so a script can try again later. A request that arrives while a take runs is answered busy at once.

## Recent requests

Under the switches, **Recent requests** lists each request another program made since Awaaz opened, newest first, up to 20: the program that sent it (for `awaaz`, the shell, script or agent that ran it; a program when Awaaz cannot tell), what it asked for in a few words (Hear a file, List meetings, Read a meeting), when, and whether it was refused because its switch was off. The program's name is what that program calls itself, so it can be faked; it is there to inform you and decides nothing. It never shows what was read or heard, and it is kept only in memory: quitting Awaaz clears it, and nothing of it is written to disk or logged. A status or cancel request needs no switch and is not listed. While any switch is on, a status tells any program running as you whether a take or a recording holds the recognizer, which shows when you are dictating, though never what you say.

## Exit codes

| Code | Meaning |
|---|---|
| 0 | done |
| 1 | the file could not be opened or heard, is longer than two hours, Awaaz cannot hear the locale asked for, the meeting asked for is not stored, or something else failed |
| 2 | usage: the arguments were wrong, or `awaaz` is outside the app and has no `--socket` |
| 3 | Awaaz is not reachable: not running, or every switch under Other apps is off |
| 4 | Awaaz answered that the switch for this request is off, such as Read takes and meetings for `awaaz meetings` while only Hear audio files is on; the command names the switch, for example `Read takes and meetings is off in Awaaz Settings, General, Other apps.` |
| 5 | busy with a take or another request, or a take began while the request ran and cut it off; try again when it ends |
| 6 | the models are still preparing: for a few seconds after Awaaz starts, or while it downloads them; try again shortly |
| 130 | cancelled with Control-C |

Each failure also prints one plain line on stderr; a usage error (exit code 2) prints the usage instead. When the command cannot open the file it names the file and says why, for example `awaaz could not open /tmp/memo.m4a: it does not exist.`, and Awaaz is never asked. Failures before Awaaz is reached for any other reason (exit codes 2 and 3) print only that line, even with `--json`.

## The protocol

One JSON object per line in each direction, UTF-8, ending in a newline. Every message carries `v`, the protocol version, now 1. A request line over 64 KB is refused. An event line carries its whole text, and `awaaz` reads event lines up to 4 MiB, over nine times the text two hours of audio makes. The socket is `~/Library/Application Support/Awaaz/remote.sock` for Awaaz and `~/Library/Application Support/Awaaz Dev/remote.sock` for Awaaz Dev. You can drive it by hand with `nc -U`, here talking to Awaaz:

```console
$ nc -U ~/Library/Application\ Support/Awaaz/remote.sock
{"v":1,"type":"status"}
{"app":"0.1.0","english":"ready","take":false,"type":"status","v":1}
```

Keep `nc` open while you wait: Awaaz takes a closed connection as a client that has gone, and drops what it was doing for it. In a pipe, hold the input open, as in `(echo '{"v":1,"type":"status"}'; sleep 1) | nc -U <socket>`. A transcribe needs the open file sent with its line as a descriptor (SCM_RIGHTS), which `nc` cannot do; from Python:

```python
import json, os, socket, sys

path = os.path.expanduser("~/Library/Application Support/Awaaz/remote.sock")
with open(sys.argv[1], "rb") as audio, socket.socket(socket.AF_UNIX) as conn:
    conn.connect(path)
    line = json.dumps({"v": 1, "type": "transcribe", "live": True}) + "\n"
    socket.send_fds(conn, [line.encode()], [audio.fileno()])
    for event in map(json.loads, conn.makefile()):
        if event["type"] == "update":
            print("...", event["text"], file=sys.stderr)
        elif event["type"] == "finished":
            print(event["text"])
            break
        else:
            sys.exit(f"awaaz: {event['type']} {event.get('reason')}")
```

Requests:

```json
{"v":1,"type":"status"}
{"v":1,"type":"transcribe","shaped":true,"live":false,"locale":"en-US"}
{"v":1,"type":"cancel"}
{"v":1,"type":"meetings.list","limit":20}
{"v":1,"type":"meetings.show","id":"last","format":"markdown"}
{"v":1,"type":"meet","signal":"roster","names":["Ada Ode","Rin Kato"],"code":"abc-defg-hij"}
{"v":1,"type":"meet","signal":"speaking","name":"Ada Ode","start":1796406303411}
{"v":1,"type":"meet","signal":"stopped","name":"Ada Ode","end":1796406304213}
{"v":1,"type":"meet","signal":"muted","value":true}
{"v":1,"type":"meet","signal":"left"}
```

A transcribe line carries no path: the audio file goes with it as exactly one open file descriptor in the same `sendmsg` (SCM_RIGHTS), and a line without one is refused as `noFile`. Awaaz reads only through that descriptor and closes it when the request ends. It hears only a regular file: a pipe, socket or other kind of file is answered `unsupportedAudio`. A transcribe line with more than one descriptor is refused as `noFile` and every descriptor it carried is closed; descriptors sent with a status or cancel line are closed unused. `shaped` defaults to true, `live` to false, and `locale` to the app's own. `cancel` stops the request on this connection; closing the connection does too. Either way the hearing stops at the audio in flight, not the end of the file, and the request ends `cancelled`; Awaaz is free again within about a tenth of a second (82 ms at most on a 265 s file, for a cancel and for a killed client alike). A `cancel` with nothing running gets no answer. One connection runs one request at a time.

`meetings.list` asks for the newest `limit` meetings (at least 1). `meetings.show` asks for one meeting by its `id`, or `last`; `format` is `markdown` (the default) for the text Copy as Markdown gives, or `lines` for its fields and lines. A read's answer is one event a line, sent as fast as you read them, and always ends with `done`, so no line grows with the meeting's length: `list` sends a `meeting` event per meeting, `show` with `lines` sends one `meeting` event and then a `line` event per line in time order, and `show` with `markdown` sends `text` events whose `text` you join with nothing between them, each at most 16 KiB. A read that cannot be served ends with `failed` instead and no `done`: `off` when Read takes and meetings is off, `notFound` for a meeting that is not stored. `cancel` stops a read: what was not yet sent is dropped and the read ends `failed` with reason `cancelled`, and replies you asked for before the cancel still come after it. A cancel that arrives once Awaaz has started writing the answer's last line gets no reply, and the read ends with `done`. A connection runs one request at a time: a transcribe or read sent while another runs is answered `busy`, and that answer, like a status asked for meanwhile, comes after the running read's last event (`done`, or `failed cancelled` after a cancel), never inside it. A read sent right after a cancel can still be answered `busy` while the cancelled answer leaves the queue, so wait for a read's last event (`done` or `failed`) before sending the next request. An answer counts against the same 8 MiB as unsent events, and a connection whose answer would pass it is closed; a three-hour meeting is about 600 KB.

A `meet` line is what the Meet extension saw on a call (see Names from Meet below). It is not a request: it never takes the connection's request slot and gets no answer, and one connection's `meet` lines are one call, ended by `left` or by the connection closing. Connections whose rosters name the same meeting code, such as the same call open in two tabs, feed one record: the latest roster wins, speaking marks are merged, and the call ends when the last of them leaves. A connection with more than 1024 `meet` lines the app has not yet taken, or that would take all connections past 4096, is closed. Names from Meet is checked once, at a connection's first `meet` line, and every line is answered `failed` with reason `off` while it is off. Turning it off closes every connection that sent `meet` lines; turning it on closes those it refused, so the helper connects again with its next message and sends the call's roster and mute first. With only Names from Meet on, the socket is open but every other kind is answered `failed` with reason `off`.

Events:

```json
{"app":"0.1.0","english":"ready","take":false,"type":"status","v":1}
{"text":"Testing 1, 2","type":"update","v":1}
{"engine":"parakeet","heard":1.497625,"text":"Testing 123","type":"finished","v":1}
{"reason":"busy","type":"failed","v":1}
{"reason":"unreadableLine","type":"rejected","v":1}
{"app":"Safari","ended":"2026-12-04T19:24:00.000Z","id":"E2E00000-0000-4000-9000-000000000001","lineCount":8,"marks":[207],"minutes":24,"people":["Priya","Speaker 3"],"started":"2026-12-04T19:00:00.000Z","state":"ready","title":"Safari call","type":"meeting","v":1}
{"end":12,"marks":[],"speaker":"Priya","speakerID":"E2E00000-0000-4000-9100-000000000002","start":8,"text":"Loud and clear. Shall we start with the release date?","track":"them","type":"line","v":1}
{"text":"# Safari call\n\n","type":"text","v":1}
{"type":"done","v":1}
```

- `status` answers a status request: `english` is `ready`, `preparing` or `missing`, and `take` is true while a take or a request holds the recognizer.
- `update` comes only when `live` was true, zero or more times before the end: `text` is everything heard so far and replaces the update before it. A later update may change any of it, so show the newest and never append. A client that reads slowly gets only the newest update that was waiting, never a stale one.
- `finished` ends a transcribe with the text, the seconds of audio heard and the engine (`parakeet` or `apple`).
- `meeting` carries one meeting's fields: `id`, `started` and `ended` (ISO 8601, `ended` missing while it records or when Awaaz stopped first), `title`, `app`, `minutes`, `state`, `lineCount`, `people` (the other people's names) and, in `show`, `marks`.
- `line` carries one line of the meeting before it: `start`, `end`, `track`, `speaker`, `speakerID` when sorted, `text` and `marks`.
- `text` carries a piece of a text answer; `done` ends a read.
- `failed` ends a transcribe or a read without its answer. `reason` is `busy`, `modelsPreparing`, `fileUnreadable`, `unsupportedAudio`, `unsupportedLocale` (no speech model on this Mac for the locale asked for), `tooLong` (the file is longer than two hours), `off` (the switch for this kind of request is off: Hear audio files for a transcribe, Read takes and meetings for a read), `notFound` (no such meeting), `cancelled` (by the client, or by a take that began) or `internal`. A newer app may add reasons without a new `v`: read one you do not know as `internal`, as `awaaz` does.
- `rejected` answers a line that is not a request: `unreadableLine` (also for a `type` the app does not know), `lineTooLong`, `noFile` for a transcribe sent without its file, or `newerProtocol` when `v` is higher than the app knows.

Awaaz admits only processes run by your user. A client that stops reading is never sent more than 8 MiB of unsent events: past that Awaaz closes the connection, which cancels its request. Until then a long read simply waits, and `awaaz` itself stops reading the socket while 1024 events wait unread and reads on once half are taken, so a slow pipe never loses a line. Awaaz also closes a connection that sends more than four descriptors without ending a line.

## Names from Meet

A Google Meet call in Chrome or Emdia (Chromium) can tell Awaaz who is on the call and who is speaking, so a meeting's transcript gets names. The Awaaz for Meet extension (`Extensions/meet`) reads the call's page and hands its messages to the `awaaz` helper through the browser's native messaging; the helper checks each one and relays it to the app over the socket above. Nothing else is sent, and nothing leaves the Mac.

The app listens for these when **Names from Meet** is on, a kind of its own beside the switches above, off by default and not yet shown in Settings (a later change adds its row). It opens the socket by itself, without letting anything else through. With every kind off there is no socket, and the helper drops every message and ends quietly when the call does.

The browser starts the helper itself, once per call, as `awaaz chrome-extension://blcliebjnpmobfcgbkaaoobiebhcjmoa/`. Started that way, the helper reads messages on its standard input, each a 4-byte little-endian length then that many bytes of UTF-8 JSON, and writes anything the app answers the same way on its standard output. It refuses any other extension's origin. It ends after `left`, or when its input ends, which it takes as `left`, waiting at most two seconds for what it sent to reach the app. A message that is not UTF-8 is dropped. If Awaaz starts or Names from Meet is turned on mid-call, the helper sends the call's last roster and mute again with the next message.

### Installing the host

The browser finds the helper through a host manifest named `com.razah.awaaz.meet.json` in its `NativeMessagingHosts` folder. Print the manifest from the helper inside the app you want Meet to talk to; it names that helper's path and allows only the Awaaz for Meet extension:

```console
$ /Applications/Awaaz.app/Contents/Helpers/awaaz meet-manifest
{
  "allowed_origins" : [
    "chrome-extension://blcliebjnpmobfcgbkaaoobiebhcjmoa/"
  ],
  "description" : "Awaaz: names from Google Meet",
  "name" : "com.razah.awaaz.meet",
  "path" : "/Applications/Awaaz.app/Contents/Helpers/awaaz",
  "type" : "stdio"
}
```

Then save it in each browser's folder:

| Browser | Folder |
|---|---|
| Chrome | `~/Library/Application Support/Google/Chrome/NativeMessagingHosts/` |
| Chromium | `~/Library/Application Support/Chromium/NativeMessagingHosts/` |
| Emdia | the NativeMessagingHosts folder in Emdia's own folder under `~/Library/Application Support/`, beside its profiles |

```sh
/Applications/Awaaz.app/Contents/Helpers/awaaz meet-manifest \
  > ~/Library/Application\ Support/Google/Chrome/NativeMessagingHosts/com.razah.awaaz.meet.json
```

The host has one name, so a browser talks to whichever app's helper its manifest names: Awaaz's or Awaaz Dev's (`/Applications/Awaaz Dev.app/Contents/Helpers/awaaz`), never both. Restart the browser after installing or changing it. Remove the file to stop the browser starting the helper.

## Recipes

Pipe a transcript into another tool:

```sh
awaaz transcribe ~/Desktop/memo.m4a | pbcopy
awaaz transcribe interview.wav --raw | wc -w
```

Call it from a script and handle each outcome:

```sh
#!/bin/sh
for file in recordings/*.m4a; do
  text=$(awaaz transcribe "$file")
  case $? in
    0) printf '%s\t%s\n' "$file" "$text" >> transcripts.tsv ;;
    5) echo "busy, try $file later" >&2 ;;
    3|4) echo "turn on Hear audio files in Awaaz Settings, General, Other apps" >&2; exit 1 ;;
    *) echo "could not hear $file" >&2 ;;
  esac
done
```
