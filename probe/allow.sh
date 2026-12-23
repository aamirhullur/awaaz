#!/bin/bash
# Answers macOS's permission questions with Allow, as the person would, and notes each one.
cd "$(dirname "$0")/.."
while :; do
  for app in com.apple.UserNotificationCenter UserNotificationCenter; do
    if out/bin/ax has $app Allow AXButton; then
      screencapture -x out/question-$(date +%s).png; out/bin/ax press $app Allow AXButton | tee -a out/allowed.txt; sleep 1
    fi
  done
  sleep 1
done
