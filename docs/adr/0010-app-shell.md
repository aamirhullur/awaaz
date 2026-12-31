# ADR 0010: App shell

Status: accepted.

Context: The app around the take: launch, the two apps, presence in the Dock and menu bar, windows, permissions, relaunch and launch flags. Each decision below was a comment beside the code it governs. The code keeps a pointer, `ADR 0010 Dn`, where the comment was.

## Decisions

### D1. Crash relaunch helper is Foundation only

Where: `Package.swift` (AwaazRelaunch target)

The crash relaunch helper build.sh puts in Contents/Helpers; the app starts it at launch. Foundation only, so it costs a few megabytes while it waits.

### D2. Awaaz and Awaaz Dev never cross

Where: `Sources/Awaaz/App/AppFlavor.swift` (AppFlavor)

Which build is running. Awaaz is the app you dictate with, installed in /Applications by script/release.sh; Awaaz Dev is the build script/build.sh and run.sh replace all day. They differ in bundle id, so each has its own grants, settings and keychain, and in data folder, so each has its own history, dictionary and enclave key. Dev listens on Right Option by default and stands down when Awaaz holds the same key, so one press never records twice.

### D3. Unbundled flavor for swift run and tests

Where: `Sources/Awaaz/App/AppFlavor.swift` (AppFlavor.unbundled)

swift run and the test host, which have no bundle id.

### D4. Dev window titled Awaaz Dev

Where: `Sources/Awaaz/App/AppFlavor.swift` (AppFlavor.windowTitle)

The main window scene's title: the app's name in Awaaz Dev, so Mission Control, the Window menu and the app switcher never take its window for Awaaz's.

### D5. AppState is created once by AwaazApp

Where: `Sources/Awaaz/App/AppState.swift` (AppState)

Root state for the menu bar, windows and the preview panel. Created once by `AwaazApp`: opens the store, keeps the settings saved, and hands both to the coordinator. The offscreen UI tests make their own with `init(offscreen:)`, which starts nothing.

### D6. Globe key nudge follows the hotkey

Where: `Sources/Awaaz/App/AppState.swift` (AppState.settings didSet)

The Globe key row counts only for Fn, so the nudge follows the hotkey.

### D7. Retired lab keys cleared at launch

Where: `Sources/Awaaz/App/AppState.swift` (AppState.retiredLabKeys)

Lab switches earlier builds kept, now settings or gone: cleared at launch.

### D8. Pill capturable toggle persists

Where: `Sources/Awaaz/App/AppState.swift` (AppState.pillInScreenshots)

Whether screenshots and recordings can see the pill, from the menu, to capture a bug: on until turned off, across launches. Awaaz Dev's pill is always capturable.

### D10. Permissions missing includes Globe key

Where: `Sources/Awaaz/App/AppState.swift` (AppState.permissionsMissing)

Whether any of the three grants is missing, or the Globe key still acts on its own while the hotkey is Fn; the menu offers Grant Permissions until none is.

### D11. Option at menu open rebuilds menu

Where: `Sources/Awaaz/App/AppState.swift` (AppState.optionHeldAtMenuOpen)

Whether Option was held when a menu last opened; the menu bar menu shows its debug item then. Set at every menu opening, which also makes the menu's body be built again.

### D12. Window request for scene-less windows

Where: `Sources/Awaaz/App/AppState.swift` (AppState.windowRequest)

A window the shell should open, by `WindowID`; set by windows that cannot open a scene.

### D13. The app scene hands over the window opener

Where: `Sources/Awaaz/App/AppState.swift` (AppState.openMainWindow)

Opens the one window and brings it to the front; the app scene hands this over at launch, as soon as it has a scene environment to open with (D57).

### D14. Menu bar status priority order

Where: `Sources/Awaaz/App/AppState.swift` (AppState.status)

What the menu bar icon shows: missing permissions first, then the coordinator's state, then Pause Listening.

### D15. Panel capture set after init

Where: `Sources/Awaaz/App/AppState.swift` (AppState.init)

Observers do not run in an initializer, so the panel is told here.

### D16. First launch window content

Where: `Sources/Awaaz/App/AppState.swift` (AppState.showPermissions)

Brings up the first launch window: the guided first take until it is completed once, then Something changed; the menu item, and the launch check.

### D17. When the permissions window opens at launch

Where: `Sources/Awaaz/App/AppState.swift` (AppState.checkPermissionsAtLaunch)

Shown at first launch until the flow is completed, and at any launch where a grant is missing.

### D18. Preview demo launch argument

Where: `Sources/Awaaz/App/AppState.swift` (AppState.runLaunchDemo)

`--preview-demo <state>` shows one state for a few seconds and quits, for screenshots; `--preview-demo take` plays a whole take, dispatching 200 pt below the panel, and quits. Returns whether the demo took over the launch.

### D19. Replay and transcribe launch arguments

Where: `Sources/Awaaz/App/AppState.swift` (AppState.runReplay)

