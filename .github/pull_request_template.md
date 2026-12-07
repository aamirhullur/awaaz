<!-- Write for a reviewer who has the diff but has not seen the work. Short, plain sentences. Name a type or file only where it carries the change. Drop a section with nothing to say, except Scope and Verification. Title: `type(scope): plain summary`, 3 to 6 plain words, such as "fix(app): locked takes stop on tap". -->

## Why

<!-- What the person using Awaaz saw or needs, in their words, then what this PR does about it. One to three sentences. -->

## How it works

<!-- Only for a change with a sequence or flow: how a bug happened, or how the parts talk now. A short explanation and a mermaid diagram, which GitHub draws. -->

## What changed

<!-- One to three bullets a person can follow without the code. Bad: "Adds HotkeyWatching, wires Parts.hotkey." Good: "The test sends key presses through the real key watcher into the real take code." -->

## Scope

<!-- What it covers, and what it leaves out on purpose: a follow-up, a known gap, a check not run. -->

## Blast radius

<!-- Who or what it touches, and why that is safe or risky. For docs only, say so in one line. -->

## Verification

<!-- Each check run and what it showed: proven live, tested (`script/verify.py`), or not verified with the reason (AGENTS.md, Proving a change). For a bug fix, the test failing without the fix and passing with it. For a change to how a screen looks or moves, the `script/snapshot-review.sh` sheets and motion strips the design review looked at, and before and after screenshots, uploaded to the PR on GitHub, never committed. -->
