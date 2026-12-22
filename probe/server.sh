#!/bin/bash
# A calendar account with two calendars, on this machine only.
set -eu
. "$(dirname "$0")/env.sh"
python3 -m venv "$RUNNER_TEMP/v"; "$RUNNER_TEMP/v/bin/pip" -q install radicale
printf '[server]\nhosts = 127.0.0.1:5231\n[auth]\ntype = none\n[storage]\nfilesystem_folder = %s/col\n[logging]\nlevel = info\n' "$RUNNER_TEMP" > "$RUNNER_TEMP/rad.conf"
nohup "$RUNNER_TEMP/v/bin/python" -m radicale --config "$RUNNER_TEMP/rad.conf" > out/radicale.log 2>&1 &
nohup python3 "$(dirname "$0")/front.py" "$ME" > out/front.log 2>&1 &
sleep 4
curl -s -o /dev/null -w "principal %{http_code}\n" -u "$ME:x" "$U/"
for c in Work Home; do
  curl -s -w "$c %{http_code}\n" -u "$ME:x" -X MKCALENDAR "$U/$c/" -H 'Content-Type: application/xml' --data "<?xml version='1.0'?><C:mkcalendar xmlns:D='DAV:' xmlns:C='urn:ietf:params:xml:ns:caldav'><D:set><D:prop><D:displayname>$c</D:displayname><C:supported-calendar-component-set><C:comp name='VEVENT'/></C:supported-calendar-component-set></D:prop></D:set></C:mkcalendar>"
done
probe/event.sh Work sync-1 "Delivery check-in" "${1:-+6}"
curl -s -u "$ME:x" -X PROPFIND "$U/" -H 'Depth: 0' --data "<?xml version='1.0'?><D:propfind xmlns:D='DAV:' xmlns:C='urn:ietf:params:xml:ns:caldav'><D:prop><C:calendar-user-address-set/><C:calendar-home-set/></D:prop></D:propfind>"