`--replay <audio file>` runs the pipeline on the file, through the engine a take in its language uses, prints the final text and quits; `--transcribe <audio file>` prints the raw transcript only and stores nothing, with `--accurate` (no fast results), `--engine dictation` or `dictation-accent` (the older module, with its heavy accent hint), `--engine unified` (Unified as a take hears it), `--locale <id>` and `--vocabulary <a,b,c>` (hints as a dictionary gives them) to compare engines on the same audio; `--export-takes <folder>` decrypts every take into the folder and quits; `--transcribe-list <file>` runs every audio file listed in it through one Unified recognizer, as a session's takes reuse its models; with `--engine unified` or a list, `--streaming-only` leaves the whole-take pass out. Returns whether one took over the launch.

### D20. --open takes uses remembered page

Where: `Sources/Awaaz/App/AppState.swift` (AppState.opensWindowAtLaunch)

Whether `--open takes` asked for the window at launch, for screenshots. It opens on the remembered page, so a screenshot of another page sets `Page` in defaults first.

### D21. Preview demo panel is capturable

Where: `Sources/Awaaz/App/AppState.swift` (AppState.previewDemoAtLaunch)

`--preview-demo` is a screenshot run, so the panel lets screenshots see it.

### D22. Menu bar status precedence order

Where: `Sources/Awaaz/App/AppStatus.swift` (AppStatus.init)

Missing permissions first, then a take in flight or its error, then Pause Listening: a take already listening or writing when the pause comes in still shows as one. A meeting is not a status: while one records the item is the call's capsule whatever the status says (ADR 0011 D375), even while listening is paused, since pausing stops only the hotkey.

### D23. Headless launch skips scenes, app survives close

Where: `Sources/Awaaz/App/AwaazApp.swift` (AwaazMain)

The entry point. A headless launch (replay, transcribe, export) never reaches SwiftUI's scenes: they would put an icon in the menu bar beside the real app's own. The app delegate refuses to quit when the last window closes, so closing the window or hiding the pill with the menu bar item hidden leaves the app running (the `isInserted` form of MenuBarExtra once quit it, seen 2026-09-24).

### D24. Headless launches run jobs on the bare run loop

Where: `Sources/Awaaz/App/AwaazApp.swift` (AwaazApp.runHeadless)

Runs the job AppState starts in its init on AppKit's run loop, with no scene, window or menu bar item; the job ends the process through `Quit` when it is done, after its store is closed (ADR 0012 D74).

### D25. The menu bar item is an NSStatusItem under AppKit's own name

Where: `Sources/Awaaz/MenuBar/AwaazStatusItem.swift` (AwaazStatusItem)

The item is an NSStatusItem the app makes at launch, not a MenuBarExtra, because while a call records it is a capsule that opens a panel (ADR 0011 D375), which a MenuBarExtra cannot be or do. It keeps AppKit's own name, as the MenuBarExtra it replaced did: the one item is made first every launch, so the place a Cmd-drag gave it, stored under that name, holds across the change. Its autosave name and the preferred position default are AppKit's to write, never ours. Show in menu bar sets its visibility rather than removing it.

### D26. Settings is a page, not a scene

Where: `Sources/Awaaz/App/AwaazApp.swift` (AwaazApp.commands)

Settings is a page of the main window, so the app menu's Settings item and Cmd-comma show that page rather than a Settings scene.

### D27. Closing last window never quits

Where: `Sources/Awaaz/App/AwaazApp.swift` (AppDelegate)

The app lives in the menu bar and on the hotkey, with no window most of the time, so closing the last one (the Takes window, or the preview pill hiding after a take) must never quit it.

### D28. Reopen always opens the window

Where: `Sources/Awaaz/App/AwaazApp.swift` (AppDelegate.applicationShouldHandleReopen)

Opening the app again, from Finder, Spotlight or `open -a`, opens the window: with the menu bar icon and the Dock icon both turned off it is the only way back in.

### D29. Download progress is a share from 0 to 1

Where: `Sources/Awaaz/App/EnglishDownload.swift` (EnglishDownload.Phase.downloading)

The share downloaded, 0 to 1.

### D30. Window title through navigationTitle

Where: `Sources/Awaaz/App/FlavorTitle.swift` (View.flavorTitle)

Titles the window `title`, with the app's name after it in Awaaz Dev; as `navigationTitle`, it names the window in Mission Control and the Window menu.

### D31. Menu bar and Dock presence rules

Where: `Sources/Awaaz/App/Presence.swift` (Presence)

How awaaz shows itself besides the pill: the menu bar icon, and a Dock icon with Cmd-Tab. Both are settings, on unless turned off, and never both off: Settings holds the last one on, and a launch with both off turns the icon back on. The app launches as an accessory (LSUIElement) and becomes a regular app at once when Show in Dock is on; the Dock icon then stays until Quit, with a window open or not, like any app. Window changes are read from AppKit's notifications, filtered to the app's titled windows, to hand the focus back when the last one closes; nothing is polled.

