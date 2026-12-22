#!/bin/bash
# Adds the calendar account through System Settings, as a person would.
set -u
X=out/ax; S="System Settings"; ME="mira.castellanos@kestrel.example"; n=0
shot() { n=$((n+1)); screencapture -x "out/$n-$1.png"; $X dump "$S" 2>&1 | awk '/Internet Accounts"\]/ {on=1} on' > "out/$n-$1.txt"; }
[ "${1:-}" = open ] || { open "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension"; sleep 6; }
open -a "$S"; sleep 1
$X press "$S" "Add Account" AXButton; sleep 3; shot add
$X click "$S" "choose from a list." AXLink; sleep 3; shot list
$X press "$S" "Add Other Account" AXButton; sleep 4; shot other
$X press "$S" "CalDAV" || $X click "$S" "Calendar account"; sleep 3; shot caldav
$X press "$S" "Automatic" AXPopUpButton || $X press "$S" "Account Type" AXPopUpButton; sleep 2; shot kinds
$X press "$S" "Advanced" AXMenuItem; sleep 2; shot advanced
$X fill "$S" "User Name" "$ME"
$X fill "$S" "Password" "probe"
$X fill "$S" "Server Address" "localhost"
$X fill "$S" "Server Path" "/mira.castellanos%40kestrel.example/"
$X off "$S" "SSL"; sleep 1
$X fill "$S" "Port" "5232"; sleep 1; shot filled
$X press "$S" "Sign In" AXButton; sleep 10; shot signed
$X press "$S" "Done" AXButton; sleep 5; shot done
