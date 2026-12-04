# Architecture decision records

Why the code is the way it is, where the reason is not plain from the code: a measurement, a past bug, a constraint from a platform or a tool, an ordering between threads or tasks. One record per area. Each decision names the file and symbol it governs, and the code there carries a pointer such as `// ADR 0002 D9`; `git grep "ADR 0002 D9"` finds it.

When you change code that has a pointer, read the decision first. If the change makes the decision untrue, edit or remove the decision and its pointer in the same change. A new decision gets the next number in its area's record and a pointer beside the code.

| Record | Area | Decisions |
|---|---|---|
| [0001](0001-take-pipeline.md) | Take pipeline | 72 |
| [0002](0002-recognition.md) | Recognition | 183 |
| [0003](0003-audio.md) | Audio capture | 208 |
| [0004](0004-hotkey.md) | Hotkey | 86 |
| [0005](0005-landing.md) | Landing | 253 |
| [0006](0006-context.md) | Context and app profiles | 44 |
| [0007](0007-store.md) | Store | 111 |
| [0008](0008-writing.md) | Writing | 120 |
| [0009](0009-fix-learning.md) | Learning from fixes | 200 |
| [0010](0010-app-shell.md) | App shell | 103 |
| [0011](0011-interface.md) | Interface | 381 |
| [0012](0012-reliability.md) | Reliability | 64 |
| [0013](0013-testing.md) | Testing | 337 |
| [0014](0014-build.md) | Build and release | 108 |
| [0015](0015-remote.md) | Outside API | 17 |
| [0016](0016-speakers.md) | Speakers | 19 |
| [0017](0017-meetings.md) | Meetings | 25 |
| [0018](0018-meet-extension.md) | Meet extension | 11 |