### D32. No Dock icon still fronts windows

Where: `Sources/Awaaz/App/Presence.swift` (Presence.showsInDock)

Whether the app has a Dock icon and a place in Cmd-Tab. Off, it never does, and its windows still come to the front.

### D33. A minimized window still counts as open

Where: `Sources/Awaaz/App/Presence.swift` (Presence.hasOpenWindow)

Whether one of the app's titled windows is open, on screen or in the Dock.

### D34. Focus returns to the previous app

Where: `Sources/Awaaz/App/Presence.swift` (Presence.previousApp)

The app in front before a window of ours was brought up; it gets the focus back when the last window closes.

### D35. First regular activation goes through the Dock

Where: `Sources/Awaaz/App/Presence.swift` (Presence.hasActivatedAsRegular)

Whether the app has become a regular app once already. The first time goes through the Dock, as Ice does: switching from accessory to regular while active otherwise leaves the menu bar showing the previous app's menus.

### D36. Remember the front app before opening a window

Where: `Sources/Awaaz/App/Presence.swift` (Presence.rememberFrontApp)

Notes the app in front before one of ours opens a window, so closing the last window hands the focus back to it.

### D37. Window count does not wait for key

Where: `Sources/Awaaz/App/Presence.swift` (Presence.bringForward)

A window ordered in while another app keeps the focus never becomes key, so the count does not wait for that notification.

### D38. Focus returns when last window closes

Where: `Sources/Awaaz/App/Presence.swift` (Presence.windowsChanged)

Counts the open windows again, leaving out one that is closing, and hands the focus back when the last one closes. The Dock icon stays either way. A hidden app (Cmd-H) keeps what it had.

### D39. Windowless launch takes Dock icon quietly

Where: `Sources/Awaaz/App/Presence.swift` (Presence.applyPolicy)

A launch with no window, at login say, takes its Dock icon without the focus.

### D40. Dock off keeps window in front

Where: `Sources/Awaaz/App/Presence.swift` (Presence.applyPolicy, Presence.bringForward)

Show in Dock turned off with the window open: the switch deactivates the app, and the window it was turned off in stays in front. Only open windows come forward: AppKit still lists a closed window the app keeps, such as onboarding's, and ordering it front would open it again.

### D41. Become regular Ice's way

Where: `Sources/Awaaz/App/Presence.swift` (Presence.activateAsRegular)

Becomes a regular app in front, Ice's way: the first time, the Dock is activated and the app takes the focus from it a moment later; after that, straight from the app in front.

### D42. Recheck Dock setting after the hop

Where: `Sources/Awaaz/App/Presence.swift` (Presence.activateAsRegular)

The setting may have been turned off during the hop.

### D43. Hand focus back when the last window closes

Where: `Sources/Awaaz/App/Presence.swift` (Presence.handFocusBack)

The last window closed while the app was in front: the app before it gets the focus, instead of an app with nothing on screen keeping it.

### D44. Dock hop waits 200 ms

Where: `Sources/Awaaz/App/Presence.swift` (Presence.dockHop)

How long the first activation waits on the Dock, as Ice does.

### D45. Presence rules kept pure for tests

Where: `Sources/Awaaz/App/PresencePolicy.swift` (PresencePolicy)

The rules behind `Presence`, pure so they are tested without AppKit's windows: which windows count as open, and the activation policy that follows from the Dock setting.

### D46. Dock icon stays until Quit

Where: `Sources/Awaaz/App/PresencePolicy.swift` (PresencePolicy.activationPolicy)

A Dock icon, Cmd-Tab and the app's menus for as long as the setting asks for them, with a window open or not, like any app: closing the last window keeps the icon, and only Quit takes it away. Off, the app is an accessory.

### D47. Panels never count as open windows

Where: `Sources/Awaaz/App/PresencePolicy.swift` (PresencePolicy.countsAsOpen)

Whether a window counts as open: a titled window on screen or in the Dock, such as the main window or the first launch window. Panels never count, so the pill, the preview card and the save panel come and go without taking or handing back the focus.

### D48. Menu bar held on while Dock off

Where: `Sources/Awaaz/App/PresencePolicy.swift` (PresencePolicy.holdsMenuBar)

Whether the menu bar setting is held on: awaaz keeps at least one place to come back from, so the menu bar icon cannot go while the Dock icon is off.

### D49. Both off at launch restores menu bar

Where: `Sources/Awaaz/App/PresencePolicy.swift` (PresencePolicy.launchShowsInMenuBar)

The menu bar setting to launch with: both off, from defaults an older build wrote, turns the menu bar icon back on so awaaz is never left with no way back.

### D50. Window ordering waits a turn

Where: `Sources/Awaaz/App/WindowFront.swift` (WindowFront)

