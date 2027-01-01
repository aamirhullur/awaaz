# ADR 0012: Reliability

Status: accepted.

Context: Logs, signposts, traces, the hang watchdog and crash handling. Each decision below was a comment beside the code it governs. The code keeps a pointer, `ADR 0012 Dn`, where the comment was.

## Decisions

### D1. Batch runs launch headless

Where: `Sources/Awaaz/App/AppState.swift` (AppState.isHeadlessLaunch)

A batch run (--transcribe-list) loads the models on the main thread, which the hang watchdog of a full launch took for a freeze and restarted (2026-10-29).

### D2. No watchdog or crash helper in E2E

Where: `Sources/Awaaz/App/AwaazApp.swift` (AppDelegate.applicationDidFinishLaunching)

An E2E run keeps no watchdog or crash helper: the test owns the process.

### D3. Freeze drill proves the watchdog

Where: `Sources/Awaaz/App/AwaazApp.swift` (AppDelegate.applicationDidFinishLaunching)

The freeze drill, Dev only: the main thread blocks for good five seconds after launch, and the watchdog must sample, relaunch Dev without the flag, and exit.

### D4. Crash drill proves the relaunch helper

Where: `Sources/Awaaz/App/AwaazApp.swift` (AppDelegate.applicationDidFinishLaunching)

The crash drill, Dev only: the app traps five seconds after launch, and the crash helper must open Dev again without the flag.

### D5. Crash helper stands down at terminate

Where: `Sources/Awaaz/App/AwaazApp.swift` (AppDelegate.applicationWillTerminate)

A Quit, a logout, a restart or a shutdown: the crash helper goes first, so even a crash on the way out never opens the app again.

### D6. Log subsystem is the bundle id

Where: `Sources/Awaaz/App/Logger+Awaaz.swift` (Logger.subsystem)

The unified log subsystem shared by every module: the bundle id, so Awaaz logs under com.razah.awaaz and Awaaz Dev under com.razah.awaaz.dev.

### D7. Tell the person a crash happened

Where: `Sources/Awaaz/Reliability/CrashNotice.swift` (CrashNotice)

Tells the person that awaaz crashed. The crash helper opens the app again in under a second and records the crash in the app's defaults (`CrashRecord`, in AwaazRelaunch, writes the same key and shape); at the next launch this posts a notification with what crashed, read from the report macOS wrote, and logs it as a fault. A menu bar app gets no "quit unexpectedly" dialog, so without this a crash goes unseen (2026-10-28: Awaaz crashed twice, and only its missing icon said so).

### D8. Crash records written by the helper process

Where: `Sources/Awaaz/Reliability/CrashNotice.swift` (CrashNotice.recordKey)

The key and entry fields the helper writes.

### D9. Only crashes from the last 15 minutes

Where: `Sources/Awaaz/Reliability/CrashNotice.swift` (CrashNotice.freshFor)

How old a crash may be and still be told: an old one is news to no one.

### D10. Wait up to 30s for the crash report

Where: `Sources/Awaaz/Reliability/CrashNotice.swift` (CrashNotice.reportWait)

How long the report is waited for: macOS writes it a moment after the helper has already opened the app again.

### D11. Crash report found by macOS ips naming

Where: `Sources/Awaaz/Reliability/CrashNotice.swift` (CrashNotice.report(near:executable:))

The report macOS wrote for the crash at `date`, waiting `reportWait` at most for it: the newest `<executable>-<date>.ips` written from a few seconds before the crash.

### D12. ips report is a header line then JSON

Where: `Sources/Awaaz/Reliability/CrashNotice.swift` (CrashNotice.cause)

What crashed, from a report's text: the signal and the first frame of awaaz's own on the crashed thread, `SIGTRAP in Brand.Color.dynamic(light:dark:) (Brand.swift:43).`; nil when the report cannot be read. A report is a line of JSON, its header, then the body.

### D13. Separate helper process relaunches after a crash

Where: `Sources/Awaaz/Reliability/CrashRelaunch.swift` (CrashRelaunch)

A crash costs seconds, not the app. At launch the app starts AwaazRelaunch from Contents/Helpers, a process of its own that waits for this one to end and reads its exit status from the kernel: a crash (SIGSEGV, SIGABRT from an uncaught exception, SIGTRAP from a Swift trap, a SIGKILL, a nonzero exit) opens the app again, at most three times in two minutes; an exit status of 0 (a Quit, a logout, a restart, a shutdown) and a SIGTERM (the scripts' pkill, launchd at logout) never do (2026-10-04: Awaaz Dev crashed several times in an evening and stayed gone until the missing menu bar icon gave it away). Nothing changes inside the app: no signal handler, so a crash crashes exactly as before and macOS writes its report. The helper rather than a LaunchAgent with KeepAlive, which would start the binary outside Launch Services, restart it after every pkill and throttle it to a start every 10 s.

### D14. Helper spawned in its own session

Where: `Sources/Awaaz/Reliability/CrashRelaunch.swift` (CrashRelaunch.start)

A session of its own, out of the app's process group; no descriptor of the app's; and default signal handling, so the SIGTERM that stands it down always ends it.

### D15. Stand the helper down before a deliberate exit

Where: `Sources/Awaaz/Reliability/CrashRelaunch.swift` (CrashRelaunch.standDown)

Sends the helper away, so the end that follows is never taken for a crash: a Quit, which can still crash on its way out, and the watchdog's freeze restart, which opens the app itself. Lock free, for the watchdog calls it with the main thread stuck.

### D16. Watchdog thread restarts the app on a freeze

Where: `Sources/Awaaz/Reliability/HangWatchdog.swift` (HangWatchdog)

The last line of defence against a freeze: a thread of its own, outside Swift concurrency, asks the main queue to answer every half second. When the main thread has not answered for `stallLimit`, it writes `sample` of every thread to ~/Library/Logs/\<app>/ for the diagnosis, relaunches the app and exits, so a deadlock costs a few seconds, never the app until someone force quits it (2026-10-02: Awaaz sat frozen on a deadlocked cancel until killed). It stands the crash helper down first (`CrashRelaunch`), so the exit opens one app, not two. It also watches the app's own CPU: a minute above `busyShare` of one core logs a fault and a sample, once an hour at most, so a spike never goes unseen. Dictation, even a long locked take, stays well under it. Below a freeze, it logs every main thread answer later than `hitchLimit` as an error, at most one each `hitchQuiet`, so a stutter the person feels leaves a line in the log. And it reads the app's memory footprint each `memoryInterval`: the log gets it once an hour, and one above `memoryCeiling` logs a fault and a `footprint` report, once in `memoryQuiet`, so a leak is seen long before macOS kills the app for it. A fixed ceiling, not growth since launch: the English models alone are over a gigabyte and load and unload with the settings. Time is the uptime clock, which stops while the Mac sleeps. It still ran for 47.6 s that Awaaz and Awaaz Dev did not, on a wake from hibernate with the battery run flat, and both restarted at once with their main threads idle (2026-11-06). So a silence the last wake falls inside is the sleep, not a freeze: it is logged and measured again from then, once a wake.

### D17. Stall limit is 5 seconds

Where: `Sources/Awaaz/Reliability/HangWatchdog.swift` (HangWatchdog.stallLimit)

How long the main thread may go without answering before the app restarts. Nothing on the main thread may legitimately take a fraction of this.

### D18. Hitch lines at most every 5 seconds

Where: `Sources/Awaaz/Reliability/HangWatchdog.swift` (HangWatchdog.hitchQuiet)

The least time between two hitch lines: a long hitch answers several pings late at once.

### D19. Memory ceiling is 3 GB

Where: `Sources/Awaaz/Reliability/HangWatchdog.swift` (HangWatchdog.memoryCeiling)

The footprint that counts as a leak: over twice the most seen in use, models loaded (2026-10-28: 1.4 GB for Awaaz Dev, 1.2 GB of it the models).

### D20. Silence never goes below zero

Where: `Sources/Awaaz/Reliability/HangWatchdog.swift` (HangWatchdog.silentNanoseconds)

The nanoseconds from the last answer to `now`, never below zero. The main thread can answer between the two reads, leaving an answer later than `now`; the plain unsigned subtraction trapped there and crashed the app (2026-10-22, twice).

### D21. One second slack when matching wakes

Where: `Sources/Awaaz/Reliability/HangWatchdog.swift` (HangWatchdog.wakeToExcuse)

The uptime of the wake `sinceWake` ago when it happened during a silence of `silent` nanoseconds and is not the `excused` one, else nil. A second either way allows for the wake being read on the wall clock and the silence on uptime, so the same wake read again is matched within a second too.

### D22. Relaunch shell waits for this process to end

Where: `Sources/Awaaz/Reliability/HangWatchdog.swift` (HangWatchdog.restartAfterStall)

The shell outlives this process and opens the app once this one is gone, never two.

### D23. Relaunch shell detached from app pipes

Where: `Sources/Awaaz/Reliability/HangWatchdog.swift` (HangWatchdog.restartAfterStall)

Detached from this process's pipes: a tool reading the app's output waits for every holder of them to close, and the shell, waiting in turn for this process to be reaped, held them for good (2026-10-29).

### D24. Freeze restart exits without exit handlers

Where: `Sources/Awaaz/Reliability/HangWatchdog.swift` (HangWatchdog.restartAfterStall)

No exit handlers: one might wait on the very lock the app is stuck on.

### D25. Leak check reads the physical footprint

Where: `Sources/Awaaz/Reliability/HangWatchdog.swift` (HangWatchdog.footprintBytes)

The process's physical footprint in bytes, what Activity Monitor shows as Memory and what macOS weighs when memory runs short; nil when it cannot be read.

### D26. Stacks sampled with /usr/bin/sample

Where: `Sources/Awaaz/Reliability/HangWatchdog.swift` (HangWatchdog.writeReport)

A second of every thread's stack, by /usr/bin/sample, which needs no grant for its own user's process; attaching takes a few seconds more.

### D27. Log step names without spoken words

Where: `Sources/AwaazCore/TakeState.swift` (TakeState.Stage)

A step's name for the log, without the words it holds.

### D28. Log event names without spoken words

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.step(_:_:_:), TakeCoordinator.name(of:))

