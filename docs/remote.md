# Asking Awaaz from other apps

In Awaaz, open Settings, General, Other apps and turn on the kinds of request to allow: **Hear audio files** for `awaaz transcribe`, **Read takes and meetings** for `awaaz meetings`. Each is off until turned on, and one never allows the other. The bundled command talks to the running copy of Awaaz it ships with. It can reuse that copy's loaded models.

## Command examples

Put the command on your path if needed.

```sh
ln -s /Applications/Awaaz.app/Contents/Helpers/awaaz /usr/local/bin/awaaz
```

```sh
say -o sample.aiff "The lantern is ready"
awaaz status --json
awaaz transcribe sample.aiff --live --json
awaaz meetings show last --json | jq -r '.lines[].text'
```

Run `awaaz` for usage. Keep the script's exit handling in step with [Outcome](../Sources/AwaazCommand/Outcome.swift). For example, a busy request, or one displaced by dictation or by the end of a recorded meeting, can be retried later.

```sh
if text=$(awaaz transcribe sample.aiff); then
  printf '%s\n' "$text"
else
  case $? in
    3|4) echo "Turn on Hear audio files in Awaaz Settings, General, Other apps." >&2 ;;
    5) echo "Awaaz is busy. Try again later." >&2 ;;
    6) echo "The models are still preparing." >&2 ;;
    *) echo "Could not transcribe the file." >&2 ;;
  esac
fi
```

## Direct socket clients

Use [Request](../Sources/AwaazRemote/Request.swift) and [Event](../Sources/AwaazRemote/Event.swift) for the wire types and [wire tests](../Tests/AwaazRemoteTests/WireTests.swift) for examples. When debugging with `nc -U`, keep the connection open until the reply arrives. A transcribe request needs to send the opened audio file with its JSON line.

```python
import json
import os
import socket
import sys

path = os.path.expanduser("~/Library/Application Support/Awaaz/remote.sock")
with open(sys.argv[1], "rb") as audio, socket.socket(socket.AF_UNIX) as conn:
    conn.connect(path)
    request = json.dumps({"v": 1, "type": "transcribe", "live": True}) + "\n"
    socket.send_fds(conn, [request.encode()], [audio.fileno()])
    with conn.makefile() as replies:
        for event in map(json.loads, replies):
            if event["type"] == "update":
                print(event["text"], file=sys.stderr)
            elif event["type"] == "finished":
                print(event["text"])
                break
            else:
                sys.exit(f"awaaz: {event['type']} {event.get('reason')}")
        else:
            sys.exit("awaaz: connection closed before a final result")
```

Replace the displayed partial transcript with each update. Treat a failure reason from a newer app that your client cannot recognize as a generic failure.

## Names from Meet

The Awaaz for Meet extension tells Awaaz who is on a Google Meet call through the bundled `awaaz` helper. It works only while **Names from Meet** is on, a switch of its own beside the ones above, off by default and not yet shown in Settings, so installing the host alone does not turn it on. Save the helper's host manifest in each browser's `NativeMessagingHosts` folder, then restart the browser. The manifest names one app's helper, Awaaz or Awaaz Dev, never both.

```sh
mkdir -p ~/Library/Application\ Support/Google/Chrome/NativeMessagingHosts
/Applications/Awaaz.app/Contents/Helpers/awaaz meet-manifest \
  > ~/Library/Application\ Support/Google/Chrome/NativeMessagingHosts/com.razah.awaaz.meet.json
```