Opens a scene's window and brings it in front of every app's windows. A menu bar app is rarely the active app, and an inactive app's new window stays behind the active one; the scene's window exists once the current pass ends, so the ordering, and a second activation now that there is a window to give it, wait a turn. `Presence` then gives the app its Dock icon if the settings ask for one. Every way into a window goes through here: the menu's Takes and Settings, Cmd-comma, `--open takes`, the first launch window's Open Takes, and opening the app again from Finder or Spotlight.

### D51. Menu bar label hands over openWindow

Where: `Sources/Awaaz/App/WindowFront.swift` (WindowFront.openWindow)

The scene environment's way to open a window, handed over by the menu bar label at launch, for callers that have none: the app delegate when the app is opened again.

### D52. One window, Settings is a page

Where: `Sources/Awaaz/App/WindowID.swift` (WindowID.main)

The one window: the sidebar and its pages, Settings among them.

### D53. Last take line measured at the menu font

Where: `Sources/Awaaz/MenuBar/LastTakeSummary.swift` (LastTakeSummary.init)

A candidate line is short enough when its width at the menu font is within `Brand.MenuBar.takeLineWidth`, so the menu stays as wide as the mockup whatever the words are.

### D54. Menu bar icons are template images

Where: `Sources/Awaaz/MenuBar/MenuBarIcon.swift` (MenuBarIcon)

The template images the menu bar shows for idle, listening, writing and paused, from the resource bundle; attention and error are SF Symbols at the same size. The idle and paused images are also the Awaaz mark in the call's capsule (ADR 0011 D375). Loaded once; macOS tints them for the light, dark and tinted menu bar appearances.

### D55. Icon built from 1x and 2x PNGs

Where: `Sources/Awaaz/MenuBar/MenuBarIcon.swift` (MenuBarIcon.template)

Builds one image from the 1x and 2x PNGs so the menu bar picks the right scale.

### D56. The window scene opens windows asked for from code

Where: `Sources/Awaaz/App/AwaazApp.swift` (AwaazApp.body onChange)

The window scene watches `AppState.windowRequest` from launch, so something that cannot open a scene itself, such as the first launch window's Open Takes, asks through it. The first call, at launch, also makes the menu bar item (D57).

### D57. Launch makes the item and hands out window opening

Where: `Sources/Awaaz/App/AwaazApp.swift` (AwaazApp.launch())

Once, at launch: makes the menu bar item, hands the app a way to open the window from code that has no scene environment, such as the first launch window, and opens the window when `--open takes` asked for it (D20).

### D58. Preview lab only in Awaaz Dev

Where: `Sources/Awaaz/MenuBar/MenuContent.swift` (MenuContent.previewLab)

Awaaz Dev's lab, from the next take. Awaaz has no lab.

### D59. Debug item reads Option twice

Where: `Sources/Awaaz/MenuBar/MenuContent.swift` (MenuContent.showsDebugItems)

The debug item shows only while Option was held as the menu opened. The body reads the flag the app refreshes at every menu opening, so it is built again then; the modifier flags are read here as well for a menu built while Option is down.

### D60. Window opens through the ordering step

Where: `Sources/Awaaz/MenuBar/MenuContent.swift` (MenuContent.show)

Opens the window on `page`, in front: a menu bar only app has no dock icon to do it, and a window opened without the ordering step stayed behind the active app now and then.

### D61. Onboarding rereads grants on key and Allow

Where: `Sources/Awaaz/Onboarding/OnboardingModel.swift` (OnboardingModel.refresh)

Reads the grants again, arming the hotkey once Accessibility is in; each time the window becomes key and after each Allow.

### D62. Open Takes opens before onboarding closes

Where: `Sources/Awaaz/Onboarding/OnboardingModel.swift` (OnboardingModel.openTakes)

The window opens while this one still makes the app active; then this one closes.

### D63. Try-it lands on typed text without store

Where: `Sources/Awaaz/Onboarding/OnboardingModel.swift` (OnboardingModel.textChanged)

The field changed: with the store closed no row ever appears, so the first words count.

### D64. Onboarding rereads grants when window becomes key

Where: `Sources/Awaaz/Onboarding/OnboardingWindow.swift` (OnboardingWindow)

The 560 by 480 first launch window, not resizable, with a transparent title bar. It hosts the guided first take until that is completed once, and Something changed after. The grants are read again whenever it becomes key, so a change made in System Settings shows without a relaunch.

### D65. Onboarding hosting view inside a plain view

Where: `Sources/Awaaz/Onboarding/OnboardingWindow.swift` (OnboardingWindow.init)

The content runs under the transparent title bar, so the window is the 560 by 480 the mockup draws, traffic lights inside it. A hosting view that is the content view sizes the window to its content below the title bar, so it sits in a plain view instead.

### D66. Onboarding window brought in front explicitly

Where: `Sources/Awaaz/Onboarding/OnboardingWindow.swift` (OnboardingWindow.show)

