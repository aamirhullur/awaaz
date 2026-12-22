#!/bin/bash
# A calendar account with two calendars, on this machine only.
set -eu
. "$(dirname "$0")/env.sh"
python3 -m venv "$RUNNER_TEMP/v"; "$RUNNER_TEMP/v/bin/pip" -q install radicale
cat > "$RUNNER_TEMP/leaf.cnf" <<'C'
subjectAltName=DNS:localhost,IP:127.0.0.1
extendedKeyUsage=serverAuth
basicConstraints=CA:FALSE
keyUsage=digitalSignature,keyEncipherment
C
( cd "$RUNNER_TEMP"
printf '[req]\ndistinguished_name=d\nx509_extensions=v\nprompt=no\n[d]\nCN=Probe CA\n[v]\nbasicConstraints=critical,CA:TRUE\nkeyUsage=critical,keyCertSign\nsubjectKeyIdentifier=hash\n' > ca.cnf
openssl req -x509 -newkey rsa:2048 -nodes -days 300 -config ca.cnf -keyout ca.key -out ca.pem
openssl req -newkey rsa:2048 -nodes -subj /CN=localhost -keyout leaf.key -out leaf.csr
openssl x509 -req -in leaf.csr -CA ca.pem -CAkey ca.key -CAcreateserial -days 300 -sha256 -extfile leaf.cnf -out leaf.pem ) 2>/dev/null
cp "$RUNNER_TEMP/ca.pem" "$CA"
printf '[server]\nhosts = 127.0.0.1:5232, [::1]:5232\nssl = True\ncertificate = %s/leaf.pem\nkey = %s/leaf.key\n[auth]\ntype = none\n[storage]\nfilesystem_folder = %s/col\n[logging]\nlevel = info\n' "$RUNNER_TEMP" "$RUNNER_TEMP" "$RUNNER_TEMP" > "$RUNNER_TEMP/rad.conf"
nohup "$RUNNER_TEMP/v/bin/python" -m radicale --config "$RUNNER_TEMP/rad.conf" > out/radicale.log 2>&1 &
sleep 4
curl -s --cacert "$CA" -o /dev/null -w "principal %{http_code}\n" -u "$ME:x" "$U/"
for c in Work Home; do
  curl -s --cacert "$CA" -w "$c %{http_code}\n" -u "$ME:x" -X MKCALENDAR "$U/$c/" -H 'Content-Type: application/xml' --data "<?xml version='1.0'?><C:mkcalendar xmlns:D='DAV:' xmlns:C='urn:ietf:params:xml:ns:caldav'><D:set><D:prop><D:displayname>$c</D:displayname><C:supported-calendar-component-set><C:comp name='VEVENT'/></C:supported-calendar-component-set></D:prop></D:set></C:mkcalendar>"
done
probe/event.sh Work sync-1 "Delivery check-in" "${1:-+6}"
curl -s --cacert "$CA" -u "$ME:x" -X PROPFIND "$U/" -H 'Depth: 0' --data "<?xml version='1.0'?><D:propfind xmlns:D='DAV:' xmlns:C='urn:ietf:params:xml:ns:caldav'><D:prop><C:calendar-user-address-set/><C:calendar-home-set/></D:prop></D:propfind>"