What happened to a take, for the log, without the words it carries.

### D29. Log subsystem is bundle id

Where: `Sources/AwaazAudio/Log.swift` (subsystem); `Sources/AwaazContext/Log.swift` (subsystem); `Sources/AwaazCore/Log.swift` (subsystem); `Sources/AwaazHotkey/Log.swift` (subsystem); `Sources/AwaazInsert/Log.swift` (subsystem); `Sources/AwaazParakeet/Log.swift` (subsystem); `Sources/AwaazSpeech/Log.swift` (subsystem); `Sources/AwaazStore/Log.swift` (subsystem)

The bundle id, so Awaaz and Awaaz Dev log apart: com.razah.awaaz, or .dev for Dev. `CodeRulesTests` fails on a Logger or signposter under any other subsystem; the copied FluidAudio signposters logged under its own until it did.

### D30. Crashes recorded for the app to tell

Where: `Sources/AwaazRelaunch/CrashRecord.swift` (CrashRecord)

Every crash the helper saw, newest last, kept in the app's own defaults for the app to read at its next launch and tell the person (`CrashNotice`, in the Awaaz target, reads the same key and shape): a crash relaunches the app in under a second, so without it no one would know (2026-10-28: Awaaz crashed twice and nothing said so). Each entry is the wall clock time and how the app ended, as plain property list values the app can read without this module.

### D31. Which signals count as a request to stop

Where: `Sources/AwaazRelaunch/Ending.swift` (Ending.stopSignals)

The signals a person or a script sends to stop the app: SIGTERM is what script/run.sh and script/release.sh send with pkill before they open a new build, and what launchd sends at logout; SIGINT and SIGHUP come from a terminal.

### D32. Wait status decoded by hand

Where: `Sources/AwaazRelaunch/Ending.swift` (Ending.init(waitStatus:))

The ending a wait status describes, decoded as the \<sys/wait.h> macros do, which Swift does not import.

### D33. A kernel SIGKILL is a crash

Where: `Sources/AwaazRelaunch/Ending.swift` (Ending.isIntentional)

Whether it ended on purpose: a clean exit, or a signal sent to stop it. Anything else, a SIGKILL from the kernel short of memory included, is a crash.

### D34. Relaunch times kept in the app defaults

Where: `Sources/AwaazRelaunch/RelaunchHistory.swift` (RelaunchHistory)

The times of the recent relaunches, kept in the app's own defaults: each launch starts a new helper, so the crash loop guard needs a memory that outlives every one of them. Wall clock time, since it is read across processes.

### D35. Crash loop guard: three relaunches in 120 s

Where: `Sources/AwaazRelaunch/RelaunchPolicy.swift` (RelaunchPolicy)

The decision, pure. A crash relaunches the app; an ending on purpose never does; and the crash loop guard allows at most `limit` relaunches inside `window`, so an app that crashes at every launch opens three times, not forever.

### D36. Relaunch watch records crashes and alerts on loops

Where: `Sources/AwaazRelaunch/RelaunchWatch.swift` (RelaunchWatch)

One watch over one run of the app: waits for it to end, decides, and opens it again or not. Every crash is recorded for the app to tell the person at its next launch; a crash the app does not come back from (a crash loop, or an open that fails) is told at once, in an alert, since no app is left to tell it. The app's ending, the clock, the history, the relaunch and the alert are seams, so the tests run every decision with no process spawned and nothing launched or shown.

### D37. Read the parent pid first

Where: `Sources/AwaazRelaunch/RelaunchWatch.swift` (RelaunchWatch.live(bundle:))

The parent is read first thing: once the app is gone, it is launchd.

### D38. Wait for exit with kqueue as any process

Where: `Sources/AwaazRelaunch/RelaunchWatch.swift` (RelaunchWatch.waitForExit(of:))

Blocks until `pid` exits and returns its wait status, which the kernel hands to any process of the same user watching for the exit, not only the parent; nil when `pid` is already gone or the status is withheld.

### D39. Retry opening the app with delays

Where: `Sources/AwaazRelaunch/RelaunchWatch.swift` (RelaunchWatch.openDelays)