Starts a showing unless one is under way, centres the window and brings it in front of every app's windows. A menu bar app is rarely the active app, and an inactive app's windows stay behind the active one otherwise.

### D67. Login item is the source of truth

Where: `Sources/Awaaz/Pages/Settings/SettingsGeneralSection.swift` (SettingsGeneralSection.body)

The login item is the truth; the setting mirrors it. Offscreen there is none.

### D68. No sensitive values in SettingsKey defaults

Where: `Sources/Awaaz/Pages/Settings/SettingsKey.swift` (SettingsKey)

UserDefaults keys the app reads outside `AwaazCore.Settings`. Nothing sensitive lives here.

### D69. Presence keys default on when unset

Where: `Sources/Awaaz/Pages/Settings/SettingsKey.swift` (SettingsKey.showsInMenuBar)

Whether the menu bar icon shows, owned by `Presence`; on when unset.

### D70. Settings rereads permissions when window becomes key

Where: `Sources/Awaaz/Pages/Settings/SettingsPage.swift` (SettingsPage.body)

The Globe key and the speech model may have changed since the last look.

### D71. Accessibility prompt shows only once

Where: `Sources/Awaaz/Permissions/PermissionsModel.swift` (PermissionsModel.accessibilityPrompted)

The system shows its Accessibility prompt once; after that the pane is the only way.

### D72. Accessibility untrusted reads as not determined

Where: `Sources/Awaaz/Permissions/PermissionsModel.swift` (PermissionsModel.refresh)

AX reports trusted or not; it cannot tell "never asked" from "declined".

### D73. Accessibility prompt also lists the app

Where: `Sources/Awaaz/Permissions/PermissionsModel.swift` (PermissionsModel.requestAccessibility)

Asks macOS to show its Accessibility prompt, which also lists the app in the pane.

### D74. AX prompt option passed as a literal

Where: `Sources/Awaaz/Permissions/PermissionsModel.swift` (PermissionsModel.requestAccessibility)

The literal stands in for kAXTrustedCheckOptionPrompt, a C global Swift 6 will not touch.

### D75. Window reopens on the last page

Where: `Sources/Awaaz/Window/Page.swift` (Page)

The window's pages in sidebar order. The page last shown is kept in defaults so the window reopens where it was; a fresh install opens on Today. Today, Takes, Dictionary and Apps sit at the top of the sidebar, Privacy and Settings at the bottom over the mini pill.

### D76. Unknown stored page falls back to Today

Where: `Sources/Awaaz/Window/Page.swift` (Page.load)

The page stored in `defaults`, or Today when nothing valid is stored, such as the History page an older build remembered.

### D77. Exit status meanings

Where: `Sources/AwaazRelaunch/Ending.swift` (exited)

It called exit with this status: 0 for a Quit, a logout, a restart or a shutdown.

### D78. Signal endings cover crashes and kills

Where: `Sources/AwaazRelaunch/Ending.swift` (signaled)

A signal ended it: a crash (SIGSEGV, SIGBUS, SIGILL, SIGTRAP from a Swift trap, SIGABRT from an uncaught exception), a kill, or a request to stop.

### D79. Give up on crash loop

Where: `Sources/AwaazRelaunch/RelaunchPolicy.swift` (giveUp)

It crashed with `RelaunchPolicy.limit` relaunches already inside the window: a crash loop, so the app stays closed and the fault is logged.

### D80. Future relaunches drop out

Where: `Sources/AwaazRelaunch/RelaunchPolicy.swift` (recent)

The relaunches inside the window before `now`. Older ones drop out, and so do any after it, which only a clock set back can leave.

### D81. waitForEnd blocks

Where: `Sources/AwaazRelaunch/RelaunchWatch.swift` (waitForEnd)

Blocks until the app ends and says how; nil when the ending cannot be read.

### D82. Watch parent app

Where: `Sources/AwaazRelaunch/RelaunchWatch.swift` (live)

The watch over this process's parent, the app at `bundle`, logging under the app's own subsystem; nil when the bundle has no identifier.

### D83. Dock held on when menu icon off

Where: `Tests/AwaazE2ETests/ShellTests.swift` (Shell settings test)

awaaz always keeps one place to live: with the menu bar icon off, the Dock setting is held on.

### D84. Clean endings exit with status 0

Where: `Tests/AwaazRelaunchTests/RelaunchWatchTests.swift` (aCleanExitStaysClosed)

A Quit, a logout, a restart and a shutdown all end in exit status 0.

### D85. Stop signals do not relaunch

Where: `Tests/AwaazRelaunchTests/RelaunchWatchTests.swift` (RelaunchWatchTests.aStopSignalStaysClosed)

SIGTERM is the scripts' pkill before they open a new build; the others come from a terminal.

### D86. SIGKILL counts as a crash

Where: `Tests/AwaazRelaunchTests/RelaunchWatchTests.swift` (RelaunchWatchTests.aCrashRelaunches)

