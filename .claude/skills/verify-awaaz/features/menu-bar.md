# Menu bar

Awaaz lives in the menu bar. Its menu shows how to dictate, Pause or Resume Listening, the last take (a header and its first line), Copy, Undo Last Take, Fix a Word..., Takes..., Settings... and Quit. The mini pill shows Ready or Paused. The window can close while the app stays in the menu bar, and the Dock icon and menu bar icon can each be hidden.

## Sub-features

- `menu-items` lists every item in order. Undo Last Take is off until something was pasted this session.
- `menu-pause` pauses, and the pill reads `awaaz, Paused`. Resume brings back `awaaz, Ready`.
- `menu-copy` puts the last take on the clipboard.
- `menu-fix-a-word` opens Takes with the last take selected.
- `menu-takes` reopens a closed window on Takes.
- `menu-settings` shows Settings in the same window.
- `menu-quit` ends the app cleanly.
- `shell-dock` and `shell-menu-bar` show or hide the Dock icon (which changes the activation policy) and the menu bar icon (the app stays running).
- `shell-reopen` keeps the Dock icon after the window closes, and reopening brings the window back.

## How to get to it (user POV)

- Click the Awaaz icon in the menu bar.
- Use the app menu and the Dock icon to reopen the window.
- Settings > General has Show in Dock and Show in menu bar.

## Driving it with the E2E harness

Preconditions:

- Show in menu bar is on, which is the fixture default, so `app.statusItem` exists.
- Suite `E2E.MenuBar` in `Tests/AwaazE2ETests/ShellTests.swift`. The same file holds `E2E.Settings` (Show in Dock, Show in menu bar) and `E2E.Window` (closing and reopening the window). `E2E.Navigation` in `NavigationTests.swift` covers Settings in the same window.

- **Items.** Run `drive.sh --i-am-away --filter 'MenuBar/menuHasEveryItem'`. `app.statusMenuItems` titles are the status line, `Pause Listening`, the last take's header and first line, `Copy`, `Undo Last Take`, `Fix a Word...`, `Takes...`, `Settings...` and `Quit awaaz`, with Undo Last Take off. The status line follows Settings > Keys: the key and whether a tap or a hold dictates. With the fixture's settings it reads `Tap Right Option to dictate`.
- **Pause and resume.** Use `pauseAndResumeListening`. `pressStatusMenuItem("Pause Listening")` makes `pill.mini` read `awaaz, Paused`. `Resume Listening` makes it read `awaaz, Ready`.
- **Copy.** Use `copyPutsTheLastTakeOnTheClipboard`. Pressing `Copy` puts today's newest take on the clipboard.
- **Fix a Word.** Use `fixAWordOpensTheLastTakeInTakes`. `takes.list` shows, and `takes.detail` contains `Could we move the review`.
- **Takes.** Use `takesOpensTheWindowOnTakes`. Close the window with its close button, then press `Takes...`. The window comes back on Takes with the sidebar row selected.
- **Settings.** Use `Navigation/menuSettingsShowsTheSettingsPageInTheSameWindow`.
- **Quit, Dock and menu bar icon.** Use `MenuBar/quitEndsTheAppCleanly`, `Settings/showInDockSwitchesTheActivationPolicy`, `Settings/showInMenuBarHidesTheIconAndTheAppStays`, and `Window/closingTheWindowKeepsTheDockIconAndOpenBringsTheWindowBack`.
- **Proof.** The menu is read through Accessibility without opening it, so there is no screenshot of it. Cite the asserted titles and the pill text, and screenshot the window that a menu item opened.

## Gotchas

- `statusMenuItems` reads the menu without opening it. Opening the real menu would take the focus, which an E2E run must never do.
- The first item names the key even though the E2E build registers no hotkey tap. Pressing that key during a run does nothing in this app. Only keys the harness posts reach it.
- Hiding the menu bar icon removes `statusItem`, so later steps that use it fail. Test that last, or relaunch.
- `quitEndsTheAppCleanly` ends the session's process itself. Any step after it needs `app.relaunch()`.