How long to wait before each try at opening the app: Launch Services can still take the crashed app for running for a moment after it is reaped, and then opens nothing (2026-10-28: open exited 1 at once after a second crash, and Awaaz stayed gone).

### D40. Alerts shown from a detached AppleScript

Where: `Sources/AwaazRelaunch/RelaunchWatch.swift` (RelaunchWatch.show(_:title:logger:))

Shows `message` in an alert of its own, from AppleScript, as the helper has no window: started and left, so the helper can end while the alert waits for the person.

### D41. Relaunch helper runs beside the app

Where: `Sources/AwaazRelaunch/main.swift` (AwaazRelaunch main)

AwaazRelaunch \<app bundle>: started by the app at launch (CrashRelaunch, in the Awaaz target) from Contents/Helpers, it waits for the app, its parent, to end and opens the bundle again if it crashed. See RelaunchWatch and RelaunchPolicy.

### D42. No write that awaits mid-assignment

Where: `Tests/AwaazTests/AwaitInWriteTests.swift` (AwaitInWriteTests)

No write that awaits in the middle. `sessions[id]?.flag = await value` opens the session's dictionary entry, then suspends with it open; anything the main actor runs meanwhile that writes the same entry is overwritten by a stale copy when the await returns, and a string or array that copy holds may already be freed. That crashed Awaaz Dev every 10 to 20 takes on 2026-10-04. Await into a local, then write. Off the main actor, as every scan of the sources: one takes many seconds in a debug build on a loaded Mac, and every main actor test beside it would wait that long.

### D43. Every blocking call reviewed and listed

Where: `Tests/AwaazTests/BlockingCallsTests.swift` (BlockingCallsTests)

Every call in the app that blocks a thread, reviewed. A blocked main thread is a frozen app, and a wait inside a cancellation or termination handler can never finish (2026-10-02: Awaaz froze for good when a cancel's handler waited for the microphone thread). So a new wait, sleep or synchronous dispatch fails this test until it is reviewed and listed here with why it can never run on the main thread or inside a handler. Off the main actor, as every scan of the sources: one takes many seconds in a debug build on a loaded Mac, and every main actor test beside it would wait that long.

### D44. Every concurrency escape reviewed

Where: `Tests/AwaazTests/ConcurrencyEscapesTests.swift` (ConcurrencyEscapesTests)

Every way around Swift's data race and isolation checks, reviewed. The checks hold only where the code lets them: an `assumeIsolated` off the main thread, an `@unchecked Sendable` shared without its lock, or main actor code reached from a detached task traps or races at run time, where no compiler sees it (2026-10-28: Awaaz crashed twice when a detached landing hit test ran its own window's SwiftUI off the main thread). So a new one fails this test until it is reviewed and listed here with why it is sound. Off the main actor, as every scan of the sources: one takes many seconds in a debug build on a loaded Mac, and every main actor test beside it would wait that long.

### D45. assumeIsolated only where main is certain

Where: `Tests/AwaazTests/ConcurrencyEscapesTests.swift` (ConcurrencyEscapesTests.assumeIsolated)

`MainActor.assumeIsolated` traps when it is wrong, so each must run where the main thread is certain.

### D46. Unchecked Sendable says what keeps it safe

Where: `Tests/AwaazTests/ConcurrencyEscapesTests.swift` (ConcurrencyEscapesTests.uncheckedSendable)

`@unchecked Sendable` and `nonisolated(unsafe)` turn the race checks off for a type or a value, so each must say what keeps it safe; every one here does at its declaration.

### D47. Detached tasks touch no main state

Where: `Tests/AwaazTests/ConcurrencyEscapesTests.swift` (ConcurrencyEscapesTests.detachedInApp)

`Task.detached` in the app target leaves the main actor its code defaults to, so the work must touch no AppKit, SwiftUI or main actor state, and never Accessibility over awaaz's own windows (`hitTests` below).

### D48. Hit tests ask OwnWindows first

Where: `Tests/AwaazTests/ConcurrencyEscapesTests.swift` (ConcurrencyEscapesTests.hitTests)

A hit test at a point, in the app target: each file holding one must also ask `OwnWindows` first, as a hit test over awaaz's own window traps off the main thread.

### D49. CrashSafetyTests guard past crashes

Where: `Tests/AwaazTests/CrashSafetyTests.swift` (CrashSafetyTests)

The crashes awaaz had, each kept from coming back, and how the next one is told.

### D50. Crash report fixture shape

Where: `Tests/AwaazTests/CrashSafetyTests.swift` (report)

The real report's shape, cut down: its header line, then the body with the crashed thread's frames and the images they are in.

### D51. Crash report frames matched to own executable

Where: `Tests/AwaazTests/CrashSafetyTests.swift` (CrashSafetyTests.aReportWithNoFrameOfTheAppsSaysOnlyTheSignal)

Awaaz Dev's report names its own executable; another's frames are never taken for it.

### D52. Watchdog time and pauses held by test

Where: `Tests/AwaazTests/HangWatchdogTests.swift` (StepTime)

The watchdog's uptime and pause, both in the test's hands: the uptime moves only when the test moves it, and each pause holds the watchdog's thread until the test lets one check through.

### D53. Negative wake means never slept

Where: `Tests/AwaazTests/HangWatchdogTests.swift` (woke)

The uptime the Mac last woke at, below zero when it has not slept.

### D54. Silence across a wake is sleep

Where: `Tests/AwaazTests/HangWatchdogTests.swift` (HangWatchdogTests.aSilenceAcrossAWakeWaitsAgainFromTheWake)

A silence the Mac woke inside is the sleep, not a freeze; a queue still blocked once the limit has passed again after the wake triggers the restart.

### D55. Wake excused only inside silence once

Where: `Tests/AwaazTests/HangWatchdogTests.swift` (HangWatchdogTests.aWakeIsExcusedOnlyInsideTheSilenceAndOnce)

A wake is excused only when it falls inside the silence, a second either way, and only once.

### D56. Kernel wake time is in the past

Where: `Tests/AwaazTests/HangWatchdogTests.swift` (theLastWakeIsInThePast)

The kernel's wake time reads as a time in the past, on a Mac that has slept.

### D57. Late answer is no silence

Where: `Tests/AwaazTests/HangWatchdogTests.swift` (HangWatchdogTests.anAnswerAfterTheClockReadingIsNoSilence)

An answer later than the check's clock reading counts as no silence; it once trapped on an unsigned subtraction and crashed the app (2026-10-22).

### D58. Watchdog quieter report cadence

Where: `Tests/AwaazTests/HangWatchdogTests.swift` (WatchdogReportTests)

The watchdog's quieter reports: a hitch line at most every few seconds, the footprint in the log once an hour, and a leak reported once in six hours.

### D59. Crash reports grouped by cause

Where: `script/crashes.sh` (script/crashes.sh)

Groups the crash reports macOS wrote for Awaaz and Awaaz Dev by cause: the exception and the first frames of the app's own on the crashed thread. Each cause is one line with how often it crashed, when first and last, and in which builds, so a crash that keeps coming back reads as one problem, not twenty reports (2026-10-28: 21 reports in a week, of five causes). With --new it says only causes it has not seen before, posts a notification for them and remembers them: for a daily run. Without it nothing is remembered. The causes seen are kept in ~/Library/Logs/Awaaz/crash-causes.txt. Usage: script/crashes.sh [--days \<n>] [--new]   (7 days by default)

