#!/bin/bash
# What a person does to hurry the Calendar app: View, Refresh Calendars.
open -g -a Calendar; sleep 4
osascript -e 'tell application "System Events" to tell process "Calendar" to click menu item "Refresh Calendars" of menu "View" of menu bar item "View" of menu bar 1' 2>&1
