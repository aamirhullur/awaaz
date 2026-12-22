#!/bin/bash
# Adds the calendar account through System Settings, as a person would.
set -u
X=out/ax; S="System Settings"; ME="mira.castellanos@kestrel.example"; n=0
shot() { n=$((n+1)); screencapture -x "out/$n-$1.png"; $X dump "$S" 2>&1 | awk '/Internet Accounts"\]/ {on=1} on' > "out/$n-$1.txt"; }
open "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension"; sleep 6
$X press "$S" "Add Account"; sleep 3; shot add
$X click "$S" "choose from a list." AXLink; sleep 3; shot list
$X click "$S" "Add Other Account" || $X click "$S" "Other"; sleep 3; shot other
$X click "$S" "CalDAV"; sleep 3; shot caldav
$X press "$S" "Automatic" AXPopUpButton || $X click "$S" "Account Type"; sleep 2; shot kinds
$X press "$S" "Advanced" AXMenuItem || $X click "$S" "Advanced"; sleep 2; shot advanced
$X apps > out/apps.txt