SIGKILL included: the kernel's kill when memory runs out is a crash to the person.

### D87. Unreadable ending never a crash

Where: `Tests/AwaazRelaunchTests/RelaunchWatchTests.swift` (RelaunchWatchTests.anUnreadableEndingStaysClosed)

The app gone before the helper could watch it: never taken for a crash.

### D88. Clean exit leaves crash guard alone

Where: `Tests/AwaazRelaunchTests/RelaunchWatchTests.swift` (RelaunchWatchTests.aCleanExitLeavesTheGuardAsItWas)

A clean exit between crashes neither counts nor clears the guard.

### D89. Every crash recorded for next launch

Where: `Tests/AwaazRelaunchTests/RelaunchWatchTests.swift` (RelaunchWatchTests.everyCrashIsRecordedAndNothingElse)

Every crash is recorded for the app to tell at its next launch, the crash loop's last included; an ending on purpose is not.

### D90. Failed relaunch alerts from helper

Where: `Tests/AwaazRelaunchTests/RelaunchWatchTests.swift` (RelaunchWatchTests.aFailedRelaunchAlerts)

A relaunch that fails leaves no app to tell the crash, so the helper says so itself.

### D91. Kernel wait statuses from 2026-10-04

Where: `Tests/AwaazRelaunchTests/RelaunchWatchTests.swift` (RelaunchWatchTests.aWaitStatusReadsAsTheEnding)

Wait statuses as the kernel reported them for a process watched by another (2026-10-04): a SIGSEGV, an abort, a SIGTERM and exit(7).

### D92. Test host draws as Awaaz

Where: `Tests/AwaazTests/AppFlavorTests.swift` (AppFlavorTests.theTestHostShowsNoTag)

The test host has no bundle id, so its windows draw as Awaaz's.

### D93. Apple speech model only when used

Where: `Tests/AwaazTests/PermissionsModelTests.swift` (PermissionsModelTests.speechModelOnlyWhenUsed)

2026-11-19: Apple's English model failed to download, and every launch opened Something changed although Parakeet heard every English take.

### D94. Both off at launch restores icon

Where: `Tests/AwaazTests/PresencePolicyTests.swift` (PresencePolicyTests.bothOffAtLaunchTurnsTheIconBackOn)

Old defaults, such as an install that turned the icon off before the Dock setting held it on, come back with the icon on and the fix saved.

### D95. Show Pill in Screenshots persists

Where: `Tests/AwaazUITests/FeatureTests.swift` (Features.showPillInScreenshotsIsKeptAcrossLaunches)

Show Pill in Screenshots stays on across a relaunch until it is turned off; it used to switch itself off at every launch, so each release hid the pill again (2026-11-12).

### D96. Menu bar held on when Dock is off

Where: `Tests/AwaazUITests/SettingsSnapshotTests.swift` (generalMenuBarHeld)

General with the Dock icon off: Show in menu bar is held on and says why.

### D97. Dock held on when menu bar is off

Where: `Tests/AwaazUITests/SettingsSnapshotTests.swift` (generalDockHeld)

General with the menu bar icon off: Show in Dock is held on and says why.

### D98. Menu Undo Last Take undoes at once

Where: `Sources/Awaaz/MenuBar/MenuContent.swift` (MenuContent.lastTake)