### D60. Daily crash digest agent

Where: `script/install-crash-digest.sh` (script/install-crash-digest.sh)

Installs a launchd agent that runs script/crashes.sh --new every morning at 9: a crash cause not seen before posts a notification, so a crash that comes back is noticed the day it does. Run again after moving the checkout. `--remove` uninstalls it.

### D61. Relaunch waits for reap, retries open

Where: `Sources/AwaazRelaunch/RelaunchWatch.swift` (RelaunchWatch.open)

Opens the bundle through Launch Services, so the app keeps its own grants. It first waits, 5 s at most, for the crashed process to be reaped, then tries `openDelays` times; true once open succeeds.

### D62. Every repeating timer and sleep in a loop reviewed

Where: `Tests/AwaazTests/IdleFreeTests.swift` (IdleFreeTests)

Awaaz is idle-free: nothing wakes on a timer or polls while nothing happens. A repeating timer or a sleep inside a loop fails this test until it is made event driven or reviewed and listed with why. The microphone watch's read every second (ADR 0003 D221) is one listed timer: the HAL listeners stay its fast path, and the timer is armed only while some input device reports that it runs somewhere (`kAudioDevicePropertyDeviceIsRunningSomewhere`) and stopped when none does, so with no microphone running nothing wakes. The open workaround issues it names leave the list when they are fixed. A one-shot sleep, a deadline, is not scanned. A `TimelineView` that wakes on a schedule (`.everyMinute`, `.periodic`, or `.animation` that nothing but Reduce Motion pauses) is a timer too and is listed the same way.

### D63. Sleeps found inside loops by their braces

Where: `script/registries.py` (sleeps_in_loops, loop_keyword, condition), `Tests/AwaazTests/IdleFreeTests.swift` (IdleFreeTests.sleepsInLoops)

Reads the code with comments and strings blanked, and keeps a stack of open braces, each marked a loop when the text before it holds `while`, `repeat` or `for`: a sleep counts when any open brace is a loop, or when it sits in a loop's condition: after the loop's keyword and before its brace, or after a `repeat` block's closing brace. A `for` loop's sequence is evaluated once, so only its `where` clause is a condition. Each brace starts a fresh header and parenthesis depth, so the statements in a closure read like those in any block; at the brace that closes a closure opened inside parentheses, the header before it comes back with `{}` in place of the closure's body, so a closure in a loop's condition keeps the loop's header and a loop inside a closure argument ends with the closure. The lexer leaves an interpolation's closing parenthesis in the code, so the depth never goes below zero, and the condition after a `repeat` block ends with its statement, at a semicolon or the end of its line.

A `for` is not a loop when it is an argument label: right after `for` comes `:` (`f(for: x)`), or the last character before it in the brace's header, skipping spaces and line breaks, is `(` or `,` (`func startHold(for bundleID: String)`, `f(a, for b: B)`). A loop that opens a closure argument, as in `items.forEach({ for x in xs { ... } })` or the second closure of `run({ a() }, { for x in xs { ... } })`, starts its own header and counts as a loop, and a sleep after the closure, as in `g({ for x in xs { a() } })` and then `Task { ... sleep ... }`, or after a `;` in it, does not (the #133 review). The scan takes the last `for`, `while` or `repeat` in the header that is a loop. On 2026-12-09 `private func startHold(for bundleID: String)` in CallWatcher.swift, a function holding a sleep and no loop, counted as a sleep in a loop (runs 48403362262 and 48405001682), since the old pattern skipped only `for` followed by `:`, and the label is followed by its parameter's name.

### D64. A call that schedules its own function again is a timer

Where: `script/registries.py` (self_rescheduling_calls)

