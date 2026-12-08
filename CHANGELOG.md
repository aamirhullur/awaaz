# Changelog

All notable changes to Awaaz. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added

- When a call starts, a card drops from the Awaaz item: "Keep this Zoom call as text?", with Keep, Not now and Always for Zoom. Keep records the call as text, Always also records that app's calls (or that service's, for a call in a browser) without asking, and the card goes away as Not now after 15 seconds.
- Awaaz notices a call starting on its own: the Record menu lists a call as soon as its app takes the microphone, named by its service (Record Slack Huddle, Record Google Meet Call for a Meet tab in a browser). Recorders and note takers are never offered. The setting to change a call app's rule comes next.
- A small build of the app (about 30 MB) that downloads the English model once during onboarding, with its progress and a retry in onboarding and Settings, Models; English uses Apple's recognizer until it is ready.
- Names on screen: as a take starts, Awaaz reads the names and uncommon words in the window you're dictating into and uses them to fix sound-alike words for that take only, such as cloud for Claude while a chat shows Claude, or groc for Grok. Nothing read is kept. Settings, Dictionary has a switch to turn it off.
- Let other apps use awaaz, in Settings, General, off by default: scripts and agents on your Mac can have Awaaz transcribe an audio file with the bundled `awaaz` command, over a socket in its data folder that only you can open, with the models it already has loaded, for files up to two hours long. Nothing leaves the Mac, a request never pastes or saves a take, and pressing your dictation key always wins. See docs/remote.md.
- Read meetings from the `awaaz` command: `awaaz meetings list` shows recent meetings newest first, and `awaaz meetings show <id|last>` prints one as the same Markdown as Copy as Markdown, or with `--json` its fields and every line with its times, side, speaker and marks, so a script can compare it with another note taker. The running app reads them for the command, so the store's key never leaves it; it only reads, and needs Let other apps use awaaz on.
- The groundwork for meetings: Awaaz can tell apart the voices on a call as the call goes on, on this Mac, keeping no audio, and tell whether a voice is one it has a voiceprint for. Nothing in the app uses it yet.
- A Meetings page in the window: recorded calls by day, newest first, with a call still recording at the top and its lines appearing as they are heard. Open one to read who said what and when, search inside it, copy it as Markdown, or delete it with Edit > Undo to bring it back. A long stretch from one voice reads as paragraphs, each with its own time, on the page and in Copy as Markdown: once a paragraph has run 40 seconds, the next one starts where a sentence ends, never in the middle of one.
- Rename a speaker in a meeting: click a name, under the title or on any line, type the name, and every line of that voice in the meeting takes it, You and Them included. The name is kept, shows in Copy as Markdown and Export All, and Edit > Undo puts the old one back.
- Show Pill in Screenshots in the menu bar menu, so a screenshot or recording of a bug can show the pill. It stays on until you turn it off, across restarts.
- Record a call as text: while an app you opened uses the microphone, the menu bar menu offers Record <App> Call. A recorder, note taker, dictation app or noise filter on the microphone, such as Voice Memos, Granola or Krisp, a background process such as the one macOS listens for Siri with, and Awaaz itself are never offered. Both sides are written down as the call goes, on this Mac, and only the text is kept, encrypted with your takes; the call's audio is never stored. Dictation always comes first: a press mid-call is never kept waiting, and what you dictate stays out of the transcript. On speakers, the call heard back through your microphone is left out of your side. The recording stops with End in its panel or Stop Recording in the menu, or by itself once the app has let go of the microphone and the call has been quiet for 15 seconds, so muting yourself in a call that lets go of the microphone keeps it recording. Everything said before it ends is written down, and when the English model is still loading, the end waits for it. While it runs, the menu bar item is a filled capsule with the minutes so far, and the pill in the window says Recording. Click the capsule to read the call so far from both sides, every line in full: it follows the newest line, stays put while you scroll back to read, and a button jumps back to the latest line. The panel has Mark, Pause and End; right-click the capsule for the usual menu. Dictating closes the panel, so your words still go where you were typing. Mark, or Control-Option-M, saves the moment without opening anything, and Pause drops everything said until Resume, which carries on the same recording. Read them on the Meetings page; Export All also writes them, with their marks, to meetings.json.
- When a recorded call ends and is saved, a small card drops from the Awaaz menu bar item: Saved, with how long the call was and how many moments you marked, and Open, which shows that call on the Meetings page. It never takes the focus from the app you are typing in, waits while the pointer is on it, and leaves after 8 seconds, when you click the menu bar item, or when the next recording starts. VoiceOver says the call was saved and where to find it.
- Recorded calls named from your calendar: choose Name Meetings from Calendar... in the menu bar menu once and allow it (the menu offers it once an app is on the microphone or you have recorded a call), and each call you record takes the title of your calendar event that starts nearest it, from 15 minutes before you start recording to 10 minutes after, instead of the app's name. Only your own meetings count, not events on shared, subscribed or delegated calendars, nor a block of 4 hours or more such as an offsite, nor a block with no one else invited and no call link such as a focus block or a lunch, nor an event whose call link is for a service the recording's app cannot run, such as a Meet link on a call recorded in Zoom. An invite you accepted wins over one you have not answered, and when it is not clear which event the call is, such as two that fit equally or start within 2 minutes of each other, a recording started well into another meeting or just before the next one, or an invite declined on any of your calendars, the call keeps the app's name. The names of the people invited, and the companies in the event's title, then fix the words heard for them in that call's lines; a name that is also a common English word, such as an invitee named Claude, leaves what was heard as it was. Awaaz only reads your calendar, never changes it, and nothing read leaves the Mac; without access, calls are recorded and named as before.
- Who said what on a recorded call: when the call ends, Awaaz sorts the other side's voices into Speaker 1, Speaker 2 and so on, on this Mac and keeping no audio, and the Meetings page shows each line under its speaker. Your own lines stay You. Speaker sorting runs independently of dictation. If it falls behind or fails, the transcript is kept and the other side still reads Them. A call cut short by quitting Awaaz or a crash keeps its lines, unsorted, and is marked as stopped early.
- A dictionary word now catches the engine writing it as letters whose names spell it: with Emdia in your dictionary, MDA, M D A and M.D.A. become Emdia, in dictation and in meeting lines. Acronyms such as API, KPI or SQL stay as heard, as do acronyms in your own dictionary, replacements or snippets, initials before a name, as in J.R.R. Tavelmoor or JRR Tavelmoor, and letters that are part of a code or a longer word, as in MDA-2 or MDA-based.

