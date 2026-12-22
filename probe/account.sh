#!/bin/bash
# Adds the calendar account through System Settings, as a person would.
set -u
X=out/ax; S="System Settings"; ME="mira.castellanos@kestrel.example"
shot() { screencapture -x "out/$1.png"; $X dump "$S" > "out/$1.txt" 2>&1; }
open "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension"; sleep 6; shot 1-accounts
$X press "$S" "Add Account"; sleep 3; shot 2-add
$X press "$S" "Add Other Account" || $X press "$S" "Other"; sleep 3; shot 3-other
$X press "$S" "CalDAV" || $X click "$S" "CalDAV"; sleep 3; shot 4-caldav
$X press "$S" "Automatic" AXPopUpButton; sleep 2; shot 5-kinds
$X press "$S" "Advanced" AXMenuItem; sleep 2; shot 6-advanced
$X apps > out/apps.txt
