# Lets the named programs hear the microphone and record system audio on this throwaway GitHub Mac.
import os, sqlite3, subprocess, sys, time
HOME = os.path.expanduser("~/Library/Application Support/com.apple.TCC/TCC.db")
ROOT = "/Library/Application Support/com.apple.TCC/TCC.db"
def sql(db, text):
    r = subprocess.run(["sudo", "sqlite3", db, text], capture_output=True, text=True)
    if r.returncode: print(db[:12], r.stderr.strip()[:200])
    return r.stdout.strip()
for db in (HOME, ROOT):
    if subprocess.run(["sudo", "test", "-f", db]).returncode: print("no", db[:14]); continue
    columns = [l.split("|")[1] for l in sql(db, "pragma table_info(access)").splitlines()]
    print(db[:12], columns)
    for client in sys.argv[1:]:
        kind = "1" if client.startswith("/") else "0"
        for service in ("kTCCServiceAudioCapture", "kTCCServiceMicrophone"):
            row = {"service": f"'{service}'", "client": f"'{client}'", "client_type": kind, "auth_value": "2",
                   "auth_reason": "4", "auth_version": "1", "indirect_object_identifier": "'UNUSED'", "flags": "0",
                   "indirect_object_identifier_type": "0", "last_modified": str(int(time.time()))}
            use = [c for c in columns if c in row]
            sql(db, f"insert or replace into access ({','.join(use)}) values ({','.join(row[c] for c in use)})")
    print(sql(db, "select service,client,auth_value from access where service in ('kTCCServiceAudioCapture','kTCCServiceMicrophone')"))
subprocess.run(["sudo", "killall", "tccd"])
time.sleep(2)
