# Asking Awaaz from other apps

Any script, agent or app on your Mac can ask the running Awaaz to hear an audio file with the models it already has loaded and get the text back. Nothing leaves the Mac: the request travels over a Unix domain socket in Awaaz's own data folder, a file only your user can open, not a network port. It is off until you turn it on.

## Turn it on

Open Awaaz, then Settings, General, and turn on **Let other apps use awaaz**. Awaaz makes `remote.sock` in its data folder (`~/Library/Application Support/Awaaz`, or `~/Library/Application Support/Awaaz Dev` for the development build, Awaaz Dev) and listens there. Turn it off and the socket is gone. The setting survives a restart. Beside the socket, `remote.sock.lock` stays in the folder for good: its lock keeps two copies of the app from listening on one socket. Quitting Awaaz leaves `remote.sock` behind, answering no one (a command finds it not running, exit code 3), until the next launch replaces it.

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

A request never pastes, never reads the app in front and never saves a take. If you press the dictation key while a request runs, your take wins: the request ends and the take goes ahead, and `awaaz` exits 5 as for busy, so a script can try again later. A request that arrives while a take runs is answered busy at once.

## Exit codes

| Code | Meaning |
|---|---|
| 0 | done |
| 1 | the file could not be opened or heard, is longer than two hours, Awaaz cannot hear the locale asked for, or something else failed |
| 2 | usage: the arguments were wrong, or `awaaz` is outside the app and has no `--socket` |
| 3 | Awaaz is not reachable: not running, or Let other apps use awaaz is off |
| 4 | Awaaz answered that requests from other apps are off (kept for older and newer apps; with the setting off this app has no socket, so you get 3) |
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
```

A transcribe line carries no path: the audio file goes with it as exactly one open file descriptor in the same `sendmsg` (SCM_RIGHTS), and a line without one is refused as `noFile`. Awaaz reads only through that descriptor and closes it when the request ends. It hears only a regular file: a pipe, socket or other kind of file is answered `unsupportedAudio`. A transcribe line with more than one descriptor is refused as `noFile` and every descriptor it carried is closed; descriptors sent with a status or cancel line are closed unused. `shaped` defaults to true, `live` to false, and `locale` to the app's own. `cancel` stops the request on this connection; closing the connection does too. Either way the hearing stops at the audio in flight, not the end of the file, and the request ends `cancelled`; Awaaz is free again within about a tenth of a second (82 ms at most on a 265 s file, for a cancel and for a killed client alike). A `cancel` with nothing running gets no answer. One connection runs one request at a time.

Events:

```json
{"app":"0.1.0","english":"ready","take":false,"type":"status","v":1}
{"text":"Testing 1, 2","type":"update","v":1}
{"engine":"parakeet","heard":1.497625,"text":"Testing 123","type":"finished","v":1}
{"reason":"busy","type":"failed","v":1}
{"reason":"unreadableLine","type":"rejected","v":1}
```

- `status` answers a status request: `english` is `ready`, `preparing` or `missing`, and `take` is true while a take or a request holds the recognizer.
- `update` comes only when `live` was true, zero or more times before the end: `text` is everything heard so far and replaces the update before it. A later update may change any of it, so show the newest and never append. A client that reads slowly gets only the newest update that was waiting, never a stale one.
- `finished` ends a transcribe with the text, the seconds of audio heard and the engine (`parakeet` or `apple`).
- `failed` ends a transcribe without text. `reason` is `busy`, `modelsPreparing`, `fileUnreadable`, `unsupportedAudio`, `unsupportedLocale` (no speech model on this Mac for the locale asked for), `tooLong` (the file is longer than two hours), `off`, `cancelled` (by the client, or by a take that began) or `internal`. A newer app may add reasons without a new `v`: read one you do not know as `internal`, as `awaaz` does.
- `rejected` answers a line that is not a request: `unreadableLine` (also for a `type` the app does not know), `lineTooLong`, `noFile` for a transcribe sent without its file, or `newerProtocol` when `v` is higher than the app knows.

Awaaz admits only processes run by your user, and closes a connection that stops reading its events or sends more than four descriptors without ending a line.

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
    3) echo "turn on Let other apps use awaaz in Settings" >&2; exit 1 ;;
    *) echo "could not hear $file" >&2 ;;
  esac
done
```