The menu bar menu sends an item's action after it ends tracking, and the menu never takes the keyboard focus from the app in front, so Undo Last Take reads the field the text went to with no wait. Measured 2026-11-22 with a MenuBarExtra prototype over TextEdit, three runs: NSMenu.didEndTrackingNotification came 1 to 11 ms before the action, and at the action the system-wide focused element was TextEdit's text area. The item used to wait a fixed 150 ms first (#30).

### D99. Other apps are kept out until the person lets them in

Where: `Sources/AwaazCore/Settings.swift` (Settings.otherAppsMay), `Sources/AwaazCore/Access.swift` (Access), `Sources/Awaaz/App/AppState.swift` (AppState.apply)

Each kind of request other programs can make (hear audio files, read takes and meetings, and later change the dictionary and control recording) has its own switch, and every one is off by default; settings stored before a switch existed decode it as off, except as D104 says. The socket exists only while at least one switch is on, so with all of them off a program finds nothing to connect to and `awaaz` says the app is not reachable. Any program the person runs can then do what the switches that are on allow; that is the person's choice to make, in General, one kind at a time. Only a kind the app can serve gets a row in Settings, so no switch does nothing; the dictionary and recording kinds get theirs when their requests do. No switch ever lets a program read the snippets back (a transcribe never expands them), take audio out of the app or delete anything, and no request over the socket can turn a switch on. The switches are not sealed, though: they live in the app's preferences, and the app is not sandboxed, so a program running as the person can still edit those preferences and relaunch Awaaz with a switch on, until the switches move into the sealed store. Turning a switch off also stops what is running under it (ADR 0015 D20).

### D100. The door to other apps opens off the main actor, one change at a time

Where: `Sources/Awaaz/App/RemoteDoor.swift` (RemoteDoor)

Starting the server makes the data folder, takes the lock file and binds the socket, all system calls that may block, so each change runs on the concurrent pool. Changes chain on one task, so turning the setting on and off quickly ends in the state last chosen. The data folder is prepared as the store prepares it, owner-only (`StoreOpener.prepareFolder`), so the server's own folder check passes on a first launch before the store has opened. The door never touches the scratch folder inside it: at launch the store removes and remakes that folder while the door opens, and when the door also made it and then set its mode, a remove that landed between the two made the mode change throw, and the server never started while the switch showed on.

### D101. A remote request hears only the file its caller opened

Where: `Sources/AwaazRemote/RemoteServer.swift` (RemoteServer.handle), `Sources/Awaaz/Take/FileFeed.swift` (FileFeed.hear)

The app never opens a path for a caller. If it did, a program could get a transcript of a file it cannot read itself, with Awaaz's rights, and a file in Documents or Desktop would make macOS ask the person about Awaaz for a request they did not make. So the caller opens the file and sends the open descriptor with the transcribe line (SCM_RIGHTS); a transcribe line without exactly one descriptor is refused as `noFile`, and every descriptor the server receives is closed on every path: after the request ends however it ends, with a busy answer, with a refused or unreadable line, with any other request, and when the client goes with a line unfinished. The app reads the audio straight through the descriptor by opening `/dev/fd/<n>`, which on macOS duplicates the descriptor rather than opening the file again, so no path, permission or privacy check of Awaaz's own is involved; tried 2026-11-29 with aiff and m4a, both read whole. That shares the caller's file offset, so the app seeks to the start first. Only a regular file is heard: a pipe, socket or device could leave the read waiting forever, so it is unsupported audio. No scratch copy is made.

### D102. The Record menu offers the calls the call watch holds

Where: `Sources/Awaaz/App/AppState.swift` (AppState.menuOpened(), AppState.callApps), `Sources/Awaaz/MenuBar/CallApp.swift` (CallApp, CallApp.init(_:)), `Tests/AwaazUITests/FeatureTests.swift` (Features.aCallIsRecordedAndStoppedFromTheMenu)

The menu offers to record a call that is on a microphone. It used to read the HAL's process list each time a menu began tracking, off the main thread, and drop a read that landed late. The call watch now follows the microphone all the time to notice calls (ADR 0017 D39), so the menu offers the calls the watch already holds, named by their service (ADR 0017 D33), and opening it reads nothing; a menu left open takes a call that starts or ends at once, since the list is observed. While a meeting records the menu offers none. Opening a menu still sets the time the menu shows a recording's length from.

### D103. The window does not open by itself at launch

Where: `Sources/Awaaz/App/AwaazApp.swift` (AwaazApp.body defaultLaunchBehavior)

With no MenuBarExtra the window scene is the app's first scene, which SwiftUI would open at every launch. Awaaz starts in the menu bar, so the scene's launch behavior is suppressed and the window opens only when asked (D57).

### D104. The one old switch becomes Hear audio files, and nothing else

Where: `Sources/AwaazCore/Settings.swift` (Settings.init(olderKeysIn:))

Before each kind had its own switch, one switch, Let other apps use awaaz, let programs hear files and, once `awaaz meetings` came, read every meeting too. Settings that stored it on decode as Hear audio files on and Read takes and meetings off: the person turned it on to have files heard, before reading meetings existed or while the two could not be told apart, and letting a program read every transcript needs its own yes. Once the new switches are stored the old key is ignored and no longer written. A kind stored by a newer build that this one does not know is dropped, not fatal, so the rest of the settings still load.

### D105. Recent requests stay in memory, at most 20, without their content

Where: `Sources/Awaaz/App/RecentRequests.swift` (RecentRequests), `Sources/Awaaz/App/AppHearing.swift` (AppHearing.allows)

The person can see what other apps asked for, so turning a switch on is not a blind grant. Each request that needs a switch is noted where its switch is checked, served or refused, so the list and the decision cannot disagree. A note holds the program's name, what was asked in a few words, the time and whether it was refused because its switch was off; never what was read or heard and never a meeting's id, which would reveal its title to anyone who can open the window. The list is newest first, keeps the last 20, lives only as long as the app runs and is never written to disk or logged, so it adds nothing a later reader of the Mac could find. A status or cancel needs no switch and is not noted, and a request answered busy before its switch is checked is not either. A status tells any program running as the person, while the socket is open, whether a take or a recording holds the recognizer, so it shows when the person is dictating; it carries no words. The words in the list name what was asked (Hear a file, List meetings, Read a meeting), not what happened, because a refused or failed request did not happen.

### D106. Names from Meet is a switch of its own, off by default and not shown yet

Where: `Sources/AwaazCore/Access.swift` (Access.meetNames), `Sources/Awaaz/App/AppHearing.swift` (AppHearing.meet), `Sources/Awaaz/App/AppState.swift` (AppState.apply), `Sources/Awaaz/Pages/Settings/OtherAppsSettings.swift` (OtherAppsSettings.shown)

Letting the Meet extension's helper hand over who is on a call is a smaller grant than letting any program hear files or read meetings, so it is its own kind in `otherAppsMay`, beside them, and like them it alone opens the socket (D99) while the other kinds stay refused. It is off by default, and settings stored before it existed decode without it. Settings does not show it yet, since the extension cannot be installed from the app; a later Settings change adds the row. The app checks the switch again as each signal arrives, since a signal already queued when the person turns it off must not start a new record, and turning it off ends every Meet record at once, closing its open turns then.

### D107. The app's hearing holds the app weakly, since the app holds its door

Where: `Sources/Awaaz/App/AppHearing.swift` (AppHearing.app), `Sources/Awaaz/App/AppState.swift` (AppState.remoteDoor), `Tests/AwaazTests/OtherAppsTests.swift` (OtherAppsTests.World.run)

The app owns its door to other apps: `AppState.remoteDoor` holds the `RemoteDoor`, whose `RemoteServer` holds the `AppHearing` it asks for every request. When that hearing also held the app strongly, the four made a cycle, and an app was never freed once it had a door: in the running app that is the whole run, but every test app made with a `remoteFolder` lived on, with its coordinators and store, until the test process exited (ADR 0013 D430), so the lifetime check had to let them off. With the cycle gone the check counts them too (ADR 0013 D434): each test closes the app's door and then waits until the app and its coordinator are gone. The hearing is the part that only reaches back to the app, so it is the weak edge; the server still holds the hearing, and the hearing stays a plain value the server can copy. While the app lives the hearing finds it, so the socket answers as before. A request that arrives once the app is gone is refused: a switch reads as off, reading or hearing fails `internal`, a Meet signal is dropped, and a status says the models are missing. Holding the app's parts (settings, coordinator, meetings) instead would have kept the app's whole graph alive the same way, only less visibly.

### D108. The last take line is searched only as far as twice its room

Where: `Sources/Awaaz/MenuBar/LastTakeSummary.swift` (LastTakeSummary.head), `Tests/AwaazTests/LastTakeSummaryTests.swift` (WholeSearch, LastTakeSummaryTests.theLineIsTheOneTheWholeSearchGives)

The line is the longest start of the take that fits (D53), found by dropping words from the end, then characters of the first word. Starting from the end of the whole take made the time grow with the square of its length: 313 ms for 600 words and 1.9 s for 1,500 on a GitHub runner, on the main thread, each time the menu's body ran, which it does while the menu is closed. So the search starts from a head of the line: the first 32 characters, half as many again each time, until the head, cut and trimmed as it would be shown, is wider than twice the room. Reading stops there, so a long take, a long word and a text with no spaces all cost about the same. Going forward and stopping at the first cut that does not fit is not the same search, since a longer text can be narrower: an Arabic letter is wide at the end of a word and narrow inside it, and letters can join into one. Such a change is local, a few letters wide, so a whole room to spare rules out every longer cut. A count of characters or bytes would not, since many take no width. The tests keep the whole search and compare the two over made-up texts in many scripts.

### D109. A launch with a flag Awaaz cannot read ends with an error

Where: `Sources/Awaaz/App/LaunchFlag.swift` (LaunchFlag, LaunchFlag.all, LaunchFlag.refusal(of:), LaunchFlag.refuseUnreadable()), `Sources/Awaaz/App/AwaazApp.swift` (AwaazMain), `Sources/Awaaz/App/AppState.swift` (AppState.isHeadlessLaunch), `Tests/AwaazTests/LaunchFlagTests.swift` (LaunchFlagTests, LaunchFlagTableTests), `Tests/AwaazE2ETests/VisualTests.swift` (aLaunchAwaazCannotReadEndsWithAnError(flags:))

A command run from the binary, such as `--listen 5`, is a second process beside the app. Each flag was read where it was used, and one that did not read, such as `--listen abc`, `--listen` with nothing after it or a misspelled `--lissten 5`, was read as no command at all, so the launch went on to open the app: a second copy with its own menu bar item, hotkey and store (2026-12-29). Now the arguments are read once, before anything else runs, against one table of every flag, what each takes, and whether it is a job that ends by itself, a detail of a job, or a launch of the app. An unknown flag, a missing or unreadable value, or a detail with no job prints one line on stderr and exits 64, the usage error `--e2e` already gives. The table also says which launches are headless, a list that was kept by hand before.

Only words that start with two dashes are judged. macOS and Xcode add arguments of their own, such as `-ApplePersistenceIgnoreState YES`, with one dash, and refusing one of those would keep the app from opening. A test finds every flag written in the app's sources and fails when the table lacks it, since a flag missing from the table would be refused.