### Changed

- Every browser built on Chromium counts as a browser, listed or not: Dia and Chromium now get the Never mute note that every tab keeps playing, and a Chromium browser Awaaz does not list remembers boxes per site and never has its window read during a meeting.
- A recorded call's lines are corrected with the names in the call app's window, as a take is with the window you dictate into: a name on a video tile or in the call's chat fixes a sound-alike heard for it, such as vilsar for Velsar. A word in the window never replaces a common English word that was heard, so "the cloud costs" stays as said while Claude is on screen. The window is read as the recording starts, again each minute and at Resume, never while paused, and never for a call in a browser, whose front window is often another page. What is read is kept only in memory until the call ends and never stored, and Settings, Dictionary, Use names on screen turns it off.
- Export All also writes meetings.json beside takes.json, and Delete All also deletes meetings, so both cover the text of recorded meetings as Awaaz starts keeping them. A meeting's audio is never stored.
- Each export uses a fresh folder, so exporting selected takes cannot carry files from a previous export. Export All keeps the app responsive while it prepares the archive.
- A smaller app: the English engine no longer brings FluidAudio's speech synthesis, diarization and text normalization along, and the app binary is less than half its size. Sorting voices in meetings brings back only the parts of FluidAudio's diarizer it runs, in a copy apart from the English engine's, and the app now carries 22 MB of speaker models for it.
- On the Privacy page, Delete All waits while a call is starting, recording or finishing.
- A take waiting for a click now shows the time left as a small ring where the clipboard icon was, instead of a bar along the bottom, and esc is shown inside the Done button, which now fades with the card and arrives with the caption.
- The English model is one 601 MB file instead of 1.1 GB: its whole-take pass and its live words share one set of weights, and on 3,947 real takes it heard exactly what the two files did.
- The macOS prompt for recording other apps' audio now also says Awaaz hears a call's audio when you record a meeting, to write its transcript, ahead of meeting transcripts.