A function that hands itself to `asyncAfter`, or to a task that sleeps first, runs again and again on a clock like a repeating timer, and neither the timer scan nor the sleep scan sees it (the #72 review). Each `asyncAfter` call with its trailing closure, and each task closure that sleeps, counts when it names the function it sits in. A call that runs once more and stops, as Presence's Dock hop does, is reviewed and listed with why.

### D65. A wait on another process never holds a thread of the Swift pool

Where: `Sources/AwaazCore/Blocking.swift` (Blocking.run), `Sources/Awaaz/Take/TakeCoordinator.swift` (readScreen, windowWords, land, memoryKey, the box learning, the drop's click check), `Sources/Awaaz/Take/CarryOutline.swift`, `Sources/Awaaz/Meetings/SpeakerWorker.swift` (sort), `Sources/Awaaz/App/StoreOpener.swift` (open), `Sources/Awaaz/Tools/ScreenCheck.swift`, `Sources/Awaaz/Meetings/SystemCalendar.swift` (SystemCalendar.access(), SystemCalendar.events(from:to:off:), SystemCalendar.accounts(), SystemCalendar.request(), StoreWatch.stream()), `Sources/AwaazAudio/MicrophoneCapture.swift` (start, stop, keepReady and the hand offs), `Sources/AwaazAudio/SystemAudioGrant.swift` (SystemAudioGrant.checking), `Sources/AwaazAudio/SystemAudioProbe.swift` (SystemAudioProbe.report(scratch:)), `Sources/AwaazParakeet/ModelHome.swift` (settled), `Tests/AwaazTestSupport/SwiftPool.swift` (onSwiftPool), `Tests/AwaazTests/ConcurrencyEscapesTests.swift` (detachedInApp)

A synchronous call that waits on another process runs on a Dispatch queue through `Blocking.run` or `DispatchQueue.async`, never in `Task.detached` or a `@concurrent` function: Accessibility in another app, a Core Audio device starting or stopping, the keychain and its retry pauses while the store opens, the calendar service's access check, reads and connection for its changes (ADR 0017 D29, D63), and the lock on the models' cache folder that another process may hold (ADR 0014 D28). So does making a speaker pass, which ADR 0016 D17 lets block. A capture starts, stops and keeps its microphone ready on one serial queue of its own, so those keep the order they were asked in. A press costs one queue hop plus any device open or close already in progress there, as when a take is released and pressed again while the kept-ready microphone is still opening; a start that waited 5 ms or more says how long in the log. A stop decides on that queue whether a take is running and which release tail it waits out, so a stop asked while its start is still queued waits out the tail of the take that start begins. The Swift concurrency pool has one thread per core and never adds one for a thread that waits, while Dispatch adds threads when its threads block. On 2026-12-07 the first CI run on a GitHub runner, whose pool has 3 threads, hung for good: three tests each held a fake call window read on a pool thread until the test released it, and the test bodies that would release them had no thread left to run on. On a 10 core Mac the same tests passed. A real Accessibility read is bounded (a 0.2 s messaging timeout per element and a 0.25 s budget for a window's walk, `SystemAccessibility`), but a device start, a keychain retry or a lock wait is not, and every one of them held a thread the take and the meeting needed. `@concurrent` stays for work that keeps its thread busy computing, such as a model load or a store write. A short Core Audio property read (which apps play audio, `CallApp`) stays where it is: it answers from the audio server in milliseconds and opens no device. Every test fake that holds its caller until the test releases it records an issue instead when it is called on a pool thread (`onSwiftPool`), so code that makes the wait there fails on any Mac, not only on a narrow one, and every `Blocking.run` in the app target (`Sources/Awaaz`, the only folder `ConcurrencyEscapesTests` scans) is listed for review beside its detached tasks. `BlockingCallsTests` fails on a wait on another process (an Accessibility copy, the keychain, a Core Audio device or tap starting or stopping, `flock`) inside an async function, a `@concurrent` one or a task, outside `Blocking.run` or a Dispatch closure, with or without a module in front (`Darwin.flock`), and lists each such call by its text with the queue that reaches it. A wait inside a synchronous helper that a task calls is out of a source scan's reach.

### D66. Every public log value is reviewed

Where: `Tests/AwaazTests/LogPrivacyTests.swift` (LogPrivacyTests.reviewed)

A log value is redacted unless it says `privacy: .public`, so each one is listed by the expression it logs, per file, with what they carry: ids, timings, counts, states and fixed phrases, nothing a person said, typed or had on screen. A new one fails until it is reviewed there, even one swapped in for a listed one, and a listed one that is gone fails as stale. Some name a path in the app's own folders, which holds the account's name.

### D67. Heard, typed and screen text is public only in Dev

Where: `Tests/AwaazTests/LogPrivacyTests.swift` (LogPrivacyTests.publicTextOutsideDev)

A value named for text (heard, written, typed, pasted, final, before, after, text and the like) is logged public only inside an `if AppFlavor.current == .dev` branch, so Awaaz Dev shows a fix's or the screen words' before and after while Awaaz keeps them redacted (ADR 0009 D22). The check goes by the value's name, so text under another name is caught only by the review of D66.

### D68. Only the model download reaches the network

Where: `Tests/AwaazTests/LocalOnlyTests.swift` (LocalOnlyTests)

Awaaz is local-only: nothing leaves the Mac. The statements that can reach the network (URLSession, Network's connections, listeners and browsers, CFSocket and CFStream, an http, https, ws or wss address) are listed per file by their text, addresses included, so a changed host fails, and today they are the English model's download from its pinned address, plus a link inside a log message of copied FluidAudio code. A new one fails until it is reviewed there, even one swapped in for a listed one, and a listed one that is gone fails as stale. The remote API's Unix socket stays on the Mac and is not counted.

### D69. Menus and modal windows start outside a main queue job

Where: `Sources/Awaaz/Reliability/ModalLoop.swift` (ModalLoop), `Sources/Awaaz/MenuBar/AwaazStatusItem.swift` (AwaazStatusItem.showMenu()), `Sources/Awaaz/Components/ChoiceMenu.swift` (ChoiceMenu), `Sources/Awaaz/History/ExportPanel.swift` (ExportPanel.chooseFolder), `Sources/Awaaz/Pages/Settings/AppPicker.swift` (AppPicker.pick), `Tests/AwaazTests/ModalLoopTests.swift` (ModalLoopTests), `Tests/AwaazE2ETests/PanelMenuTests.swift` (E2E.PanelMenu)

A menu that is open, an open panel's `runModal` and a status item's `performClick` each run a loop of their own on the main thread until they close. Started from a main queue block, which every main actor task is, that loop never drains the main queue: the run loop does not serve the main queue again while one of its blocks is running. So nothing on the main actor runs, and the watchdog's question (D16) goes unanswered, for as long as the menu stays open. On 2026-12-08 the panel's ellipsis button opened the menu from a task during a recorded call; the menu stayed open 5 s, the watchdog took it for a freeze and restarted the app, and the meeting was marked as stopped early. Every such loop starts through `ModalLoop`, which hands it to the main run loop as a block of its own in the common modes, outside any main queue block, so the main queue keeps answering while the menu or window is open. Where the caller wanted an answer back (the folder or app chosen), it now comes in a closure. `ModalLoopTests` shows, each in a process of its own (D70), a loop inside a main actor task holding the main queue, and one started through `ModalLoop.run` or `ModalLoop.click` (with a press that takes no input on a button in no window) letting it answer. No test outside E2E opens a real menu or a status item, since the unit and UI tests run on a Mac someone is using. The real menu is proved in E2E, which runs when no one is at the Mac: `PanelMenu` records a call, opens the menu from the panel's button, holds it open 8 s and starts a request for the app's meeting list at each second of the hold over the remote socket, which passes the main actor. Every request must succeed and answer, as many must have started as whole seconds actually passed, so a slow runner counts against its own time and not a fixed number, none may take 5 s, where the installed app would restart (the E2E app runs no watchdog, D2), and the call must store a line while the menu is open. The stall limit stays 5 s: a menu is not a reason to wait longer for a frozen app.

### D70. A run loop spins only where nothing else waits on it

Where: `Tests/AwaazTests/ModalLoopTests.swift` (ModalLoopScanTests.everyNestedLoopIsReviewed, ModalLoopTests.reviewed, ModalLoopTests.inChild), `Tests/AwaazTestSupport/TestingHelper.swift` (TestingHelper.run(filter:adding:within:))

A run loop spun inside a main actor job runs whatever the run loop holds, a `ModalLoop` block included, inside that job, so the block's loop holds the main queue again. On 2026-12-08 the CI test job failed once this way: one test spun the main run loop for 2 s inside a main actor job, and another test's `ModalLoop` block ran inside it, so that test's main queue never answered; alone, it passed every time. A spin of 2 s also holds every main actor test in the process. So one scan reads the whole text of every source and test file, strings included, for every way to start a nested loop: `popUp(` with any arguments, `popUpMenu(`, `performClick` (a call or a selector), a call to `accessibilityPerformPress()`, `runModal`, `popUpContextMenu`, `NSPrintOperation`, `RunLoop ... .run(`, `.run(mode:` or `.run(until:` on a run loop held in a variable, `CFRunLoopRun`, `waitUntilExit` (which spins the current run loop until the process ends), `nextEvent(matching:`, `trackEvents(matching:` and `acceptInput(forMode:`, across line breaks. Each file that has one is listed with how many and why: `ModalLoop` itself, threads that run their own run loop (the hotkey tap, the field watcher, the E2E presence listener), and `ModalLoopTests`, whose checks that spin each run in a child process through `TestingHelper.run`, alone. The parent waits for its child off the main actor, through the process's termination handler, with a deadline that stops the child and counts the run as failed; the child passes only if it exited 0, ran a test and printed the marker its check writes as it finishes, so a check that never ran cannot pass. The UI test target is not counted: it renders with short spins of the main run loop, one test at a time under the serialized Offscreen UI suite, and the scan checks that it has no other top level suite and starts no `ModalLoop`. A comment that names a loop counts too, which errs to the safe side.

### D71. One menu or modal window at a time

Where: `Sources/Awaaz/Reliability/ModalLoop.swift` (ModalLoop.run), `Tests/AwaazTests/ModalLoopTests.swift` (ModalLoopTests.aSecondRequestWhileOneIsQueuedIsDropped, ModalLoopTests.aRequestFromInsideAnOpenLoopRunsWhileItIsOpen)

A second request while one loop is queued and not yet started is dropped. Two clicks that land before the run loop gets to the first, as a double click on Export All while the main thread is busy, would otherwise queue two loops, and the first one's nested loop would run the second inside it: a second Choose Folder window over the first. Before `ModalLoop`, the second click went to the open window or menu, so dropping it keeps what a person saw. The mark clears as the block starts, not when it returns, so a request made from inside an open loop, as a menu item whose action opens a chooser, runs inside that loop while it is open, as it did before `ModalLoop`.

### D72. Every request to another app's Accessibility reviewed

Where: `Tests/AwaazTests/BlockingCallsTests.swift` (BlockingCallsTests.accessibilityRequests, BlockingCallsTests.reviewedHelperCalls)

A request to another app's Accessibility waits for that app's answer, up to the 0.2 s messaging timeout each (ADR 0005 D213), so it blocks its thread like any wait: an app that stops answering held Awaaz's main thread for that long per read at every paste and undo (issue #4). So each file that makes one is listed with the thread it runs on, and none is main actor code: not in the app target, whose code defaults to the main actor, and not in a file that declares `@MainActor`. Those requests sit behind synchronous helpers (AccessibilityFocusReader, AccessibilityLandingFinder, SystemAccessibility, called on the type or on an instance made in place) and the readers' protocols (FocusReading, FieldEditing, LandingFinding, AccessibilityReading), so a second scan finds each call to them written in main actor code: in the app target unless inside a `nonisolated` or `@concurrent` declaration, and anywhere under a `@MainActor` declaration or `MainActor.run`. A call written inside a closure given to `AccessibilityRequests.ask`, `Blocking.run` or `Task.detached` runs off the main actor; callers name the app they ask through `AccessibilityRequests` (ADR 0005 D254), which runs the request off the main thread for any app but this one. Any other call in main actor code is listed, by count per file, with its reason. Both scans read source files, not callers: they see where a call is written, not who reaches it. A synchronous function that asks and is called from main actor code elsewhere, as the take's context read at hotkey down, or a closure stored and called later, is out of their reach unless the call is written in main actor code too; the list names the ones known.

### D73. Quit closes the store before the process exits

Where: `Sources/Awaaz/App/Quit.swift` (Quit.answer, Quit.close, Quit.storeClose, Quit.reply(to:)), `Sources/Awaaz/App/AppState.swift` (AppState.quit, AppState.openStore), `Sources/Awaaz/App/AwaazApp.swift` (AppDelegate.quit, AppDelegate.applicationShouldTerminate(_:)), `Sources/AwaazStore/TakeStore.swift` (TakeStore.close), `Sources/AwaazStore/StoreQueue.swift` (StoreQueue), `Sources/AwaazStore/TakeStoreError.swift` (TakeStoreError.closed), `Tests/AwaazTests/QuitTests.swift` (QuitTests), `Tests/AwaazStoreTests/TakeStoreTests.swift` (TakeStoreTests.everyAccessAfterCloseThrowsClosedInsteadOfReachingTheDatabase)

The GRDB build the app uses (DuckDuckGo GRDB.swift 3.0.0, SQLCipher 4.7.0) registers `sqlcipher_atexit` with `atexit` and `sqlcipher_fini` as a module terminator, and both tear SQLCipher's own state down while `exit` runs, so a database that is used or closed then touches freed memory; the test process crashed that way (ADR 0013 D430). Nothing in the app kept store work from overlapping `exit`: AppKit calls `exit` right after `applicationWillTerminate`, the store stayed open, and work on it runs on other threads: a take's save, learned fixes, a prune after a stored take or a change of setting, a meeting's lines and its sorting, Delete All, the history and Meetings reads, a remote request, and the store's own opening at launch. Only a meeting's drain (ADR 0017 D14) and Export All (ADR 0007 D108) were waited for. An access that ran as the person quit, logged out or restarted could crash inside SQLCipher on the way out, which the person would see as a crash report after Quit, or be cut off, which SQLite rolls back at the next open, so the last write is lost rather than half written. That is inferred from D430's crash and the code; no crash of the app at quit has been seen.

Quit now has one owner. `applicationShouldTerminate` hands it to `AppState.quit` and replies only when that returns. The quit stops learning (ADR 0005 D2), waits for the meeting's drain and Export All as before, writes the meeting's end and Don't keep's delete, which ran at `willTerminate` before, and then closes the store, after the store's opening if that is still under way. `TakeStore.close` closes the database through `StoreQueue`, the one way the store reaches it: every read, write and transaction takes the gate's lock, checks that the store is open and runs while holding it, and `close` takes the same lock, so it starts only when the access in flight has ended, and that access lands whole. Every access after it throws `TakeStoreError.closed` before it reaches GRDB, so a save that comes later writes neither its row nor its sealed audio. GRDB's own guard is not enough: `close()` promises that every later access throws `SQLITE_MISUSE` (GRDB 7.4.1, the version DuckDuckGo GRDB.swift 3.0.0 builds, `GRDB/Core/DatabaseReader.swift` lines 73 to 75), and `inDatabase` does (`Tests/GRDBTests/DatabaseQueueTests.swift`, testClose), but `DatabaseQueue.read` (`GRDB/Core/DatabaseQueue.swift` lines 228 to 233) goes through `Database.isolated(readOnly:_:)`, which calls `sqlite3_get_autocommit(sqliteConnection)` with the connection already nil (`GRDB/Core/Database.swift` line 1515), so a read after close dereferences a null pointer. CI hit it: on #166's first run (48933465968) the test process died of SIGSEGV at address 0x65 in `sqlite3_get_autocommit` under `DatabaseQueue.read`, from a read this record's tests made after close. The store has no GRDB observation, so reads, writes and transactions are every way in. AppKit then exits with no connection open.

The close waits at most 3 s (`Quit.storeClose`), and the wait runs on the main actor and a Dispatch queue, never the Swift pool: store calls from `@concurrent` work, such as learning reading its rules, block a pool thread while a write holds the store, and on #166's flake gate (run 48934487717, rounds 8 and 9, 3 cores) the bound's timer and the close, then pool tasks, got no thread until a write held in the test gave up after 120 s, so every QuitTests test took 34 to 120 s. An access that outlasts it, such as a shorter retention time deleting a large history or a write waiting on another process that holds the file, keeps the connection open, so the app does not call `exit`: it stands the crash helper down as `applicationWillTerminate` would (D5) and ends with `_exit(0)`, which runs no exit handlers, so SQLCipher is never torn down under the running access, and SQLite rolls its transaction back at the next open. A SIGTERM, such as `script/release.sh`'s `pkill` (ADR 0014 D75), and a Force Quit, a SIGKILL, end the process without exit handlers too, so they cannot crash in SQLCipher, and what they cut off is rolled back. The app does not opt into sudden termination, so a logout or a restart asks `applicationShouldTerminate` like Quit does. Headless jobs (ADR 0010 D24) end through `Quit` too (D74).

`QuitTests` drive the delegate's answer with `AppState.quit` over a real encrypted store. A write of two takes that is held between them when Quit comes gets no reply while it is held, then a reply after it is released, with the store closed at the reply and both takes in the store when it is opened again; a save after Quit throws `TakeStoreError.closed` and leaves no row and no sealed audio; a write held past the bound gets a reply that the store is not closed, which the app turns into `_exit`; the test then abandons the write, as `_exit` cuts it off, and checks that the close still ends and that neither take is in the store when it is opened again. An earlier version released the write after that reply and expected both takes: it tested a process that keeps running after quit gave up, which the app never is, and on #166's flake gate (run 48937732798) it failed in 8 of 10 rounds because the held write gave up before the test released it and was rolled back. The flake gate does not print the write's error, so the give-up is inferred from the rollback and from every line before it passing. `TakeStoreTests` close a store and then read, write, save, delete, sweep audio and write asynchronously, and each throws `TakeStoreError.closed`.

### D74. Every way the process ends goes through Quit

Where: `Sources/Awaaz/App/Quit.swift` (Quit.headless, Quit.run, Quit.Ending, Quit.end, Quit.cutOff, Quit.reply(to:)), `Sources/Awaaz/App/HeadlessStore.swift` (HeadlessStore), `Sources/Awaaz/App/AwaazApp.swift` (HeadlessDelegate, AwaazMain.runHeadless), `Sources/Awaaz/App/AppState.swift` (AppState.runReplay), `Sources/Awaaz/Tools/Replay.swift` (Replay.run, Replay.exportTakes), `Sources/Awaaz/Tools/VocabularySync.swift` (VocabularySync), `Sources/Awaaz/Tools/ScreenCheck.swift` (ScreenCheck.run), `Sources/Awaaz/E2E/E2EMode.swift` (E2EMode.prepareLaunch), `Sources/Awaaz/E2E/ProbeLaunch.swift` (ProbeLaunch.runIfAsked), `Sources/Awaaz/Reliability/HangWatchdog.swift` (HangWatchdog.restartAfterStall), `Tests/AwaazTests/ProcessEndTests.swift` (ProcessEndTests), `Tests/AwaazTests/QuitTests.swift` (QuitTests.aHeadlessJobEndsOnlyAfterItsStoreIsClosed, QuitTests.aHeadlessJobThatOpensNoStoreEndsWithItsOwnCode, QuitTests.aQuitDuringAHeadlessJobWaitsForItsWriteAndClosesItsStore), `script/registries.py` (EXIT)

D73 closed the store at Quit, but only for a launch with the app's delegate. A headless launch (ADR 0010 D24), such as `--replay`, `--export-takes`, `--import-vocabulary`, `--remove-words`, `--export-vocabulary` and `--read-screen` with `--heard`, opened a store of its own through `StoreOpener.open` and ended with `exit` straight from `AppState.runReplay`, eleven calls in all, with that store never closed. It had no delegate either, so a logout, a restart or a quit sent to it went to AppKit's own `terminate`, which calls `exit` at once, while the job could be writing on another thread: `Replay.run` saves its take from the Swift pool. That is the overlap D73 describes, an access during `exit` touching SQLCipher's freed state. The E2E launch check (`exit(64)`), the system audio probe (`exit(0)`) and the freeze restart (`_exit(1)`) ended the process on their own too.

Every end now goes through `Quit`. A headless job is a throwing function of a `HeadlessStore`, started with `Quit.run`, which prints a failure to standard error and makes it exit code 1. The job runs in a task at `.userInitiated`, the priority `--prewarm` had for the model compile (ADR 0002 D4), for every job, since `--replay` and `--transcribe` load models too. `HeadlessStore` opens the store the first time the job asks for it, through `StoreOpener.open` without sweeping the scratch folder as before, so jobs that never touch the store, such as `--prewarm`, `--transcribe` and `--listen`, still open none. When the job returns, `Quit.headless` closes that store with `Quit.close`, the same gate and 3 s bound as D73, and only then does `Quit.end` call `exit` with the job's code; a store still busy at the bound ends with `Quit.cutOff`, which stands the crash helper down and calls `_exit` with the job's code, as `Quit.reply(to:)` does for the app. `Quit.run` also makes the job's close the quit that `AppDelegate.quit` holds, and a headless launch now sets `HeadlessDelegate`, whose `applicationShouldTerminate` answers through `Quit.reply(to:)` like the app's delegate, so a quit during a job waits for the access in flight and closes the job's store before AppKit exits; the job's next access throws `TakeStoreError.closed`. The E2E launch check and the probe run before any store opens and end with `Quit.end`. The freeze restart ends with `Quit.cutOff(1)`: its main thread is stuck, so no close can run, and D24 keeps exit handlers out.

`ProcessEndTests` keeps it so. `everyExitGoesThroughQuit` counts each call to `exit`, `_exit` or `abort` in Sources, with or without a module prefix, and allows only `Quit.end` and `Quit.cutOff` in `Quit.swift` and the one `exit` in each of `awaaz` (AwaazCommand) and the relaunch helper (AwaazRelaunch), processes of their own that never open the store; `script/registries.py` ports the scan so the lint fails before CI does (ADR 0014 D125). `everyStoreIsOpenedWhereQuitClosesIt` allows `StoreOpener.open` only in `AppState.openStore` and `HeadlessStore`, the two stores a quit closes. On main both failed: eleven `exit` calls in `AppState.swift`, one each in `E2EMode.swift`, `ProbeLaunch.swift` and `HangWatchdog.swift`, and `StoreOpener.open` in `Replay.swift`, `VocabularySync.swift` and `ScreenCheck.swift`. `QuitTests` run a job over a real encrypted store: a job that saves a take ends closed with its code and the take in the store when it is opened again; a job that opens no store ends at once with its code; and a quit while the job's write is held gets no reply until the write is released, then replies with the store closed and both rows stored. These tests make no `AppState`, whose work on the Swift pool reads its store: on this PR's first run (49425205443) they did, and with a third store held, every QuitTests test took about 123 s, against 23 to 47 s on main, until a held write gave up at 120 s, so the bound test got a reply that the store closed. That it is the pool starvation D73 describes on #166's flake gate is inferred from the matching times, not traced.

### D75. Code on the Swift pool reaches the store only through a Dispatch queue

Where: `Sources/AwaazStore/TakeStore.swift` (TakeStore.onQueue(_:)), `Sources/Awaaz/FixAWord/FixLearning.swift` (FixLearning.weigh, FixLearning.recordFirings, FixLearning.refreshReach), `Sources/Awaaz/Meetings/MeetingCoordinator.swift` (MeetingCoordinator.open, start, mark, stop, sort, saved, hearVoices, keepSpeakers, nameFromCalendar, store), `Sources/Awaaz/Meetings/MeetingCoordinator+Speakers.swift` (MeetingCoordinator.completeSorting, keep), `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.Parts.save), `Sources/Awaaz/Take/TakePruner.swift` (TakePruner.remove), `Sources/Awaaz/History/HistoryModel.swift` (HistoryModel.exportAll), `Sources/Awaaz/Tools/Replay.swift` (Replay.run, Replay.exportTakes), `Sources/Awaaz/Tools/ScreenCheck.swift` (ScreenCheck.run), `Tests/AwaazTests/BlockingCallsTests.swift` (BlockingCallsTests.noStoreAccessHoldsAThreadOfTheSwiftPool, BlockingCallsTests.runsOnTheSwiftPool(_:)), `Tests/AwaazTests/StorePoolTests.swift` (StorePoolTests)

`ChildProcessTests.noChildStartedBesideAnotherHoldsItsInputOpen` failed its one-minute time limit on #175's flake gate (run 49413291193, 2026-12-14, round 2 of 3), and ChildProcessTests had failed the same way before (#140's gate, run 48612523534, and Sweep run 48500500277, both 2026-12-10, which ADR 0013 D421 traced to three scans filling the pool). The test's own work takes a few seconds under the gate's load: it passed in 6.4 s in a probe round. Every round of those runs, passing rounds too, has a stretch of 60 to 100 s in which no test of AwaazTests ends, and a test with a time limit that runs across it fails. A probe branch sampled the test process every 15 s through two loaded rounds of the gate (run 49421458759) and caught two causes. In one, every queued scan holds one of Swift Testing's 16 run slots while it waits for a scan turn (D421's trait runs inside the slot), so for 50 to 90 s only the two scans run and no other test starts; that delays tests but stops none that is running, since a time limit counts from the slot. In the other, the app's own code waited on the store on threads of the Swift pool: `FixLearning.records(in:)` is `@concurrent` and calls `TakeStore.replacementRecords()`, which takes the store's lock (D73) and waited there for 50 s and more while `QuitTests` held a write open, as a slow write or Quit's close holds it in the app. At 206 s of the second round two such reads, one per `QuitTests` app, held two of the runner's three pool threads and a scan held the third, so no task in the process could run. #175's failing round matches it: `QuitTests.aWriteThatOutlastsTheBoundRepliesNotClosedAndLeavesNoRows` ran from before the stall began until it ended, and ended with the stress test.

The pool has one thread per core and never adds one for a thread that waits (D65), so in the app the same wait stops every task, the transcript's included, once as many store reads or writes as there are cores wait behind one slow access. Code on the pool now reaches the store through `TakeStore.onQueue(_:)`, which runs the access on a user-initiated Dispatch global queue through `Blocking.run`, as the store's async write already did; Dispatch adds a thread for one that waits. That covers each `@concurrent` store helper (the learned rules' reads and the fix learning, a meeting's create, lines, bookmarks, title, live speakers, end and sorting, a take's save, the pruner, Export All, and the replay, export and screen check tools) and the synchronous helpers they call (`MeetingCoordinator.append`, `keepLive` and `voiceprints(in:)`). Main-actor code that reads the store synchronously waits on the main thread, not on the pool, and is not changed here. `BlockingCallsTests.noStoreAccessHoldsAThreadOfTheSwiftPool` finds a call to a `TakeStore` method, by the names TakeStore's files declare public or package, on a receiver named like a store, made from a `@concurrent` function, a nonisolated or actor-isolated async function, a `Task.detached`, or a `Task` in a nonisolated function, unless it sits in `onQueue`, `Blocking.run` or a Dispatch closure; it cannot see a synchronous helper such code calls, a store under another name, or a closure's own isolation. `StorePoolTests` holds a write open, starts one learned-rules read per core, and checks that a task on the pool runs while the write is still held; before this change it ran only once the write was let go.

### D76. A held test fake sees a thread of the Swift pool inside a Dispatch sync

Where: `Tests/AwaazTestSupport/SwiftPool.swift` (onSwiftPool), `Tests/AwaazTests/SwiftPoolTests.swift` (SwiftPoolTests.aDispatchSyncFromThePoolStillHoldsThePool, SwiftPoolTests.aDispatchSyncFromTheMainActorIsNotThePool)

Every test fake that holds its caller until the test releases it records an issue instead when it is called on a pool thread (D65). `onSwiftPool` read only the label of the queue running the code, and inside `DispatchQueue.sync` that is the label of the queue synced onto, though the block runs on the thread that asked. A GRDB write is such a sync, so a fake held inside a write, such as `MeetingSpeakersTests`' gates in a database trigger, held a pool thread whenever the app wrote from the pool, and no issue said so. On #181's flake gate (run 49458165560, round 10 of 10) `aBacklogOfHeardPiecesIsStillSorted` gave up on its twelve lines after 120 s. It was not the cause: from 10.5 s to 125.5 s no test in `MeetingSpeakersTests` finished, the one with no speaker models included, and at 125.5 s they finished together, before the backlog test recorded its issue. `quitDuringAssignmentCanCommitTheWholeMeeting`, whose gate holds the speaker write that `MeetingCoordinator.completeSorting` makes on the pool, finished at 126.6 s, and `RegistryLintTests`, which runs its scans two at a time on the runner's three pool threads (ADR 0013 D421), ran beside it the whole round. In rounds 2, 3 and 9 the suite stopped for 22 to 26 s, and a gated sorting write test (`quitDuringAssignmentCanCommitTheWholeMeeting` or `theSortingWriteConsumesTheOriginalDeadline`) finished within 3 s of the end of each stop. The held write took the third thread; with none left, no task in the process ran, the wakes of every test's `eventually` included, until a scan let its thread go. That the hold was in a write on the pool is read from the code (`completeSorting` and `end` are `@concurrent` and write the store synchronously, and GRDB's `write` runs its block in `queue.sync`), and that it caused these stops from the matching times. Moving the app's store access off the pool is #187 (D75); this decision makes a fake see the hold. `onSwiftPool` is now also true off the main thread whenever a Swift task is running on the thread, which stays true inside a sync, so a held fake there records its issue on any Mac and the test fails by name instead of freezing the process under load. A Dispatch queue reached through `Blocking.run` runs no task, so it is still not the pool, and the main actor's thread is never the pool. `aDispatchSyncFromThePoolStillHoldsThePool` syncs onto a queue of its own from a `@concurrent` function and expects the pool; it failed before this change.

### D77. A busy sample waits until nothing is being heard

Where: `Sources/Awaaz/Reliability/HangWatchdog.swift` (HangWatchdog.hears, BusyWatch), `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.sessions), `Sources/Awaaz/Meetings/MeetingCoordinator.swift` (MeetingCoordinator.phase), `Tests/AwaazTests/HangWatchdogTests.swift` (HangWatchdogTests.aBusyReportWaitsForTheTakeAndTheMeeting)

`/usr/bin/sample` stops the whole app each time it reads the stacks. On a Regress run (53090493121, 2027-01-01) the busy report of D16 began 1.3 s into a take and took 8.2 s. The take heard "Could we instead" of "Could we move the review to Thursday morning instead?", and the press that ends it never arrived, so it listened until Escape. The app had used 52 percent of a core for a minute because setup was preparing the English model, which is when a person tries a first take. That the sample caused both losses is read from the times.

The report now waits while a take is in flight or a meeting is not idle, and is made after it if the last minute was still busy. Nothing is logged meanwhile. A take begun during a sample can still lose words: it lasts a second and a few more to attach, once an hour at most. A freeze is sampled as before, since a stuck main thread hears nothing anyway.
