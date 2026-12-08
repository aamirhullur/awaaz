---
name: verify-awaaz
description: Use to verify, dogfood or screenshot Awaaz in the isolated E2E app, never Awaaz or Awaaz Dev.
---

# Verify Awaaz

## Before running

- Builds and offscreen tests need no screen time. An E2E run can show windows and borrow the clipboard, so pass `--i-am-away` only with consent in this conversation. Consent covers one run.
- Run `.claude/skills/verify-awaaz/scripts/doctor.sh` first and if the run behaves unexpectedly. If another E2E session is running, stop and ask. Wait or ask if a full-screen app blocks the journey, and leave the person's windows alone.
- Never launch throwaway probe apps or debug builds that open windows on the person's screen.
- Never `pkill` Awaaz or Awaaz Dev, or run `script/run.sh` for verification.
- To attribute proof to a specific commit, rebuild in a clean worktree.

## Drive a journey

```sh
.claude/skills/verify-awaaz/scripts/drive.sh --i-am-away --filter 'Dictionary/addAWordThroughTheSheet'
```

The suites are `Apps`, `CalendarNames`, `Dictionary`, `Hotkey`, `Isolation`, `Leaks`, `MeetingLive`, `Meetings`, `MenuBar`, `Navigation`, `Pill`, `Privacy`, `RemoteMeetings`, `Settings`, `Takes`, `Today`, `Visual` and `Window`.

The `--filter` regex can match anywhere in a test ID. Use the [feature map](features/README.md) to find journeys and [AppSession](../../../Tests/AwaazE2ETests/Harness/AppSession.swift) to write one. Keep new journeys in the suite and remove one-off probes. Drive state through Accessibility or seed it through the E2E fixture. Prefer identifiers, then labels. Use a clipboard guard for journeys that change the clipboard.

## Report evidence

`drive.sh` prints `==> evidence: <dir>`. Start with `proof.md` in that directory. For a mutation, confirm the visible result and verify it again after relaunch or by reading the written file. Open every screenshot before citing it. For a skipped journey, report the reason and what remains unverified, including on an otherwise successful run.

An isolation diff can come from activity in a running copy of Awaaz or Awaaz Dev. Identify the writer before attributing the change to the run.

Save any needed export from the throwaway run. After each run you started, use the same scratch folder for `.claude/skills/verify-awaaz/scripts/cleanup.sh`. Clean up only when no other E2E run uses this scratch folder. Use its `--all-evidence` option only when asked. Record new E2E reference images only for deliberate visual changes.