### Fixed

- Letting go of the key right after pressing it, while the microphone was still opening, now keeps the end of what you said. The stop used to miss the take that was still starting and skip the short wait for your last words.
- A call's voices are still sorted after a long dictation mid-call or when the call starts while the speech engine loads. A couple of minutes of call heard at once used to leave the whole call unsorted, every line reading Them.
- The English model is ready about 2 s after launch instead of 30 s to 2 minutes. Every launch, and the prewarm before it, copied the model again and the Neural Engine compiled it from scratch, so a take or a call started soon after launch waited for it, and each launch left about 35 MB more in the app's caches.
- The Takes day stays where you set it when you click Previous day or Next day. The list could jump back to Today as it scrolled into place.
- Assistive technology reads the missed take count on the Today sidebar item.

- A take's playhead on the Takes page moves smoothly with every frame while it plays, and does no work while paused; before, it stepped ten times a second.
- A carried take's ring around the box under the pointer now follows the pointer as it moves, and costs nothing while the pointer is still; before, it redrew ten times a second the whole time a take was carried.
- On Takes, scrolling right after picking a day or opening a take from Today now moves the day in the header at once; before, the list ignored your scroll for almost a second.
- Undo Last Take now removes the text in Chrome, Electron apps such as T3 Code, and other web text boxes; before, it left the text selected and still said it was undone.
- Today's numbers and the missed-takes badge beside Takes start over at midnight; before, they described the day before until the window reloaded.
- Awaaz no longer opens Something changed, or shows a missing setup in the menu, when only Apple's speech model is missing for a language Awaaz hears with its own English model. That model is asked for only where Apple's recognizer hears your takes.
- A dictionary file name heard wrong in one part, such as cloud.md or clot.md for claude.md, is now written as the dictionary has it. Other file names, and the word cloud on its own, stay as heard.
- A take with nothing focused lands in your usual box again when the box's grey hint text changed, such as T3 Code's composer showing a suggested next prompt; before, it went to the clipboard with click here to paste.
- A dictionary word now catches the engine writing part of it as a digit: with fivetran in your dictionary, 5tran and 5 tran become fivetran. Before, fixing a word with a digit said it was saved to the dictionary, but the next takes still pasted the digit.
- A word awaaz adds to your dictionary from one of your fixes can no longer slip in unseen. It is listed on the Dictionary page's Learned tab as Learned in the app you fixed it in, it keeps a line with Undo under its take, and when the same fix also corrected a dictionary word, the pill tells you about both. Removing such a word puts it on Never learn.
- The pill's caption no longer shows the old and new words on top of each other as it changes state.
- A take waiting for a click now drops more reliably: a click into a box under the pill goes through to it (the pill fades out of the way), apps that are slow to move the focus are waited for, a second click is no longer ignored, and a click that misses says so. The pill now says the words are already copied, has a Done button, and pressing Cmd-V yourself ends the wait so a later click cannot paste twice.
- A locked take could keep recording with the hotkey and Escape both ignored, after a take cancelled itself just as the next one locked, or after the hotkey was changed during the take. A locked take now keeps its lock through both: the next press stops it and Escape cancels it.
- A press right after a take that was given up on while it was still finishing, as after Escape or a quiet tap, now records; before, it could fail with Recognition failed until the old take's finish returned.
- A long take cancelled while Hear long takes as you go was still hearing it no longer puts its words into the next take's text.
- Text pasted into an app you clicked into while holding the key is now recorded against that app, so Undo Last Take works there; before, it was refused because the take was recorded against the app the key went down in.
- A paste or copy the clipboard refused, as with nothing focused, no longer leaves your clipboard empty: what was on it is put back, unless it was a password or other concealed text, which is left off, and the pill and Paste again say the text could not be copied instead of telling you to paste it with Cmd-V.
- Paste again no longer hides the pill of a take you started while the app was coming back to the front.
- Changing a learned word back in two places in one message now counts once; before, that one message removed the rule as if it had been changed back in two takes.
- A pair you take off Never learn, or type a rule for yourself, starts over: undoing it once no longer puts it straight back on Never learn.
- The Dictionary's count of how often a rule fired, learned or typed, now includes the takes where the dictionary matcher wrote its word first, which for a learned rule is most of them.
- Fixes that were not yet enough to learn from are now dropped once they are too old to count, and deleting a take, or Delete All in Privacy, removes them with it.
- Undoing a take's deletion now brings back the line under it that says what its fix did, with its Undo or Add it back.
- A dictionary word at the start of a new line now gets its capital, as it does after a full stop.
- A word added to your dictionary from a fix now shows in the pill with Undo, as a learned rule does; before, it was added quietly and could keep a mishearing in every take after it. One fix adds a word only when it sounds like what was heard. Undo it twice and the same fix never adds it again, as with a learned rule.
- A learned rule now gets its notice in the pill even after three other notices in ten minutes; before, three words added to your dictionary left the next rule learned quietly.
- A word the pill said was added to your dictionary now gets a one-line note on its take in Takes, still with Always write, instead of the whole explanation again.
- A fix you put on never learn is no longer learned anyway as a phrase with the word beside it, as "tell Amire" for "tell a mirror", once you made the same fix three times.
- A phrase rule you undid twice, as "squash merge" for "squash march", is no longer learned again as the same change beside another word, as "please merge" for "please march".
- Undoing the same change once in each of two phrases, as "squash merge" and then "please merge" for "march", now counts as undoing it twice, so it is never learned again; before, each phrase was counted on its own.
- A fix with a digit in it, as "gpt4o", no longer adds the word to your dictionary when the pair is on never learn or the word looks like a typo.
- A word with a digit in it, as "gpt4o", that you undo twice from the pill is now never added again by the same fix; before, its undos were not counted.
- Dictionary words and names on screen now fix a word with "'s" and keep it, so Edne's becomes Aedne's, and Let's no longer becomes Leads while a Leads page is on screen.
- A contraction such as don't, we'll or what's no longer becomes a name on screen that sounds like it, as don't became Dundee while a chat named Dundee.
- Waking the Mac from hibernate, as after the battery runs flat, no longer restarts Awaaz as if it had frozen.
- When the English model fails to load, as it can while the Mac is busy, Awaaz tries again after 10 s and then 30 s, instead of waiting for your next take and turning it away while it loads.
- A take started right as the English model finished loading could be refused as still preparing.
- After a take failed in the English engine, the next take was turned away as still preparing; the model now loads again right away.
- When the English model's whole-take pass failed to load, takes went without it until Awaaz restarted; it is now tried again at the next take.
- Cancelling a quick press with Escape no longer counts as a tap, so pressing again right after holds a take instead of locking it on.
- Pressing again right after a quiet tap that was slow to finish no longer fails with Recognition failed; the new take waits for the engine to be free.
- Removing every learned word now also forgets undos of a spelling a learned word had replaced, so learning it again and undoing it once no longer puts it on never learn.
- A carried take now drops when the click lands anywhere in a web app's text box (T3 Code's composer took it only on its first line).
- A take left on the clipboard stays there after the next take pastes, instead of the clipboard coming back empty.
- A replacement also catches its possessive: "ML" to "Emil" now turns "ML's" into "Emil's".
- Copying again while the pill still says Copied keeps it up for the full time and says Copied again in VoiceOver, instead of hiding on the first copy's timer.
- After the speech model download fails, onboarding's row says it did not finish beside its Download button, instead of still saying it is downloading.
- Undoing a learned spelling that replaced an earlier one brings the earlier rule back with its own app, take, date and reverts, instead of the replacing rule's, so one you had changed back stays out of near-miss matching.

## [0.1.0] - 2026-10-28

### Added

- Hold or tap a key in any app to dictate; the take is pasted where the cursor was.
- English on Parakeet Unified with CoreML, live words in the pill and a whole-take pass at release; other languages on the speech models built into macOS.
- The dictionary: words to know, replacements, snippets and spoken commands.
- Learning from fixes: a corrected word after a paste can be learned.
- The Today and Takes pages over an encrypted history, with Paste again for takes that did not land.
- Per-app profiles, muting other audio during a take, and a microphone priority list.
- A crash relaunch helper that reopens the app and says what crashed, and a watchdog for hangs and memory.
