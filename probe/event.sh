#!/bin/bash
# event.sh <calendar> <id> <title> <minutes from now> [one]: "one" invites Tom alone, on a Zoom link
set -eu
ME="mira.castellanos@kestrel.example"; U="http://127.0.0.1:5232/${ME/@/%40}"
{ echo "BEGIN:VCALENDAR"; echo "VERSION:2.0"; echo "PRODID:-//probe//EN"; echo "BEGIN:VEVENT"; echo "UID:$2@kestrel.example"
echo "DTSTAMP:$(date -u +%Y%m%dT%H%M%SZ)"; echo "DTSTART:$(date -u -v"$4"M +%Y%m%dT%H%M%SZ)"; echo "DTEND:$(date -u -v"$4"M -v+30M +%Y%m%dT%H%M%SZ)"; echo "SUMMARY:$3"
echo "ORGANIZER;CN=Mira Castellanos:mailto:$ME"
echo "ATTENDEE;CN=Mira Castellanos;PARTSTAT=ACCEPTED;CUTYPE=INDIVIDUAL:mailto:$ME"
echo "ATTENDEE;CN=Tom Becker;PARTSTAT=ACCEPTED;CUTYPE=INDIVIDUAL:mailto:tom.becker@kestrel.example"
if [ "${5:-}" = one ]; then echo "LOCATION:https://us02web.zoom.us/j/81234567890"
else
echo "ATTENDEE;CN=Ines Okafor;PARTSTAT=NEEDS-ACTION;CUTYPE=INDIVIDUAL:mailto:ines@orbitlabs.example"
echo "ATTENDEE;CN=Studio 4B;PARTSTAT=ACCEPTED;CUTYPE=ROOM:mailto:studio4b@rooms.kestrel.example"
fi
echo "END:VEVENT"; echo "END:VCALENDAR"; } | sed 's/$/\r/' | curl -s -w "event $2 %{http_code}\n" -u "$ME:x" -X PUT "$U/$1/$2.ics" -H 'Content-Type: text/calendar' --data-binary @-
