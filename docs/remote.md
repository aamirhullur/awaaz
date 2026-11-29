# Asking Awaaz from other apps

Any script, agent or app on your Mac can ask the running Awaaz to hear an audio file with the models it already has loaded and get the text back. Nothing leaves the Mac: the request travels over a Unix domain socket in Awaaz's own data folder, a file only your user can open, not a network port. It is off until you turn it on.

## Turn it on

Open Awaaz, then Settings, General, and turn on **Let other apps use awaaz**. Awaaz makes `remote.sock` in its data folder (`~/Library/Application Support/Awaaz`, or `Awaaz Dev` for the development build) and listens there. Turn it off and the socket is gone. The setting survives a restart.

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

`awaaz transcribe <file> [--raw] [--locale <id>] [--live] [--json]` opens an audio file (any format macOS reads: wav, aiff, m4a, mp3, caf), hands the open file to Awaaz, and prints the text. Awaaz never opens a path itself, so it can hear only a file you could open. By default the text goes through your dictionary words, replacements and spoken commands as a take's does, but never expands snippets, so no program can read your snippets back by playing their triggers; `--raw` prints what the recognizer heard. `--locale en-US` picks the language, otherwise Awaaz uses its own. `--live` redraws the text as it is heard when the output is a terminal; with `--json` every event is one JSON line. Press Control-C to cancel.

```console
$ say -o hello.aiff "Testing one two three"
$ awaaz transcribe hello.aiff
Testing 123
$ awaaz transcribe hello.aiff --live --json
{"committed":"Testing 123","tentative":"","type":"update","v":1}
{"engine":"parakeet","heard":1.497625,"text":"Testing 123","type":"finished","v":1}
```

The models stay loaded in the app, so a short file comes back in about 0.2 s, where `Awaaz.app/Contents/MacOS/Awaaz --transcribe <file>` starts a second process that loads them first and takes about 0.9 s.

`--socket <path>` before or after the command connects to another socket, for a copy of `awaaz` outside the app.

A request never pastes, never reads the app in front and never saves a take. If you press the dictation key while a request runs, your take wins: the request ends as cancelled and the take goes ahead. A request that arrives while a take runs is answered busy at once.

## Exit codes

| Code | Meaning |
|---|---|
| 0 | done |
| 1 | the file could not be heard, or something else failed |
| 2 | usage: the arguments were wrong, or `awaaz` is outside the app and has no `--socket` |
| 3 | Awaaz is not reachable: not running, or Let other apps use awaaz is off |
| 4 | Awaaz answered that requests from other apps are off (kept for older and newer apps; with the setting off this app has no socket, so you get 3) |
| 5 | busy with a take or another request |
| 6 | the models are still preparing |
| 130 | cancelled |

Each failure also prints one plain line on stderr.

## The protocol

One JSON object per line in each direction, UTF-8, ending in a newline. Every message carries `v`, the protocol version, now 1. A line over 64 KB is refused. You can drive it by hand with `nc -U`:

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
            print("...", event["committed"] + event["tentative"], file=sys.stderr)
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

A transcribe line carries no path: the audio file goes with it as exactly one open file descriptor in the same `sendmsg` (SCM_RIGHTS), and a line without one is refused as `noFile`. Awaaz reads only through that descriptor, only a regular file, and closes it when the request ends. `shaped` defaults to true, `live` to false, and `locale` to the app's own. `cancel` stops the request on this connection; closing the connection does too. One connection runs one request at a time.

Events:

```json
{"app":"0.1.0","english":"ready","take":false,"type":"status","v":1}
{"committed":"Testing 1, 2","tentative":"","type":"update","v":1}
{"engine":"parakeet","heard":1.497625,"text":"Testing 123","type":"finished","v":1}
{"reason":"busy","type":"failed","v":1}
{"reason":"unreadableLine","type":"rejected","v":1}
```

- `status` answers a status request: `english` is `ready`, `preparing` or `missing`, and `take` is true while a take or a request holds the recognizer.
- `update` comes only when `live` was true, zero or more times before the end: `committed` text stays, `tentative` text may still change.
- `finished` ends a transcribe with the text, the seconds of audio heard and the engine (`parakeet` or `apple`).
- `failed` ends a transcribe without text. `reason` is `busy`, `modelsPreparing`, `fileUnreadable`, `unsupportedAudio`, `off`, `cancelled` or `internal`.
- `rejected` answers a line that is not a request: `unreadableLine`, `lineTooLong`, `noFile` for a transcribe sent without its file, or `newerProtocol` when `v` is higher than the app knows.

Awaaz admits only processes run by your user, and closes a connection that stops reading its events.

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
