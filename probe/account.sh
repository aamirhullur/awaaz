#!/bin/bash
# Adds the calendar account through System Settings, as a person would.
set -u
X=out/ax; S="System Settings"; ME="mira.castellanos@kestrel.example"; n=0
shot() { n=$((n+1)); screencapture -x "out/$n-$1.png"; $X dump "$S" 2>&1 | awk '/Internet Accounts"\]/ {on=1} on' > "out/$n-$1.txt"; }
# step <picture> <what must show next> <try>...: each try is an ax command on System Settings
step() {
  local name="$1" want="$2"; shift 2
  for try in "$@"; do
    eval "$X ${try%% *} \"\$S\" ${try#* }"
    for _ in 1 2 3 4 5; do sleep 1; if $X has "$S" "$want"; then sleep 1; shot "$name"; return 0; fi; done
  done
  shot "stuck-$name"; echo "STUCK: $want never showed"; exit 1
}
[ "${1:-}" = open ] || { open "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension"; sleep 6; }
open -a "$S"; sleep 1
step add "Enter your email address" 'press "Add Account" AXButton' 'click "Add Account" AXButton'
step list "Add Other Account" 'inside "choose from a list." 0.35 0.78' 'press "showAccountTypeList" AXLink' 'press "choose from a list." AXButton' 'click "choose from a list."'
step other "CalDAV" 'press "Add Other Account" AXButton' 'click "Add Other Account"'
step caldav "Account Type" 'press "CalDAV" AXButton' 'click "CalDAV"'
step advanced "Server Path" 'pick "Automatic" "Advanced"' 'pick "Automatic" "Advanced"'
$X fill "$S" "User Name" "$ME"
$X fill "$S" "Password" "probe"
$X fill "$S" "Server Address" "127.0.0.1"
$X fill "$S" "Server Path" "/$ME/"
$X off "$S" "SSL"; sleep 1
$X fill "$S" "Port" "5232"; sleep 1; shot filled
$X press "$S" "Sign In" AXButton; sleep 10; shot signed
if $X has "$S" "Server Path"; then echo "STUCK: the form is still open"; exit 1; fi
if $X has "$S" "Done" AXButton; then $X press "$S" "Done" AXButton; sleep 3; fi; shot done
