# ADR 0003: Audio capture

Status: accepted.

Context: How AwaazAudio opens the microphone, follows devices, bridges a Bluetooth headset, converts formats and mutes other audio. Each decision below was a comment beside the code it governs. The code keeps a pointer, `ADR 0003 Dn`, where the comment was.

## Decisions

### D1. Bridge: Mac mic covers a Bluetooth start

Where: `Sources/Awaaz/History/HistoryRow.swift` (HistoryRow.microphoneLabel)

How much of the start the Mac's microphone carried for a Bluetooth headset; nil when no bridge ran.

### D2. Playing apps read on appear and hover

Where: `Sources/Awaaz/Pages/Settings/NeverMuteList.swift` (NeverMuteList.playing)

The apps playing audio, read when the list appears and again as the pointer reaches Add App, so the menu is current when it opens; asking the HAL takes 40 to 220 ms, too much to poll.

### D3. Browser exceptions keep every tab playing

Where: `Sources/Awaaz/Pages/Settings/NeverMuteList.swift` (NeverMuteList.note(for:installed:isBrowser:), NeverMuteList.browsers(among:at:)), `Sources/AwaazCore/Browsers.swift` (Browsers)

Browsers play every tab as one app, so an exception for one keeps its videos playing too. A browser is what the one browser check says (ADR 0005 D13), listed or built on Chromium: the list answers as the row draws, and the installed bundles of the exceptions are read off the main actor when the list of exceptions changes, so an unlisted Chromium browser gets the note a moment later.

### D4. Microphone list reads devices before changes

Where: `Sources/Awaaz/Pages/Settings/SettingsMicrophoneSection.swift` (SettingsMicrophoneSection.body)

The devices now, before the first change arrives, so the list never opens empty.

### D5. Microphone wakes with exact zeros

Where: `Sources/Awaaz/Take/AudioPump.swift` (AudioPump.run)

A microphone waking up delivers exact zeros before real audio.

### D6. Capture end unmutes other apps

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.Session.mutedOthers)

Whether the press muted other apps' audio, which the take's capture ending unmutes.

### D7. Opening the microphone is cancellable

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.CaptureRun.opening)

The microphone opening, off the main actor; cancelled with the take, so a take dropped while it waited for the microphone never opens it.

### D8. Microphone stays ready 300s after a take

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.microphoneReadyFor)

How long the microphone stays ready after a take: dictation comes in bursts, and an always open one kept coreaudiod at 6 to 8 percent of a core all day.

### D9. Running take keeps its microphone

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.keepMicrophoneReady)

Opens, moves or closes the ready microphone for the device the next take would use. A take running meanwhile keeps its microphone; its release calls this again.

### D10. Mute other audio at the press

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.hotkeyDown)

At the press, before the microphone opens: the mute takes about 100 ms to hold.

### D11. No pre-roll after a press that muted the speakers

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.startCapture)

What the ready microphone heard before a press that muted the speakers is the video that was playing. After one that muted headphones it is the person (D223).

### D12. Microphone opens off the main actor

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.startCapture)

The microphone opens off the main actor: a task there first waited for the preview and the menu bar to redraw for the press, about 20 ms of the 70 the microphone took to run.

### D13. Capture waits for the previous microphone

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.startCapture)

The take before may still be letting go of the microphone.

### D16. Capture stop waits for its start

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.releaseCapture)

Stops the take's capture once, whether its release, a cancel or the take's end gets there first, keeps what it ran on for the store, and lets the next take in line have the microphone. A start still under way finishes first, since the engine ignores a stop that races its start; a take that never started capture has nothing to stop.

### D17. Unmute only after the tail

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.releaseCapture)

After the tail, so the take never hears the other audio come back.

### D18. Take end reopens the ready microphone

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator capture stop)

A take that opened a microphone of its own hands it back to the ready one, which stays open a while for the next take.

### D19. A take keeps the samples the capture delivers

Where: `Sources/Awaaz/Take/AudioPump.swift` (AudioPump.run), `Sources/Awaaz/Take/FileFeed.swift` (FileFeed.samples(of:)), `Tests/AwaazAudioTests/FormatConverterTests.swift` (FormatConverterTests.aBufferAlreadyInTheTakesFormatIsUnchanged)

A take's samples at `SpeechAudio.sampleRate`, mono Float32. Every buffer the capture delivers is already in that format (D157), so its samples are kept as they are. They used to go through a second converter from that format to itself, which a test shows changes no sample. A replayed file is converted from its own format, and a conversion that fails fails the read, rather than keep part of a take.

### D20. Device listener typed as one block

Where: `Sources/AwaazAudio/AudioDevices.swift` (AudioDevices)

Typed as a block so the same object is handed to add and remove. The initial device snapshot runs on the listener queue, so it cannot overwrite a newer report after a device change.

### D21. HAL string comes back retained

Where: `Sources/AwaazAudio/AudioProperty.swift` (AudioProperty.string)

The HAL hands back a +1 reference, so take it retained.

### D22. Mac mic bridges Bluetooth takes until headset ready

Where: `Sources/AwaazAudio/BridgeHandover.swift` (BridgeHandover)

Where a Bluetooth take's audio comes from, moment by moment: the Mac's microphone until the headset delivers, the headset after. A headset switching to its call profile delivers a faint burst, then up to half a second of exact zeros, before real audio. The bridge fills that gap: its buffers go out until the headset's audio is real (see `Onset`), the headset's after it, cut at that instant by host time so nothing is heard twice or lost. Buffers keep their own formats and times; `CaptureStream` makes one stream of them.

### D23. Waiting phase holds headset buffers

Where: `Sources/AwaazAudio/BridgeHandover.swift` (waiting)

The headset has spoken from `cutoff`; its buffers wait until the bridge reaches it.

### D24. Live phase drops already bridged audio

Where: `Sources/AwaazAudio/BridgeHandover.swift` (live)

The headset carries the take; its audio before `resumeAt` was already sent by the bridge and is dropped.

### D25. Headset waits 0.3 s for a stalled bridge

Where: `Sources/AwaazAudio/BridgeHandover.swift` (BridgeHandover.stall)

How long the headset holds its audio past the cutoff for a bridge that stops delivering before it gets there, after which the audio goes out anyway.

### D26. Bridge end kept in host time

Where: `Sources/AwaazAudio/BridgeHandover.swift` (bridgeEnd)

Where the last bridge buffer sent ends, in host time.

### D27. Buffer without host time goes live as is

Where: `Sources/AwaazAudio/BridgeHandover.swift` (BridgeHandover.receive)

Every cut is on host time; a buffer without it cannot be placed, so the headset takes over as it is.

### D28. Held bridge audio begins at the cutoff

Where: `Sources/AwaazAudio/BridgeHandover.swift` (BridgeHandover waiting)

The held audio begins at the cutoff.

### D29. Finish flushes held headset audio

Where: `Sources/AwaazAudio/BridgeHandover.swift` (finish)

The take ended: headset audio held for the cutover goes out, since the bridge will not reach it now.

### D30. Headset audio counts only once real

Where: `Sources/AwaazAudio/BridgeHandover.swift` (headsetSpeaks)

A headset buffer before the headset carries the take: dropped while its audio is not yet real, else the handover begins where the real audio did.

### D31. Bridge never delivered: headset goes live

Where: `Sources/AwaazAudio/BridgeHandover.swift` (BridgeHandover)

The bridge never delivered: the headset takes over from where its audio is real.

### D32. Headset resumes where the bridge ended

Where: `Sources/AwaazAudio/BridgeHandover.swift` (BridgeHandover)

The bridge already covered the start of the real audio: the headset resumes where the bridge ended, however many of its buffers that takes.

### D33. Failed slice drops the part, not the whole

Where: `Sources/AwaazAudio/CapturedBuffer.swift` (CapturedBuffer.slice)

`count` frames of `captured` from `offset`: the buffer itself when that is all of it, nil when it is nothing. A copy that cannot be made drops the part, logged: sending the whole buffer instead would play its cut part twice.

### D34. Headset onset settles for 500 ms

Where: `Sources/AwaazAudio/BridgeHandover.swift` (BridgeHandover.Onset)

Where a headset's real audio begins. Its call profile's faint burst comes before the zeros, so a first sound is not enough: the audio counts as real once it has run for `settle` with no run of exact zeros as long as `zeroRun`, which a working microphone's noise never has. `settle` has to outlast the burst: at 250 ms it did not, the burst ran 260 to 360 ms in 84 of 105 AirPods takes, the handover landed in it and the zeros after it (270 ms at the median) went into the take in place of the first words (2026-10-08). The bridge carries the take while the headset settles, so a longer settle loses nothing.

### D35. Sound stretch start in host time

Where: `Sources/AwaazAudio/BridgeHandover.swift` (start)

Where the current stretch of sound began, in host time, and its buffers so far.

### D36. Zero run spans buffers

Where: `Sources/AwaazAudio/BridgeHandover.swift` (zeros)

The exact zeros just before the next frame, across buffers.

### D37. Onset waits for settle of real audio

Where: `Sources/AwaazAudio/BridgeHandover.swift` (receive)

Takes the headset's next buffer, which starts at `time`. Returns where its real audio began and its buffers from there, once there is `settle` of it.

### D38. Bridge source carries Bluetooth start

Where: `Sources/AwaazAudio/CaptureStream.swift` (bridge)

The Mac's microphone carrying a Bluetooth take until the headset delivers.

### D39. Sent audio tracked in host time

Where: `Sources/AwaazAudio/CaptureStream.swift` (sentThrough)

Where the audio sent so far ends, in host time.

### D40. voiceThrough is in host time

Where: `Sources/AwaazAudio/CaptureStream.swift` (CaptureStream voiceThrough)

Where the last buffer loud enough to be a voice ends, in host time.

### D41. Delivery lock never nests under state

Where: `Sources/AwaazAudio/CaptureStream.swift` (CaptureStream.delivering)

Held while buffers go out, so two inputs draining at once keep the outbox's order. Never taken with `state` held, and nothing but delivery takes it.

### D42. bridgeEnded runs once off the input thread

Where: `Sources/AwaazAudio/CaptureStream.swift` (CaptureStream.bridgeEnded)

Called once, off the input's thread, when the bridge has handed over and can stop.

### D43. sentThrough is the heard instant

Where: `Sources/AwaazAudio/CaptureStream.swift` (sentThrough)

Where the audio sent so far ends, in host time: the instant the take is heard up to.

### D44. Stop reads sent and voice ends

Where: `Sources/AwaazAudio/CaptureStream.swift` (heard)

Where the audio sent so far ends and where the voice in it was last heard, in host time: what a stop needs to tell whether the take has heard the voice out.

### D45. Flush the bridge resampler at handover

Where: `Sources/AwaazAudio/CaptureStream.swift` (CaptureStream)

The bridge's resampler still holds its last few milliseconds.

### D46. Finish only after both inputs stop

Where: `Sources/AwaazAudio/CaptureStream.swift` (finish)

Sends what the handover still holds and what the resamplers still hold, and ends the stream. Buffers that arrive later are dropped. Call once both inputs have stopped.

### D47. Deliver with state lock released

Where: `Sources/AwaazAudio/CaptureStream.swift` (deliver)

Hands every queued buffer to the stream, in order, with `state` released.

### D48. Format change flushes the old resampler tail

Where: `Sources/AwaazAudio/CaptureStream.swift` (CaptureStream)

The source restarted on another format: its old resampler's tail goes first. On a meeting track, the output clock uses its latest input's host time and the difference between input and output frames received and sent. The converter can hold back audio for several input buffers, so using the newest input buffer's start for that output could place dictation after the end of its skip. A format change or a host-time discontinuity larger than one sample at the lower of the two rates drains the old tail on that clock and starts a new converter on the new input. An input with no host time drains the known tail and is dropped. A meeting track's final drain also uses its own clock. Dictation keeps its original timestamps.

### D49. Capture buffers are 20 ms, not 100 ms

Where: `Sources/AwaazAudio/ChunkAssembler.swift` (ChunkAssembler)

Gathers a device's I/O cycles (about 10 ms each, interleaved Float32) into 20 ms buffers, deinterleaved, each stamped with the host time of its first frame. 20 ms rather than the 100 ms it used to be: a take's first audio reached the pill and the recognizer a full buffer after the microphone ran, and every encoder step of the live recognizer waited for the buffer that held its end. Pure, so it is tested without a device. A cycle that does not follow on from the last one in the device's sample time (the HAL skipped cycles under load) ends the buffer filling, so a buffer never spans a gap and its host time holds for every frame in it.

### D50. Expected cycle start in device sample time

Where: `Sources/AwaazAudio/ChunkAssembler.swift` (expected)

The device sample time the next cycle should start at, nil before the first.

### D51. Assembler needs Float32 deinterleaved

Where: `Sources/AwaazAudio/ChunkAssembler.swift` (init)

An assembler for buffers in `format`, which must be Float32 and deinterleaved.

### D52. Append takes interleaved device-clock cycles

Where: `Sources/AwaazAudio/ChunkAssembler.swift` (append)

Adds one cycle of `frames` frames of `channels` interleaved samples, which began at `sampleTime` on the device's clock and at `hostTime` when known; returns the buffers it completed, oldest first. Meeting inputs end a partial chunk when the host stamp appears, disappears, or differs from the chunk's expected end by more than one input sample. This preserves the clock boundary even if the device sample clock remains continuous, so D48 can discard unstamped audio and the cutter can apply a dictation skip to the valid audio.

### D53. Capture reads the HAL directly, no AVAudioEngine

Where: `Sources/AwaazAudio/DeviceInput.swift` (DeviceInput)

Captures one input device straight from the HAL in 20 ms buffers, with no `AVAudioEngine`. A new engine binds its input node to the system default before it can be pointed at another device. With AirPods as the default that wakes their microphone, costs over a second and posts a configuration change; this opens the one device asked for and nothing else, in about the time the device takes to start. The I/O proc runs on the HAL's real-time thread, so it only copies each cycle into a ring allocated up front. A thread of its own drains the ring, builds the buffers (`ChunkAssembler`) and hands them to the sink. Host times are moved back by the device's input latency and safety offset, to when the sound reached the microphone, so two devices cut on host time line up.

### D54. Input format is Float32 deinterleaved

Where: `Sources/AwaazAudio/DeviceInput.swift` (DeviceInput.format, DeviceInput.format(for:)), `Tests/AwaazAudioTests/DeviceInputTests.swift` (DeviceInputTests.aDeviceWithManyInputsIsHeardOnItsFirstTwo)

The format buffers go out in: Float32, deinterleaved, at the device's rate, with at most two channels. `AVAudioFormat(standardFormatWithSampleRate:channels:)` returns nil for more than two (its header), so until 2026-12-22 a take on an audio interface with four or more inputs failed at every press with "input format unavailable"; it was found on a virtual microphone with 16 channels. Such a device is heard on its first two inputs, where a microphone is normally plugged in, and mixed to mono as a two-input one is. The ring still holds every channel the device sends, and the assembler picks the first two (D52).

### D55. Latency is mic to I/O proc ticks

Where: `Sources/AwaazAudio/DeviceInput.swift` (latency)

Host ticks between the sound reaching the microphone and the I/O proc's input time.

### D56. Gone means unplugged or out of range

Where: `Sources/AwaazAudio/DeviceInput.swift` (gone)

Unplugged, or out of range. The take carries on with the next microphone (D225).

### D57. Rate change from Bluetooth call profile

Where: `Sources/AwaazAudio/DeviceInput.swift` (formatChanged)

Its sample rate changed, as a Bluetooth headset's does entering its call profile; a new input on the same device reads the new format.

### D58. Start delivers on input thread

Where: `Sources/AwaazAudio/DeviceInput.swift` (start)

Starts the device, delivering buffers to `sink` on the input's own thread until `stop`. `ended` is told, once and off the audio threads, if the device stops on its own first.

### D59. Consumer thread ends when start fails

Where: `Sources/AwaazAudio/DeviceInput.swift` (DeviceInput.start)

The consumer's thread started with it and nothing else holds it: left alone it would wake on the ring for the life of the process.

### D60. Stop blocks until buffers drained

Where: `Sources/AwaazAudio/DeviceInput.swift` (stop)

Stops the device and returns once every buffer it captured, the last partial one too, has reached the sink. Safe from any thread, and a no-op when not running.

### D61. Main thread stop logs a fault

Where: `Sources/AwaazAudio/DeviceInput.swift` (DeviceInput.stop)

It waits for the consumer thread, so on the main thread it would freeze the app for as long as the consumer is stuck. BlockingCallsTests keeps the callers off it; this says so in the log should one slip through.

### D62. Cancel silences listeners

Where: `Sources/AwaazAudio/DeviceInput.swift` (cancel)

Removes the listeners; nothing is said after this returns.

### D63. Consumer thread drains the ring

Where: `Sources/AwaazAudio/DeviceInput.swift` (Consumer)

The thread that drains a device's ring into buffers for its sink.

### D64. Consumer state touched only on its thread

Where: `Sources/AwaazAudio/DeviceInput.swift` (Consumer)

Touched only on the consumer's thread, which is what makes the unchecked conformance sound.

### D65. Consumer finish drains first

Where: `Sources/AwaazAudio/DeviceInput.swift` (finish)

Ends the thread once the ring is drained and the last partial buffer is out.

### D66. I/O cycles pass through a lock-free ring

Where: `Sources/AwaazAudio/DeviceInput.swift` (CycleRing)

A single producer, single consumer ring of I/O cycles, allocated up front: the I/O proc writes without locking or allocating, the consumer reads behind it.

### D67. Write runs on the I/O thread

Where: `Sources/AwaazAudio/DeviceInput.swift` (write)

On the I/O thread: copies the first input buffer of one cycle.

### D68. Drain runs on the consumer

Where: `Sources/AwaazAudio/DeviceInput.swift` (drain)

On the consumer: hands every cycle written so far to `body`, oldest first.

### D69. Converter input reports noDataNow

Where: `Sources/AwaazAudio/FormatConverter.swift` (FormatConverter)

Nothing more this round; the converter keeps its state for the next buffer.

### D70. CaptureSource has HAL and scripted impls

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (CaptureSource)

One microphone a take reads: a HAL device in the app, scripted sources in tests.

### D71. Source ended is told once

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (start)

Starts delivering buffers to `sink`; `ended` is told once if the source stops on its own.

### D72. Source stop drains to sink

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (stop)

Stops, once every buffer captured has reached the sink.

### D73. Take state crosses threads only via the mutex

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (MicrophoneCapture.Take)

Handed between threads only through the mutex below, which is what makes the unchecked conformance sound: the signpost state is not Sendable.

### D74. The microphone is nil while one opens

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (microphone)

The take's microphone; nil for a bridged take until the headset has started, and between one microphone's end and the next one's start.

### D75. Bridge field carries Bluetooth start

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (bridge)

The Mac's microphone carrying the start of a Bluetooth take, until it hands over.

### D76. isBridged stays true after handover

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (isBridged)

Whether a bridge started for the take, which stays true once it has handed over.

### D78. Ready microphone kept open between takes

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (Ready)

The microphone kept open between takes and what it heard last.

### D79. Ring holds last second when idle

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (ring)

The last `ring` heard, oldest first, while no take is on it.

### D80. Backlog queues behind pre-roll

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (backlog)

What arrived while the take's pre-roll went in, sent after it; nil once it is in.

### D81. heardThrough in host time

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (heardThrough)

Where the last buffer heard ends, in host time.

### D82. Bluetooth keeps a fixed 450 ms release tail

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (MicrophoneCapture.tail)

How long a take keeps listening past its stop. A release lands as the last word ends, often on its last sound, so a take hears on until the voice has been quiet a moment (`ReleaseTail`). A Bluetooth headset keeps a fixed tail: its call profile reports 10 ms of input latency (AirPods) but delivers far later, so its stamps run late and its quiet cannot be placed against the release. Takes cut at the release lost their last word's end on every short take on AirPods (2026-10-01: "Merge it" heard as "More", "Merger", "Marge").

### D83. Until-quiet tail capped at 300 ms

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (MicrophoneCapture.untilQuiet)

The tail on every microphone but a Bluetooth headset. Its maximum keeps a take that talks through the release no slower than the fixed 200 ms tail and the 100 ms buffer it waited out were.

### D84. Tail grace beyond the tail

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (tailGrace)

How much longer than its tail a stop waits for audio that stopped coming.

### D85. Pre-roll before key down

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (preRoll)

How much of the audio before its key went down a take on the ready microphone hears.

### D86. Take stream holds 6.4 s of buffers

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (MicrophoneCapture.streamCapacity)

Buffers a take's stream holds for a consumer that has not caught up, as the live recognizer still finishing the take before: 6.4 s of audio.

### D87. Take start stamped at key down

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (start)

Starts a take whose key went down at host time `pressed`, with the ready microphone's audio from before it when `preRoll`.

### D88. Bridge starts before the headset

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (MicrophoneCapture.openInput)

The bridge starts first: the Mac's microphone delivers within about 50 ms while the headset is still switching profiles.

### D89. Consumer termination ends the take off-handler

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (MicrophoneCapture.startNow)

A consumer that goes away ends the take, but never inside this handler: a cancel runs it holding the cancelled task's status lock, and stopping waits for the input thread's last buffer, whose yield resumes that task and needs the same lock. Awaaz Dev hung on it for good on 2026-10-02 when a failed locked take was cancelled mid-capture. The end runs on the capture's own queue, like every other change to a take (D226). The id keeps a late end from stopping a take that started since.

### D90. Ready mic pre-roll skipped when the speakers were muted

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (MicrophoneCapture.readyInput)

A take on the ready microphone, when it is open on `device` and still hearing: it feeds the take from now on, starting with the ring's audio from `preRoll` before `pressed` (from `pressed` itself without `preRoll`, when the press muted other audio on the speakers). Nil otherwise, closing a ready microphone that went quiet or is on another device, so the take opens its own.

### D91. Backlog drains without feeding under the lock

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (MicrophoneCapture.drainBacklog)

Sends the take what the ready microphone held for it, then lets its audio go straight in. The input thread queues behind the backlog meanwhile, so the order holds without the stream being fed under the lock.

### D92. Ready buffer routing order

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (readyHeard)

One buffer from the ready microphone: into its take, behind the backlog, or the ring.

### D93. Ready microphone ending handling

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (MicrophoneCapture.ended)

A ready microphone that stopped on its own with no take on it: a new rate opens it again, and one that is gone stays closed until the next `keepReady`. A take on it carries on as on a microphone of its own (D225).

### D94. Bridge failure falls back to headset

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (openInput)

Starts the Mac's microphone for a Bluetooth take, or nil when it fails, in which case the take runs on the headset alone.

### D95. An input opened during a take races the take's end

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (openAside, aside)

Opens an input of a running take (the headset of a bridged one, or a microphone at its new rate) away from the capture's queue, so a release never waits for a device to open, and hands it to the take, or stops it again if the take ended meanwhile. One that does not start counts as lost (D225): a bridged take stays on the bridge.

### D96. Mid-take rate change reopens device

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (MicrophoneCapture.ended)

A device that changed rate mid-take is read by a new input on the same device, which `CaptureStream` converts like the old one, and the reopening counts toward the take's openings (D225). The old input is stopped first (D232), so the last buffers it held reach the take: until this the ready microphone let go of the take before its input stopped, and those buffers were dropped.

### D97. Adopt checks the take is still running

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (adopt)

Hands an input started in the background to its take, or stops it when that take is over or went on without it (D236). A bridge handed in after the headset took over is stopped, an input that ended while it was being handed over is treated as ending now, and a take that still has no microphone moves on (D226).

### D98. Bridge stop runs outside the state lock

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (MicrophoneCapture.retireBridge)

Stops the bridge once the headset carries the take, if the take is still running; its end stops it otherwise. The stop runs outside the lock, since it waits for the bridge's last buffer.

### D99. Ready microphone stays open after a take

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (MicrophoneCapture stop)

The ready microphone stays open: its audio goes back to the ring.

### D100. Mute counts holders across overlapping takes

Where: `Sources/AwaazAudio/OtherAudioMuter.swift` (OtherAudioMuter.holders)

Takes holding the mute; a take's tail can overlap the next one's press.

### D101. Tap work serialized off caller

Where: `Sources/AwaazAudio/OtherAudioMuter.swift` (queue)

Makes and tears down the tap in order, off the caller's thread.

### D102. Nothing to mute for spared players

Where: `Sources/AwaazAudio/OtherAudioMuter.swift` (OtherAudioMuter)

Only awaaz, VoiceOver, a never-mute app or, in headphones, an app on a call is playing: nothing to silence. The log says `onlyKeptPlaying` then and `nothingPlaying` when no other app plays, so a video that stayed audible in the browser of a call can be told from no video at all.

### D103. A mute still being made tears itself down

Where: `Sources/AwaazAudio/OtherAudioMuter.swift` (OtherAudioMuter)

A mute still being made sees no holder and tears its own tap down.

### D104. Unmuting tap triggers the grant prompt

Where: `Sources/AwaazAudio/OtherAudioMuter.swift` (OtherAudioMuter)

An unmuting tap, read for a moment: the grant's prompt shows, nothing goes quiet.

### D105. Output routes that count as room audio

Where: `Sources/AwaazAudio/OtherAudioMuter.swift` (OtherAudioMuter.route)

The default output's route: built-in speakers (not the headphone jack), a display or TV, or AirPlay are heard in the room.

### D106. hdpn data source is the headphone jack

Where: `Sources/AwaazAudio/OtherAudioMuter.swift` (OtherAudioMuter output kind)

'hdpn': the headphone jack.

### D107. WebKit player counts as Safari

Where: `Sources/AwaazAudio/OtherAudioMuter.swift` (OtherAudioMuter)

WebKit's player stands for Safari, whose exception covers it.

### D108. Outermost app bundle for a process

Where: `Sources/AwaazAudio/OtherAudioMuter.swift` (appURL)

The outermost app bundle the process runs from, through its executable's path.

### D109. Audio process maps to its outermost app

Where: `Sources/AwaazAudio/OtherAudioMuter.swift` (OtherAudioMuter.appPath)

The outermost ".app" in an executable's path: Chrome's helper app nested in its framework belongs to Chrome itself.

### D110. Noise floor from level histogram

Where: `Sources/AwaazAudio/ReleaseTail.swift` (NoiseFloor)

The room's level under a take, from a histogram of its buffers' levels, and how loud a buffer must be to count as a voice over it.

### D111. Histogram bins per decibel

Where: `Sources/AwaazAudio/ReleaseTail.swift` (counts)

One count per whole decibel from -100 to 0 dBFS.

### D112. Noise floor ignores levels under -90 dB

Where: `Sources/AwaazAudio/ReleaseTail.swift` (NoiseFloor.ignoredBelow)

Levels at or under this are a waking microphone's exact zeros, not the room.

### D113. Assumed noise floor is -50 dB

Where: `Sources/AwaazAudio/ReleaseTail.swift` (NoiseFloor.assumed)

The floor before enough of the take has been heard to measure it: the Mac's microphone in a quiet room sat at -44 to -49 dB.

### D114. Floor measured after a fifth second

Where: `Sources/AwaazAudio/ReleaseTail.swift` (measuredAfter)

Buffers needed before the floor is measured rather than assumed: a fifth of a second.

### D115. Voice margin in dB

Where: `Sources/AwaazAudio/ReleaseTail.swift` (voiceMargin)

How far over the floor a voice is, in dB.

### D116. Voice threshold clamped to -60 to -38 dB

Where: `Sources/AwaazAudio/ReleaseTail.swift` (NoiseFloor.voiceRange)

The voice threshold stays in this range: a silent room would otherwise count a breath as a voice, and a loud one, or a take that is speech throughout, would miss a quiet voice.

### D117. Floor is 20th percentile level

Where: `Sources/AwaazAudio/ReleaseTail.swift` (floor)

The level a fifth of the take's buffers are under, in dBFS.

### D118. ExtAudioFile disposed exactly once

Where: `Sources/AwaazAudio/TakeRecorder.swift` (Handle)

Owns the ExtAudioFile so it is disposed exactly once, on `close` or when the recorder goes away.

### D119. Encoder settings change takes a null CFArray

Where: `Sources/AwaazAudio/TakeRecorder.swift` (TakeRecorder)

Tells the file its encoder settings changed; the value is a null CFArrayRef.

### D120. Fixture silence is exact zeros

Where: `Tests/AwaazAudioTests/BridgeHandoverTests.swift` (buffer)

A buffer starting at `start` ms of host time, silent (exact zeros) for its first `silentMS`, a sine of `amplitude` after that.

### D121. AirPods call-profile burst is not headset audio

Where: `Tests/AwaazAudioTests/BridgeHandoverTests.swift` (BridgeHandoverTests.theCallProfilesBurstBeforeItsZerosDoesNotEndTheBridge)

What AirPods send entering their call profile: a faint burst, exact zeros to 560 ms, then the microphone. The burst runs about 300 ms itself (260 to 360 over 84 takes, 2026-10-08) and is not the headset's audio: the bridge carries the take through it and the zeros, so none of them reach the take.

### D122. Brief zeros stay real audio

Where: `Tests/AwaazAudioTests/BridgeHandoverTests.swift` (aBriefRunOfZerosKeepsTheHeadsetsAudioReal)

A run of zeros shorter than a millisecond is a quiet moment, not the profile's zeros.

### D123. Bridge past real audio not heard twice

Where: `Tests/AwaazAudioTests/BridgeHandoverTests.swift` (aBridgeAlreadyPastTheRealAudioIsNotHeardTwice)

The bridge ran past the start of the headset's real audio, over several of its buffers: all of them are dropped, and the headset resumes exactly where it ended.

### D124. Take end sends held audio

Where: `Tests/AwaazAudioTests/BridgeHandoverTests.swift` (theEndOfATakeSendsWhatTheCutoverHeld)

A take released while the cutover waits keeps the headset's audio it was holding.

### D125. Early end is bridge only

Where: `Tests/AwaazAudioTests/BridgeHandoverTests.swift` (aTakeThatEndsBeforeTheHeadsetIsRealIsTheBridges)

Ended before the headset's audio was real: the bridge carried all of it.

### D126. Rate change keeps one format

Where: `Tests/AwaazAudioTests/CaptureStreamTests.swift` (aMicrophoneThatChangesRateMidTakeKeepsOneFormat)

A microphone restarted on a new rate mid-take (a headset entering its call profile) still comes out in one format, with nothing lost at the switch.

### D127. Mid-cycle chunk stamped at first frame

Where: `Tests/AwaazAudioTests/ChunkAssemblerTests.swift` (aBufferStartingMidCycleIsStampedAtItsFirstFrame)

A chunk that starts mid-cycle carries the host time of that frame, not the cycle's.

### D128. Ring order across wraps

Where: `Tests/AwaazAudioTests/CycleRingTests.swift` (everySampleComesBackInOrderAcrossManyWraps)

Far past the ring's 64 slots, every sample comes back once and in order.

### D129. Ring overflow drops and counts

Where: `Tests/AwaazAudioTests/CycleRingTests.swift` (aConsumerTooFarBehindDropsCyclesAndSaysSo)

A consumer that falls a whole ring behind loses cycles, counted, rather than reading overwritten ones.

### D130. Scripted microphone double

Where: `Tests/AwaazAudioTests/MicrophoneCaptureTests.swift` (ScriptedSource)

A scripted microphone: the test delivers its buffers, can hold its start, and can make it end on its own as a device that leaves or changes rate does.

### D131. Cancelling the consumer mid-delivery must not hang

Where: `Tests/AwaazAudioTests/MicrophoneCaptureTests.swift` (MicrophoneCaptureTests.cancellingTheConsumerMidDeliveryNeverHangs())

A take's consumer cancelled while the microphone is delivering stops the microphone without hanging: the cancel holds the consumer task's lock, so ending the take inside it waited for a delivery that needed the same lock (Awaaz Dev hung on 2026-10-02).

### D132. Stop racing a cancel must not hang

Where: `Tests/AwaazAudioTests/MicrophoneCaptureTests.swift` (MicrophoneCaptureTests.aStopRacingACancelNeverHangs())

The freeze Awaaz itself hit on 2026-10-02: a double tap's cancel and the release's stop at the same moment, audio still pouring in. Fifty rounds at varied timings; every one has to finish both and stop the microphone. A hang never ends, so the ten seconds each round has is only for a loaded machine.

### D133. Tone fixture models audio between takes

Where: `Tests/AwaazAudioTests/MicrophoneCaptureTests.swift` (recent)

A tone buffer of 100 ms that began `ago` seconds before host time `now`, as the ready microphone hears between takes.

### D134. Ready microphone keeps pre-press audio

Where: `Tests/AwaazAudioTests/MicrophoneCaptureTests.swift` (MicrophoneCaptureTests.aTakeOnTheReadyMicrophoneHearsTheMomentBeforeItsPress)

The point of the ready microphone: a take on it begins with the audio from just before its press, hears on live, and leaves the microphone open when it ends.

### D135. Takes that muted the speakers skip the pre-roll

Where: `Tests/AwaazAudioTests/MicrophoneCaptureTests.swift` (MicrophoneCaptureTests.aTakeWithoutPreRollHearsOnlyFromItsPress())

A take that muted other audio on the speakers at its press hears nothing from before it: that audio is the video that was playing. In headphones the microphone did not hear the video, so the take keeps what came before the press (D223).

### D136. Next take hears only audio after last

Where: `Tests/AwaazAudioTests/MicrophoneCaptureTests.swift` (theReadyMicrophoneServesTakeAfterTake)

The next take on the ready microphone hears only what came after the last one ended.

### D137. Bluetooth headsets are never kept ready

Where: `Tests/AwaazAudioTests/MicrophoneCaptureTests.swift` (MicrophoneCaptureTests.aBluetoothHeadsetIsNeverKeptReady())

A Bluetooth headset is never held open: that holds it in its call profile.

### D138. Quiet ready microphone is reopened after sleep

Where: `Tests/AwaazAudioTests/MicrophoneCaptureTests.swift` (aReadyMicrophoneThatWentQuietIsOpenedAnewForTheTake)

A ready microphone that went quiet, as after a sleep, is closed and the take opens it anew.

### D139. Bluetooth take starts on a bridge microphone

Where: `Tests/AwaazAudioTests/MicrophoneCaptureTests.swift` (aBluetoothTakeStartsOnTheBridgeAndHandsOverToTheHeadset)

The bridge runs before `start` returns, while the headset is still starting; the headset takes over once its audio is real, the bridge is stopped, and the take is whole.

### D140. Rate change reopens the microphone

Where: `Tests/AwaazAudioTests/MicrophoneCaptureTests.swift` (aMicrophoneThatChangesRateIsOpenedAgain)

A headset entering its call profile changes rate: the capture opens it again and the take carries on in one format.

### D141. Stop waits for audio past the release

Where: `Tests/AwaazAudioTests/MicrophoneCaptureTests.swift` (aStopKeepsListeningForTheAudioAfterIt)

The last word is still arriving at the release: the stop waits for the audio past it.

### D142. Stop ends on quiet after the voice

Where: `Tests/AwaazAudioTests/MicrophoneCaptureTests.swift` (aStopEndsOnceTheVoiceHasGoneQuiet)

The voice stopped before the release: the stop ends once the quiet after it is heard, long before the tail's maximum.

### D143. Voice past release keeps take listening

Where: `Tests/AwaazAudioTests/MicrophoneCaptureTests.swift` (aVoiceStillGoingPastTheReleaseKeepsTheTakeListening)

The voice runs on past the release: the take keeps listening until it stops, then ends on the quiet after it rather than at the tail's maximum.

### D144. Resampler carries voice into first silence

Where: `Tests/AwaazAudioTests/MicrophoneCaptureTests.swift` (MicrophoneCaptureTests.aVoiceStillGoingPastTheReleaseKeepsTheTakeListening())

The resampler carries the voice's last few milliseconds into the first silence.

### D145. Mute rules for other audio

Where: `Tests/AwaazAudioTests/MuteDecisionTests.swift` (MuteDecisionTests)

A press mutes other audio only when something worth muting plays, never mutes awaaz itself or VoiceOver, and leaves the person's chosen apps playing, helpers and all. On the speakers it mutes a call too, since the take would type it; in headphones it leaves one playing (D223).

### D146. Excepted app alone mutes nothing

Where: `Tests/AwaazAudioTests/MuteDecisionTests.swift` (MuteDecisionTests.onlyACallInHeadphonesMutesNothing)

An excepted app alone is what is playing: muting everything else would silence nothing.

### D147. Helpers belong to the app bundle they run from

Where: `Tests/AwaazAudioTests/MuteDecisionTests.swift` (AudioProcess.belongs(to:) via MuteDecisionTests.aHelperBelongsToTheAppItRunsFrom)

Arc's helpers say "company.thebrowser.browser.helper", lowercase, which no prefix of the app's id matches: the app bundle they run from does (seen on 2026-10-26).

### D148. Safari covers the WebKit GPU process

Where: `Tests/AwaazAudioTests/MuteDecisionTests.swift` (AudioProcess.belongs(to:) via MuteDecisionTests.safariCoversWebKitsPlayer)

Safari plays through WebKit's shared GPU process, which runs from no app.

### D149. Bluetooth handover take end to end

Where: `Tests/AwaazTests/BluetoothTakeTests.swift` (BluetoothTakeTests)

A Bluetooth take end to end with no hardware: spoken words (from `say`) heard by the Mac's microphone at 48 kHz and by AirPods in their call profile at 24 kHz, after the faint burst and half second of zeros the profile switch delivers, joined by the capture stream and transcribed by the installed speech model. These are the takes that failed on real AirPods: first when the handover sent audio back in time, then when it took the burst for the headset's audio and the zeros swallowed the first words. Skipped where the model is not installed.

### D150. Bridged take is heard whole

Where: `Tests/AwaazTests/BluetoothTakeTests.swift` (aBridgedTakeIsHeardWholeAcrossTheHandover)

The bridge carries the burst and the zeros, the headset the rest: the take is heard whole, its first words included.

### D151. Call profile burst is 300 ms

Where: `Tests/AwaazTests/BluetoothTakeTests.swift` (BluetoothTakeTests)

The call profile's faint burst, 300 ms of it, then as long of zeros.

### D152. Buffers stamped by exact frame count

Where: `Tests/AwaazTests/BluetoothTakeTests.swift` (BluetoothTakeTests.theAnalyzerTakesAFormatChangeButNotAudioThatGoesBack)

Why the stream stamps every buffer with the exact frames before it: the analyzer fails a session whose audio goes back in time (SFSpeechErrorDomain 17, audioDisordered), as the first bridge did when its rounded stamps overlapped at the handover. A change of format alone it takes. If either expectation breaks, the platform changed.

### D153. Other audio muted during takes

Where: `Tests/AwaazTests/OtherAudioTakeTests.swift` (OtherAudioTakeTests)

With other audio muted (the default), a press over playing audio mutes it, the take skips the ready microphone's audio from before the press when the speakers were playing (that audio is the video), and the audio comes back once the take's capture ends, on a release or an Escape alike.

### D154. Muting asks for grant at once

Where: `Tests/AwaazTests/OtherAudioTakeTests.swift` (OtherAudioTakeTests.turningMutingOnAsksForTheGrantAtOnce)

Turning muting on asks for the grant then, not at the next press.

### D155. No pre-roll when the press muted the speakers

Where: `Sources/AwaazAudio/AudioCapturing.swift` (AudioCapturing.start(device:pressed:preRoll:))

a take that muted other audio on the speakers at its press, where that audio is what was playing.

### D156. Ready microphone starts a take before press

Where: `Sources/AwaazAudio/AudioCapturing.swift` (AudioCapturing.start(device:pressed:))

so a first word spoken with the press is whole.

### D157. Capture stream: one format, one timeline

Where: `Sources/AwaazAudio/AudioCapturing.swift` (AudioCapturing)

The stream's promise, which every consumer relies on: one format for the whole take (`CaptureStream.format`, 16 kHz mono Float32), and buffers back to back, each one's sample time the frames sent before it. SpeechAnalyzer fails a session whose audio goes back in time.

### D158. Transport raw value is stored in takes

Where: `Sources/AwaazAudio/AudioDevice.swift` (AudioDevice.Transport)

The raw value is what a stored take keeps.

### D159. Bridge covers the headset's call profile switch

Where: `Sources/AwaazAudio/AudioDevices.swift` (AudioDevices.bridge(for:))

opening its microphone switches it to the call profile, which delivers about half a second of silence first. Nil while the lid is closed.

### D160. Bluetooth default yields to the built-in microphone

Where: `Sources/AwaazAudio/AudioDevices.swift` (AudioDevices.pick)

A Bluetooth headset that is only the system default gives way to the Mac's own microphone while the lid is open: recording switches a headset to its call profile, which costs half a second at every take's start and hears at phone quality. On five sentences read both ways AirPods got 9.6 percent of words wrong to the Mac's 5.8, and lost a take's first two words (2026-10-20). A headset named in `priority` is still used.

### D161. Tap ceiling at -45 dBFS from 503 takes

Where: `Sources/AwaazAudio/AudioLevel.swift` (AudioLevel.tapCeiling)

on 503 real takes of under 4 s (2026-10-12), all 67 under -45 dBFS pasted a lone word or two the engine made up, mostly "Yeah.", "Uh" and "you", and the quietest spoken sentence reached -43, on the MacBook's microphone; a whispered one reached -47. AirPods speech sat over -25.

### D163. One conversion, exact stamps, yields outside the lock

Where: `Sources/AwaazAudio/CaptureStream.swift` (CaptureStream)

Every consumer works at 16 kHz mono (the live recognizer, the take's samples, the recording), so the take is converted once, here, each source through its own resampler kept across its buffers. Every buffer out is stamped with the exact frames sent before it: SpeechAnalyzer fails a session whose audio goes back in time (SFSpeechErrorDomain 17, audioDisordered), which the first bridge's rounded stamps did at the handover. A bridged take runs its buffers through `BridgeHandover` first. Thread safe: the two inputs deliver on their own threads. Buffers are stamped and queued under one lock, so the order the handover chose holds, and handed to the stream outside it: a yield resumes the consumer's task and can wait on that task's own lock, so a yield under `state` made every reader of `sentThrough` wait on the consumer too (Awaaz froze for good on 2026-10-02, a cancel holding the task's lock while the stop read `sentThrough`).

### D164. Buffer format inside capture and out of it

Where: `Sources/AwaazAudio/CapturedBuffer.swift` (CapturedBuffer)

Out of `AudioCapturing` every buffer is in one format, `CaptureStream.format`; inside capture a buffer is in its device's format.

### D165. One format converter per stream, never shared

Where: `Sources/AwaazAudio/FormatConverter.swift` (FormatConverter)

Wraps one stateful `AVAudioConverter`, so use one converter per stream rather than sharing a copy between two.

### D166. Partial buckets carry over, non-Float32 is silence

Where: `Sources/AwaazAudio/LevelBucketer.swift` (LevelBucketer.add(_:))

A partial bucket carries over to the next buffer; non Float32 data counts as silence.

### D167. Level buckets counted in samples, not arrivals

Where: `Sources/AwaazAudio/LevelBucketer.swift` (LevelBucketer)

Buckets are counted in samples, not by arrival, so a level trace advances at the audio's own pace whatever buffer size the tap delivers; four 20 ms capture buffers complete one 80 ms bucket.

### D168. keepReady is a no-op mid-take, called again after

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (MicrophoneCapture.keepReady(on:))

Keeps `device` open between takes, so the next take on it begins before its press; nil, a Bluetooth headset, or a missing grant closes the one kept open. A no-op while a take runs: the take's end calls it again.

### D169. Stop waits for the tail and for a queued start

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (MicrophoneCapture.stop())

Stops the take's inputs once they have delivered the audio past the call that the device's tail asks for, and ends its stream once everything they captured is in it. Returns what the take ran on. Stop runs on the capture's serial queue, behind any start asked before it (ADR 0012 D65), so a stop that comes while a start is queued or opening waits for that start and then stops its take; until #41 such a stop found nothing running and was ignored. A no-op returning nil when nothing is running.

### D170. Ready microphone and Bluetooth bridge in capture

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (MicrophoneCapture)

16 kHz mono on one timeline. Nothing here runs on the main thread. The microphone can be kept ready between takes (`keepReady(on:)`): it stays open into the last second of audio, and a take on it begins `preRoll` before its key went down, then hears on live. A first word spoken with the press was cut when the take opened the microphone at the press, and Hex measured a take with 450 ms kept from before the press keeping its first word even when the voice began 300 ms early. The cost is the microphone indicator, on while the app runs. A Bluetooth headset is never kept ready: holding it open holds it in its call profile, which degrades its playback too. Without a ready microphone nothing is open between takes. A take on a Bluetooth headset also opens the Mac's microphone as a bridge, which carries the take for the half second the headset spends switching to its call profile and closes as soon as the headset delivers audio (`BridgeHandover`). The bridge starts first and `start` returns once it runs; the headset starts after it in the background. A microphone that goes away or refuses is followed by the next one (D225).

### D171. Press reads the route, the scan runs queued

Where: `Sources/AwaazAudio/OtherAudioMuter.swift` (OtherAudioMuter.muteIfAudible(sparing:calls:))

Decides at the press from two quick reads, the output's route and whether anything is using it (about 1 ms), and leaves the per-process scan to the queue: asking the HAL about every process took 40 to 220 ms, too long on the main actor at a press.

### D172. Muting tap needs a reader, an aggregate device

Where: `Sources/AwaazAudio/OtherAudioMuter.swift` (OtherAudioMuter)

A tap only mutes while something reads it (a tap alone left a test tone at full level), so each mute also makes a private aggregate device on the tap with an IO proc that reads and drops it. Made in 78 ms, lets go in 9 ms (bleedrec, 2026-10-26). The tap belongs to this process, so a crash or quit brings the audio back.

### D173. Safari exception covers WebKit's GPU process

Where: `Sources/AwaazAudio/OtherAudioMuter.swift` (AudioProcess.belongs(to:))

Safari plays through WebKit's shared GPU process, which runs from no app, so Safari's exception covers it (and with it any other app's web views).

### D174. Headphone routes assumed not to reach the mic

Where: `Sources/AwaazAudio/OtherAudioMuter.swift` (OutputRoute.headphones)

since AirPods and USB headsets are the common case. The route no longer decides whether other audio is muted, only what the take may do with the sound from before its press and whether a call keeps playing (D223).

### D175. Mute returns at once, holds 100 ms later

Where: `Sources/AwaazAudio/OtherAudioMuter.swift` (OtherAudioMuting.muteIfAudible(sparing:calls:))

Mutes the other apps' audio when some is playing, and says where it played, or nil when nothing was; the apps in `exceptions` (main bundle ids) keep playing. Returns at once: the mute itself takes hold about 100 ms later. Every route it returns needs one `unmute`.

### D176. Muting beat echo cancelling on the bleed bench

Where: `Sources/AwaazAudio/OtherAudioMuter.swift` (OtherAudioMuting)

The speaker bleed bench (2026-10-26) found nothing else holds up: a Twitch stream at 69% volume reached the MacBook mic as loud as the voice and the take typed the stream (164% WER over 31 real takes); WebRTC's echo canceller removed the stream but deleted most of the voice with it (69%); muting kept the voice (12%, 7.7% with no video) and typed no word of the stream, live and on the bench.

### D177. Release tail ends on quiet, measured bounds

Where: `Sources/AwaazAudio/ReleaseTail.swift` (ReleaseTail)

A release often lands on the last word's last sound, so the take hears on past it; but most releases come after the voice has stopped, and then the wait is only silence. So the tail ends once the voice has been quiet for `quiet`, never before `minimum` and never after `maximum`. Chosen on 99 takes on the Mac's microphone (2026-10-03): the voice was still going past the release in about one take in five, and in most of the rest it had stopped well before it. A tail of at least 80 ms, then 100 ms of quiet, cut the median tail from about 250 ms to 80, and Parakeet Unified heard the same words as with the whole tail in all but one word of 2,036: a lone "One" it dropped though the word ended 280 ms before the cut. A voice that had already been quiet for `settled` when the key was let go has nothing more to say: the tail then ends as soon as the audio reaches the release, without the minimum. On 120 takes (2026-10-07) the whole-take pass heard the same words with the last 190 ms cut from a take that ended quiet, 4.0 percent wrong either way.

### D178. ExtAudioFile for the header reservation

Where: `Sources/AwaazAudio/TakeRecorder.swift` (TakeRecorder)

Built on ExtAudioFile rather than AVAudioFile because only the former exposes the header reservation: the default reserves 24 KB per file, which is three times the audio of a short take.

### D179. Muting other audio is on by default

Where: `Sources/AwaazCore/Settings.swift` (Settings.mutesOtherAudio)

A video or music on the speakers reaches the microphone as loud as a voice and is typed as the take, so it is on by default (2026-10-26). In headphones it talks over the person instead (D223).

### D180. Ready microphone off by default, key renamed

Where: `Sources/AwaazCore/Settings.swift` (Settings.keepsMicrophoneReadyAfterTakes)

Whether the microphone stays open for a few minutes after each take, so the next take hears the moment before its key went down and a first word spoken with the press is whole. Off by default: an open microphone keeps coreaudiod busy and the indicator on. Renamed from `keepsMicrophoneReady` so the old always-open default stored by earlier builds does not carry over.

### D181. Mute exceptions cover helpers via the app bundle

Where: `Sources/AwaazCore/Settings.swift` (Settings.MuteException)

its helper processes are matched through the app bundle they run from.

### D182. Bridge covers the headset call profile switch

Where: `Sources/AwaazStore/TakeRecord.swift` (TakeRecord.bridgedMs)

while the headset switched to its call profile.

### D183. A call is two tracks behind one protocol

Where: `Sources/AwaazAudio/TrackCapturing.swift` (TrackCapturing)

A call is recorded as two tracks, the call app's audio and the person's microphone, each a stream of `CaptureStream.format` buffers stamped on the host clock (D48), so the two line up without a shared device and either can be faked in tests. Meeting audio lives only in these streams and the pieces cut from them: nothing writes it to disk. `CallAudioTests` fails on a way to write to disk in AwaazAudio, AwaazMeetings or the app's Meetings folder (an audio file, `Data.write(to:)`, `createFile`, a stream or `write`) other than the dictation take's recorder's two statements, and on any other code that reaches that recorder.

### D184. A new source is spliced in on the host clock

Where: `Sources/AwaazAudio/SourceSwitch.swift` (SourceSwitch)

A track moves to a new source (a rebuilt tap, a new microphone) by starting the new one beside the old and holding its buffers until the old one has delivered as far as the new one's first buffer. Only then is the old one stopped, so its last buffers come out, and the held buffers are forwarded from the old source's last host time on. The stream gets every moment once: no gap while the new source starts and no overlap where both ran. Stopping the old one as soon as the new one had started left a 17 ms step in the live tap run (2026-12-02), since a source's first buffer comes a cycle or more after it starts; with the wait, the widest step in the next run was 0.4 ms, at the stream's start rather than the rebuild. A source that will not open leaves the old one running, and an old one that goes away while the next one starts hands over at once.

### D185. A source that ended is stopped before it opens again

Where: `Sources/AwaazAudio/SourceSwitch.swift` (SourceSwitch.change(to:reopening:))

When a source ends by itself (its device went away or changed rate, D56 and D57), it is stopped before the same target opens again, as D96 does for a take: a headset entering its call profile is read by a new input at the new rate, and two inputs on one device are never open at once. A reopen that fails leaves the track idle until the next device or process change names a target.

### D186. The call app is read through a mono private tap

Where: `Sources/AwaazAudio/ProcessTap.swift` (ProcessTap)

A `CATapDescription` mono mixdown of the app's process objects, private to Awaaz, inside a private aggregate device that starts the tap itself, read by the same `DeviceInput` IOProc and `CaptureStream` conversion as a microphone. A probe (2026-12-02) read the tap at 48 kHz mono Float32 with no added latency, and `DeviceInput` took it unchanged. Mono, since pieces are heard as one voice and stereo would only double the work.

### D187. The call tap never mutes

Where: `Sources/AwaazAudio/ProcessTap.swift` (ProcessTap.init(processes:))

`muteBehavior` stays `.unmuted`. A `.muted` or `.mutedWhenTapped` tap registers as a muter of every process it covers, so the person would stop hearing the call for the whole recording (the tap spike, 2026-12-02, read the HAL's muter list in coreaudiod's log). `CallAudioTests` fails on a muting tap, its value on the same line or the next, anywhere but the one statement in the dictation muter, `OtherAudioMuter`, whose purpose it is, listed there by its text: a second muting tap in that file fails too.

### D188. Every process of the call app is tapped, beside the muter

Where: `Sources/AwaazAudio/CallTap.swift` (CallTap)

The tap takes every process that `AudioProcess.belongs(to:)` the app, so a browser's helpers and WebKit's GPU process are heard with it, and never Awaaz's own process. It needs nothing from `OtherAudioMuter`: a tap built this way read its app at -33.0 dBFS before, during and after the muting tap in all 10 runs of the tap spike (2026-12-02), in either order and with the muter in another process, because every tap receives a process's samples from before the mute.

### D189. A track's stream holds 30 s

Where: `Sources/AwaazAudio/TrackCapture.swift` (TrackCapture.capacity)

A track's stream keeps the newest 30 s of buffers its reader has not taken, so a reader that falls behind loses the oldest audio, never the newest, and memory stays bounded however long the call runs. Both tracks reserve capture through startup and teardown, so a second start cannot race the previous stop. The first report from a track's source watcher selects its starting source. The same iterator handles every update, so an older queued report cannot undo a newer startup choice. A call with no matching process waits for a change, and a microphone with no initial input fails to start. Stopping or cancelling a start interrupts the wait for the first report and closes the capture. Releasing the track also stops the source on the switch queue and finishes the stream.

### D190. The tap is rebuilt when the app's processes change

Where: `Sources/AwaazAudio/CallTap.swift` (CallTap.processLists())

The HAL's process list is watched with a property listener, never polled, and the tap is rebuilt when the app's set of process objects changes, as when a browser starts a helper for a call already under way. Changing a live tap's process list is refused (`!hog`, 560492391) whether the tap is idle, public, private or its aggregate is stopped, and `processRestoreEnabled` only brings back processes the tap already held, by bundle id, so it cannot add a helper that first plays mid-call. A rebuild of tap, aggregate and IOProc took 29 to 32 ms (2026-12-02), and D184 splices it without a gap.

### D191. The You track is a second microphone reader

Where: `Sources/AwaazAudio/TrackMicrophone.swift` (TrackMicrophone), `Resources/Info.plist` (NSMicrophoneUsageDescription)

The person's side of the call is read by its own `DeviceInput`, beside dictation's `MicrophoneCapture` and never through it, so a take's start, stop and bridge never touch the call recording and the call never changes how dictation behaves. It checks the grant without prompting. The system microphone permission prompt describes both dictation and meeting recording.

### D192. The You track follows dictation's microphone choice

Where: `Sources/AwaazAudio/TrackMicrophone.swift` (TrackMicrophone.start())

The track opens the microphone dictation would pick, `AudioDevices.pick(priority:from:lidClosed:)`, and moves when a device change picks another, so a Bluetooth headset gives way to the Mac's microphone while the lid is open as D160 has it for takes. It has no bridge (D139): the headset's slow start costs the first moments of a whole call, not the first word of a take. The lid closing sends no device event, so the track moves on the next device change.

### D193. A cutter says where a track's phrases open and end

Where: `Sources/AwaazAudio/PhraseCutter.swift` (PhraseCutter)

Each track's buffers pass through a cutter that passes every sample on as it comes and says, by host time, where each phrase opens and ends by the phrase rule (D209). The take downstream hears the audio in windows with the phrase before as context (ADR 0002 D185), so nothing is cut on a clock and a person who talks for a minute without a pause is one phrase. Voice is judged per bucket against the track's own noise floor (`NoiseFloor`, D110), so a noisy room and a quiet one end phrases alike. Until 2026-12-04 the cutter cut pieces of at most 10 s that were heard alone, and the standup soak showed 5.6 defects a minute where they joined.

### D194. A phrase's level is its voice's level

Where: `Sources/AwaazAudio/PhraseRule.swift` (PhraseRule.Event), `Sources/AwaazAudio/PhraseCutter.swift` (PhraseCutter.openLevel)

A phrase's end carries the RMS of its voiced buckets only, so its pads and the pauses inside it do not lower it, and the lines of the two tracks can be compared by how loud the voice was (ADR 0017 D4). While a phrase is open its level so far goes with each report, so a line a long phrase makes before its end carries it too. A skip that reaches back ends the phrase at its start but may count the voice in the buckets after it: the person's own voice, at the same microphone.

### D195. A break closes the phrase inside a bucket

Where: `Sources/AwaazAudio/PhraseCutter.swift` (PhraseCutter.close(at:))

Buckets are 20 ms, one `CaptureStream` buffer each, so `NoiseFloor`'s constants mean what they mean for the release tail (D114: measured after a fifth of a second). A stop, a gap or a skip can close the phrase inside a bucket. The samples already accepted in that partial bucket are measured and kept under the same voice and pad rules, so a soft last sound before a press is not lost.

### D196. A gap in the track ends the phrase

Where: `Sources/AwaazAudio/PhraseCutter.swift` (PhraseCutter.gap)

A buffer that starts more than 0.1 s after the last one ended (a device that went away, a reopen) ends the open phrase there, and the take hears the next one with no context across the gap (ADR 0002 D187). Shorter gaps stay inside a phrase and are heard as silence.

### D197. Dictation is cut out by host time, not by a flag

Where: `Sources/AwaazAudio/PhraseCutter.swift` (PhraseCutter.skip(from:))

What the person dictates mid-call is not part of the call. The cutter drops every sample from the key going down up to the take's end by host time, since buffers can reach the cutter after the key. A skip ends the open phrase even when the skipped span falls entirely inside a gap. Each sample's host time must be later than the last consumed sample's time, so a later buffer with an overlapping timestamp cannot replay a completed skip. Audio is passed on as it comes, so a skip that reaches back ends the open phrase at its start and says to cut what was passed on from there (`PhraseCutter.Event.cut`): the take drops that audio and forgets a phrase that opened after it (ADR 0002 D187).

### D199. A voice under the speech floor opens no phrase

Where: `Sources/AwaazAudio/PhraseRule.swift` (PhraseRule.add(rms:voiced:))

A phrase opens only once 100 ms of it reach `AudioLevel.speechFloor` (D209): in a very quiet room the voice threshold sits low enough that a murmur or a distant sound counts as voice, and a phrase of it would only be heard as noise.

### D200. Microphone use is read from the HAL's process events

Where: `Sources/AwaazAudio/InputUse.swift` (InputUse)

Which apps are using a microphone comes from each process's `kAudioProcessPropertyIsRunningInput`, reported as bundle ids with helpers folded into the outermost app bundle around their executable and WebKit as Safari, as `AudioProcess.belongs(to:)` matches them, and without Awaaz's own process, which dictates and records. A process outside any app bundle counts as the open app with its bundle id (D208), and with no such app it is left out: it is then a daemon such as CoreSpeech or a command-line tool, never an app a call runs in (ADR 0017 D24).

### D201. Input use is watched with listeners, and a listener the HAL refuses is asked for again at the next read

Where: `Sources/AwaazAudio/InputUse.swift` (InputWatch, InputWatch.look(after:), HAL.Signal.name), `Tests/AwaazAudioTests/FakeHAL.swift` (FakeHAL.refuse(_:)), `Tests/AwaazAudioTests/InputUseTests.swift` (InputUseTests.aListenerTheHALRefusesIsAskedForAgainAtTheNextRead)

Listeners on the HAL signals D219 lists, all on one serial queue, so nothing runs between calls. While a microphone runs, a read every second backs them (D221). Each report is the whole set, sent only when it changes, and the first is sent at once.

A listener the HAL refuses is not counted as listening, so the next read, from any signal or the second's read, asks for it again. Before, a refused listener was kept as if it listened, so that signal was never heard for as long as the watch ran, and the log said only the status: once at launch it read `'!obj'` (kAudioHardwareBadObjectError, an object that went away between being listed and being listened to) with no word of which object or property. Now the first refusal of each signal logs its audio object number, the four-letter codes of its property and scope, and the status; a signal refused again at each read is not logged again until it has been accepted, so a dead object listed for a while cannot fill the log once a second.

### D202. The list is read again after new listeners

Where: `Sources/AwaazAudio/InputUse.swift` (InputWatch.look())

A process can start its input between the list being read and its listener being added, and that change would never be reported, so the list is read once more whenever listeners were added.

### D203. Live tap tests play tones at -90 dBFS

Where: `Tests/AwaazAudioTests/CallTapTests.swift` (Players.tone(_:seconds:in:))

The live tap test plays its tones through afplay at a -90 dBFS peak, far under what the speakers make audible, because the person is at the Mac while it runs; the tap reads them at their file's level, so they prove the capture without a sound.

### D204. An unstamped buffer follows the one before it

Where: `Sources/AwaazAudio/PhraseCutter.swift` (PhraseCutter.add(_:))

A buffer can arrive with only a sample time. The cutter places such a buffer right after the last one it heard, so those frames land in the open phrase, or in an open skip when the call ends during a take. It drops unstamped buffers before the first stamped buffer, since those samples cannot be placed safely relative to a skip. The live tap run (2026-12-02) ended with an unstamped resampler tail. Meeting capture now stamps the tail on its input's host clock (D48).

### D205. The next source is held for at most half a second

Where: `Sources/AwaazAudio/SourceSwitch.swift` (SourceSwitch.longestHold)

An old source that stops delivering without ending, such as a stalled device, would never reach the new one's first buffer, and the new one's buffers would pile up. Once the new one holds half a second, the old one is stopped anyway: the stream loses what the old one never delivered, and memory stays bounded. While the old source stops, only the newest half second, rounded up to a whole buffer, is kept. Stopping the track or losing its targets drains both sources in host-time order. An incoming source with no valid host time cannot take over. If an incoming source ends before the splice, its final half second is held separately from the replacement and spliced after the still-live source drains.

### D206. A cutter tells how far no phrase can still open

Where: `Sources/AwaazAudio/PhraseCutter.swift` (PhraseCutter.settled), `Tests/AwaazAudioTests/PhraseCutterTests.swift` (PhraseCutterTests.noPhraseOpensBeforeTheSettledTime)

The meeting holds a You line on speakers until every call line that could be its source is known (ADR 0017 D4). A call line comes from a call phrase, so the call cutter reports the earliest time a phrase not yet opened can start: the start of a stretch of voice not yet opened, else the pad before the newest bucket, never before a break (`PhraseRule.settled`). The take reports how far its opened phrases are final (`TrackTake.unsettled`, ADR 0002 D185), and a held line settles once the earlier of the two is past its end plus the slack.

### D207. The menu reads microphone use from the call watch, not once per opening

Where: `Sources/Awaaz/Meetings/CallWatcher.swift` (CallWatcher), `Sources/AwaazAudio/InputUse.swift` (InputUse)

The Record menu used to read the processes running an input once as it opened, asking each process whether it ran an input before reading its bundle id, executable and app (9 to 13 ms for reading every process against 3.4 to 5 ms for asking first, 34 processes, 2026-12-04). Now that the call watch follows InputUse's events all the time to notice calls (ADR 0017 D39), the menu offers the calls the watch already holds, so opening the menu reads nothing and that one-off read and its filter are gone. The watch's own reads are D201, D202 and D221: one per HAL signal D219 lists, and one a second while a microphone runs, off the main thread.

### D208. A process outside any app counts as the open app with its bundle id

Where: `Sources/AwaazAudio/InputUse.swift` (InputUse.apps(of:ownPID:isRunning:)), `Tests/AwaazAudioTests/InputUseTests.swift` (InputUseTests.aProcessOutsideAnAppCountsAsTheOpenAppWithItsBundleID, InputUseTests.aToolWithNoOpenAppIsLeftOut, InputUseTests.theWatchReportsAProcessOutsideAnAppAsItsOpenApp)

Some apps run the microphone from a helper installed outside their app bundle, such as `/Library/Application Support/<vendor>/`, where D200 finds no app around the executable (from the review of PR #107; no such app was seen here). Before PR #107 any such process counted as its own bundle id, which put daemons such as CoreSpeech in the Record menu. Now it counts as that bundle id only while an app with the same bundle id is open, as the caller's `isRunning` says, so a softphone's audio helper counts as the softphone while the softphone is open, and corespeechd or a command-line recorder, with no app of its id open, stays out. The library never imports AppKit, so the app passes the check in; it is asked only for a process that runs an input outside any app bundle and has a bundle id.

### D209. A phrase opens on a voice that reaches the speech floor and ends at the speaker's pause

Where: `Sources/AwaazAudio/PhraseRule.swift` (PhraseRule), `Sources/AwaazAudio/PhraseCutter.swift` (PhraseCutter), `Tests/AwaazAudioTests/PhraseRuleTests.swift` (PhraseRuleTests)

A meeting turns a track's words final when the speaker stops (ADR 0002 D185), so the rule only says when a phrase opens and ends, never cuts on a clock. Voice is judged per 20 ms bucket against the track's noise floor as D193 does. A stretch begins at its first voiced bucket with the pad before it, and opens as a phrase once one of its 100 ms groups, counted from that start with the pad, reaches `AudioLevel.speechFloor`, said once at the bucket that opens it even when the pad alone reached the floor, and said with its end in the same call when the track breaks while a stretch's last, partial group reaches the floor: the test D199 makes before hearing a piece, made as the audio comes, so a murmur that never reaches the floor opens nothing and is forgotten at its pause. A phrase ends a pause after its last voice once it holds a second of voice, and after the longer quiet whatever it holds, so a lone "Yeah." ends without waiting for more speech. It also ends where the track breaks, at a gap, a skip or its end, and the next one cannot reach back past the break. Its level is the RMS of its voiced buckets (D194). `settled` is the earliest bucket a phrase not yet opened can start at, a pad before the newest bucket or the start of a stretch that has not opened, so a held You line waits only for what can still come (D206).

### D210. A phrase's pause, voice, quiet and pad lengths

Where: `Sources/AwaazAudio/PhraseRule.swift` (PhraseRule.bucket)

Buckets of 20 ms, as D195. A pause is 0.6 s, longer than the gaps between words and the stops inside a sentence, and the owner chose it over 1 s (2026-12-04) so a line turns final soon after the speaker stops; a meeting track keeps words from one pause before a phrase's start (ADR 0002 D188). A phrase needs 1 s of voiced buckets before a pause ends it, so a short answer that runs on is not split; one with less ends after 1.2 s of quiet, the length to tune on the standup. 0.2 s is kept before the first voice and after the last, so a soft first or last sound is not clipped, and the speech floor is judged over 100 ms, as D199.

### D211. A skip ahead of the audio ends the phrase when the audio reaches it

Where: `Sources/AwaazAudio/PhraseCutter.swift` (PhraseCutter.skip(from:))

A meeting's track buffers reach the cutter through a task that forwards them, while a take's skip (D197) and a pause are put on the same stream directly, so a skip can arrive before buffers recorded just ahead of the key are through. The cutter used to end the open phrase as soon as the skip arrived, at the last audio it had, and the speech still on its way then opened a phrase of its own: one sentence said before the press became two lines, the second holding its last words. A test in MeetingCoordinatorTests saw it on a loaded runner (2026-12-08, "yes I hear you" and then "you"). Nothing dictated was kept: audio after the skip's time is dropped whether it comes before or after the skip. Now a skip ahead of the audio only records where the skip starts; the open phrase stays open, and `add` ends it when the track's audio reaches that time, as it already did for a skip it meets in the audio. A skip behind the audio still ends the phrase and cuts what was passed on at once.

### D212. A track's silence is read as exact zeros

Where: `Sources/AwaazAudio/ZeroRun.swift` (ZeroRun), `Tests/AwaazAudioTests/ZeroRunTests.swift` (ZeroRunTests)

When macOS denies System Audio Recording, the call tap is still made and its IOProc still runs, but every sample it delivers is an exact zero: on a real call the Them track stayed empty while tccd logged AUTHREQ_RESULT authValue 0 for the tap (2026-12-04). So the only sign in the audio is a run of samples that are all exactly 0.0, not merely quiet. `ZeroRun` counts those samples in frames, so the window is exact at any rate, says `.silent` once when they reach the window and `.sounding` at the first sample that is not zero, however small. Once silent it stops counting until sound comes back: with the grant off a call track is zeros for the whole recording, and a count that kept going would pass the 32-bit frame count after 24.8 hours at 48 kHz (6.2 at 192 kHz). A working tap on an app that is playing digital silence reads the same exact zeros (D214), so a run of zeros alone never says the grant is missing.

### D213. Three seconds of zeros before asking

Where: `Sources/AwaazAudio/ZeroRun.swift` (ZeroRun.window)

The person should learn within a few seconds of starting a recording that the other side cannot be heard. Three seconds of audio is longer than a tap's start, which can deliver exact zeros for its first buffers like a waking microphone (D5), and short enough that the line shows while the person still looks at the menu or panel they started from.

### D214. The grant is checked by tapping awaaz's own inaudible tone

Where: `Sources/AwaazAudio/SystemAudioGrant.swift` (SystemAudioGrant.check(), SystemAudioGrant.Tone), `Tests/AwaazAudioTests/CallTapTests.swift` (CallTapLiveTests.anAppPlayingSilenceReadsAsExactZerosAndTheGrantCheckStillHearsAwaaz)

No public API reports the System Audio Recording grant: CoreAudio's headers have none, and `CGPreflightScreenCaptureAccess` reads the screen grant, a different one. A tap made without the grant is not refused; it reads exact zeros. A working tap on a silent app reads exact zeros too: the live test taps an afplay of an all-zero file and reads only zeros: 3.66 s with not one sample other than 0.0 (2026-12-04). So the check makes its own known sound: it plays a tone through the default output from awaaz's own process, taps that process with the same private tap as the call, and reads half a second. The tone plays through an output-only audio queue (`AudioQueueNewOutputWithDispatchQueue`), never an `AVAudioEngine`, whose input node binds the default input and would wake AirPods' microphone mid-call (D53). Any sample that is not zero means the grant is there; only zeros means it is not; no output, no process object or a tap that will not start means the check could not run, and nothing is shown. The live test's check heard the tone on a Mac with the grant on, right after that silent tap (2026-12-04); the grant off was tried only through the stand-in, since turning it off would change the owner's privacy settings. Not yet confirmed with the grant off: no run has seen the check read false on a Mac with System Audio Recording off for the app that runs it (2026-12-05); the owner's run of the probe (D218) settles it.

### D215. The check's tone is 100 dB under full scale

Where: `Sources/AwaazAudio/SystemAudioGrant.swift` (SystemAudioGrant.level, SystemAudioGrant.listen), `Sources/AwaazAudio/ProcessTap.swift` (ProcessTap.format)

The check plays while the person is on a call, so its tone must never be heard: 440 Hz at -100 dBFS, under the live tests' -90 dBFS (D203). Whether the tap still reads a tone this quiet depends on where it reads. Apple's headers do not say (2026-12-05). `CATapDescription.h` calls a tap "a mix of all of the specified processes output audio", and for a tap on one device stream says its "format will match the format of this stream"; `AudioHardwareBase.h` says a stream's virtual format is the one "in which all IOProcs for the owning AudioDevice will perform IO transactions" and its physical format the one "in which the hardware ... performs its IO transactions". So a tap reads what processes hand the device in its virtual format, which is float, and a per-process mix cannot come after the device's own mix, where the conversion to the physical format happens; that is an inference, not a statement, and no run on a 16-bit output has been made yet. Until one is, D217 answers unknown on such an output. The check logs the tap's format beside the output's physical format each time it runs, and `script/probe-system-audio.sh` reports both. Half a second is many IO cycles once the tone plays (D216). The level is inaudible only through a linear chain: the audio queue and the output add no gain, but an output enhancer or equalizer that adds gain after awaaz could lift it.

### D216. Only zeros read while the tone plays count

Where: `Sources/AwaazAudio/SystemAudioGrant.swift` (SystemAudioGrant.Listening, SystemAudioGrant.giveUp, SystemAudioGrant.check(with:trace:), SystemAudioGrant.playTone(_:rendered:), SystemAudioGrant.tapOwnProcess(_:rendered:), SystemAudioGrant.Rendered, SystemAudioGrant.Tone, SystemAudioGrant.checking), `Sources/AwaazAudio/SystemAudioProbe.swift` (Trace), `Tests/AwaazAudioTests/SystemAudioGrantTests.swift` (SystemAudioGrantTests)

Starting the tone returns before the output plays it: a Bluetooth or sleeping output can take 0.5 to 2 s, and a tap gives exact zeros for its first buffers (D213). A render that runs once and then stalls proves no more. So the tone's audio queue is primed with three buffers of 1024 frames that count for nothing, and each time it hands a buffer back, which Apple documents as the queue having finished with it, its callback adds that buffer's frames to an atomic counter, refills it and queues it again; the tap stamps each read with the seconds of tone rendered so far. A queue that finishes with buffers before the output plays them would make the count run ahead by its own buffering; how far was not measured, and a long lead would show in the probe as zero reads after the tone began (D218). The check makes the tap first and starts the tone only once the tap has read, so the zeros of a fresh tap's first buffers come while no tone has rendered. Played first, the tone could render half a second while a slow tap was still being made, and the tap's start-up zeros, stamped with that half second, would answer denied with the grant on. Zeros a tap still gives after the tone starts would count; the probe (D218) reports how many reads of only zeros the check heard after the tone began, and for how long, so a run shows how close they come to half a second. The check answers denied only once at least half a second of tone (D215) has rendered and the tap has read half a second of exact zeros since it began. It answers unknown, never denied, if the tap reads 1.5 s before any tone renders, or 1.5 s of zeros after it began without half a second of tone, or the default output changes (a listener on `kAudioHardwarePropertyDefaultOutputDevice`), or the audio queue has stopped running by the time the zeros would answer, or the tap ends. Making and ending the tap and the tone wait on the audio server, so they run on the check's serial Dispatch queue (`SystemAudioGrant.checking`) through `Blocking.run`, never on a thread of the Swift pool (ADR 0012 D65); the end of a check hands its tone and tap to that queue to stop, in that order, and returns. The tone's buffer callbacks and the output listener run on a second queue of their own, so stopping the tone never waits on a callback queued behind it. Each callback refills and queues its buffer only while it holds the lock on the tone's audio queue and finds the queue still there; stopping takes the queue out under that lock, then stops and disposes of it with the lock released. So a callback either queues its buffer before the stop takes the queue or finds none and queues nothing, never into a queue being stopped or disposed of, and a stop that waits for running callbacks never waits on one that waits on the stop. That rests on the lock alone: making and starting the queue and asking whether it runs hold the same lock, a callback waits for them, and none of them waits on a callback. A buffer handed back while the tone stops still adds its frames to the count, after the check has answered.

### D217. A 16-bit integer output answers unknown

Where: `Sources/AwaazAudio/SystemAudioGrant.swift` (SystemAudioGrant.carriesTone(_:), SystemAudioGrant.check(with:trace:), SystemAudioGrant.currentOutput()), `Tests/AwaazAudioTests/SystemAudioGrantTests.swift` (SystemAudioGrantTests.anOutputOfSixteenBitsOrFewerIsUnknownWithoutPlaying, SystemAudioGrantTests.anOutputThatDropsToSixteenBitsOnceTappedIsUnknown, SystemAudioGrantTests.anOutputOnAnotherDeviceOnceTappedIsUnknown)

One step of a 16-bit integer sample is about -96 dBFS, so a -100 dBFS tone rounds to zero if the tap reads after the conversion to such a physical format, as Bluetooth headsets in call mode use (16 kHz, 16-bit). Since D215 cannot show the tap reads before it, the check plays nothing and answers unknown when the default output's physical format is integer at 16 bits or fewer; a missed line is safer than one shown on a call that is heard. A headset that turns to call mode drops to 16 bits on the same device, which the listener on the default output (D216) never reports, so the check reads the output again once the zeros would answer denied, and answers unknown unless the default output is still the device it started on and still carries the tone. The owner's run in call mode (`script/probe-system-audio.sh`) decides whether this stays.

### D218. The grant's signs are reported by one rerunnable probe

Where: `Sources/AwaazAudio/SystemAudioProbe.swift` (SystemAudioProbe.report(scratch:)), `script/probe-system-audio.sh`

The check rests on one assumption: with the grant off, a tap on awaaz's own process reads zeros too. If macOS let an app hear its own audio, the check would always say allowed. Only a run with the grant off can show it, and that needs the owner to switch it. The probe reports, for one moment: the output's transport and formats, what the check answers and what it heard, each step of making a tap on awaaz and on an afplay of a -90 dBFS tone (D203) with its status (creating the tap, reading its format, setting `kAudioTapPropertyDescription`, creating the aggregate device, starting it, any of which might return `kAudioDevicePermissionsError`, '!hog'), and how many samples of the afplay tap are not zero. Run with the grant on (2026-12-05) it is recorded in the PR that added it; the run with it off decides whether a status is a silent, reliable sign that replaces the tone. The probe's 1.5 s read of the other app sleeps on the real clock, and its check waits at most 5 s; neither runs in the app, which reaches the probe only from the E2E bundle with its flag (ADR 0013 D403). Its tap steps run on the check's serial Dispatch queue through `Blocking.run`, as the check's own tap does (D216). For afplay it writes a made-up 440 Hz tone, never call or meeting audio, into the folder the script makes with `mktemp` and deletes when it exits; that is the one file a call folder's code writes besides a dictation take (D183), and `CallAudioTests.writers` lists it. The check reading false with the grant off is not yet confirmed: only the run with the grant on has been made.

### D219. The watch reads every process again on each signal an input start can raise

Where: `Sources/AwaazAudio/InputUse.swift` (HAL, InputWatch.signals(of:devices:)), `Sources/AwaazAudio/AudioDevices.swift` (AudioDevices.inputIDs()), `Tests/AwaazAudioTests/FakeHAL.swift` (FakeHAL), `Tests/AwaazAudioTests/InputUseTests.swift` (InputUseTests.anAppListedBeforeTheWatchIsHeardTakingTheMicrophoneLater, InputUseTests.aMicrophoneThatAppearsIsHeardWhenAnAppStartsIt, InputUseTests.aWatchThatEndsLeavesNoListener)

On 2026-12-09, in a Google Meet call in a Chromium-based browser on macOS 27.0.1, the watch said nothing for about five minutes. The browser's audio helper had been a listed HAL process since long before Awaaz launched; it started its input, a read of the HAL showed its `kAudioProcessPropertyIsRunningInput` at 1, and Control Center showed the browser on the microphone, yet no listener call came until an unrelated new audio client changed the process list. A report on Apple's developer forums (thread 770348, macOS 15) says the same: listeners on a process's IsRunningInput and IsRunningOutput are never called, while listeners on its `kAudioProcessPropertyIsRunning` and `kAudioProcessPropertyDevices` are. So the watch now reads every process again on any of: the process list; the device list; each process's IsRunningInput (kept from before, in case a macOS calls it), IsRunning, and device list in any scope (registered with the wildcard scope, so a notice for the input, output or global list reaches it); and each input device's `kAudioDevicePropertyDeviceIsRunningSomewhere`.

A read-only probe kept outside the repo listened to all of these on the Mac where the call was missed, through the next Meet call in the same browser (2026-12-09, macOS 27.0.1, 48 minutes). The helper's device list notice (sent in the input scope) and its IsRunning notice came within milliseconds of its take. IsRunningInput and IsRunningOutput were called 0 times in the 48 minutes; device lists 504 times, IsRunning 98, IsRunningSomewhere 18. So the watch does not listen to IsRunningOutput: what an app plays reaches it through the device list in the output scope and IsRunning. IsRunningSomewhere came when the microphone turned on or off, and also whenever another client joined it while it ran, its value staying at 1: the browser's own join, and Awaaz's dictation takes during the call. So a notice from it says only that a client came or went (D220).

IsRunning also changes when an app only starts or stops playing sound, and the device list when its output moves, so the watch reads the processes on those too: one read off the main thread each (9 to 13 ms for 34 processes, D207), and InputUse tells nothing when its report did not change (D220). No timer runs while no microphone does; while one runs, D221 reads every second as well (ADR 0012 D62). The HAL is a value of closures (its processes, its input devices and whether each runs, an uptime, adding and removing a listener), so tests drive the watch with a fake HAL whose listeners hear a notice the way the HAL matches addresses, wildcards included, and the fake calls only the listeners a real input start would.

### D220. Each report names the apps recording, the apps playing, and the recording apps the watch did not hear start

Where: `Sources/AwaazAudio/InputUse.swift` (AudioUse, InputUseWatching, InputUse.app(of:ownPID:isRunning:), InputWatch.tie, InputWatch.report(of:in:after:told:last:)), `Tests/AwaazTestSupport/FakeInputUse.swift` (FakeInputUse), `Tests/AwaazAudioTests/InputUseTests.swift` (InputUseTests.theFirstReportIsWhoIsRecordingNowAndHeardNoneOfThemStart, InputUseTests.anAppListedBeforeTheWatchIsHeardTakingTheMicrophoneLater, InputUseTests.anAppWhoseHelperIsListedAlreadyRecordingIsHeard, InputUseTests.anAppFoundByASignalNotTiedToItsStartIsUnheard, InputUseTests.anAppFoundWithinTheTieOfAReadThatSawItOffIsHeardWhateverTheSignal, InputUseTests.anAppFoundJustPastTheTieIsUnheard, InputUseTests.anAppThatLeavesAndTakesTheMicrophoneAgainIsHeardTheSecondTime, InputUseTests.anAppThatStartsPlayingIsReportedPlaying)

The call watch names a browser's call from its front tab only when that read is tied to the browser taking the microphone (ADR 0017 D48), so it has to know which apps the watch heard take it. A bare set of apps cannot say that: the stream keeps only the newest report, so a first report is dropped when a change follows before the reader runs (on 2026-12-09 that left CI's call watch tests with no tab read at all), and a later report that finds an app looks the same as one that heard it start. So the watch says it in each report, from what it knows as it reads. Each listener block carries the one signal it was added for, and each read keeps the processes listed, the input devices running, and when it ran. An app that starts recording in a read counts as heard when:

- the signal is one of its own processes' (IsRunningInput, IsRunning or its device list);
- the signal is an input device's IsRunningSomewhere, and that device was idle at the read before and runs now, so this app is among the first to take it;
- the signal is the process list, and one of the app's recording processes is new in it; or
- the read before, which saw the app off the microphone, ran at most 250 ms earlier (`InputWatch.tie`), so its start falls within those 250 ms whatever signal woke the watch; or
- the read is the timer's read every second (D221), which runs only while the timer is armed, so the read before ran at most about a second earlier and saw the app off the microphone.

Otherwise it counts as unheard: on the watch's first read, at launch or when the watch starts again, as no read before it saw the app off; on the device list; on IsRunningSomewhere for a microphone already running, which macOS 27.0.1 sends whenever any client joins one (D219), so a dictation take, another recorder joining, or headphones connecting would otherwise name whichever browser the read happens to find; on the process list for a process listed before; and on another app's process signal. The last rule covers the take as the probe saw it: the browser joining a microphone another app already ran raised the microphone's notice at 10:59:13.948, a millisecond before its own device list notice, and the read that notice sets off, 9 to 13 ms of reading, can already find the browser on; the reads its own earlier notices set off ran a few milliseconds before. In the probe's burst the reads came 5 to 15 ms apart and the browser's own notices spanned 16 ms (10:59:13.933 to .949), so 250 ms covers a take with room to spare while keeping a start counted this way at most a quarter of a second old. An app stays unheard until it leaves the microphone; its next take is judged anew.

A report also names the apps playing sound, from each process's IsRunningOutput as read, folded into apps as recording is (D200), so a meeting can wait while its call app still plays the call (ADR 0017 D10). The watch tells only when a report changes. Fakes report their first apps as unheard and each later one as heard unless a test says otherwise, as the real watch does; the fake HAL moves its uptime 5 s at each change unless a test gives less, and counts a microphone running while any process records.

Two watches run while a meeting records, the call watch's and the meeting's own, and each reads every process again on each signal, including when any app starts or stops playing sound: one read each, 9 to 13 ms for 34 processes (D207), off the main thread.

### D221. While any input device runs, the watch reads who uses it again every second

Where: `Sources/AwaazAudio/InputUse.swift` (HAL.every, Ticker, InputWatch.again, InputWatch.tick(whileRunning:), InputWatch.report(of:in:after:told:last:), InputWatch.cancel()), `Tests/AwaazAudioTests/FakeHAL.swift` (FakeHAL.tick(), FakeHAL.ticking), `Tests/AwaazTests/CallWatcherTests.swift` (CallWatcherTests.aMeetTakeOnlyTheSecondsReadFindsIsNamedGoogleMeetFromItsTab), `Tests/AwaazAudioTests/InputUseTests.swift` (InputUseTests.anAppTheHALNeverAnnouncesIsFoundWithinASecondAndHeardTakingTheMicrophone, InputUseTests.nothingWakesTheWatchWhileNoMicrophoneRuns, InputUseTests.aWatchThatEndsLeavesNoListener, InputUseTests.aReadOfThisMacsAudioTakesFarLessThanTheSecondBetweenReads), `Tests/AwaazTests/IdleFreeTests.swift` (IdleFreeTests.repeatingTimers)

On 2026-12-09, with D219's listeners in place, Awaaz still missed the owner's Google Meet calls in a browser through a morning. What the HAL tells cannot be counted on alone: on the owner's Mac (macOS 27.0.1) a process's IsRunningInput never called its listener, a device's IsRunningSomewhere called it when any client joined a microphone already running, and a process's device list and IsRunning called it when a process already listed took the microphone; a take the HAL tells no listener about is missed until some other change wakes the watch. Granola 7.925.0, read from its own code, does not listen at all: it reads which processes use the microphone once a second.

So the listeners stay the fast path, and each read also looks at whether any input device reports IsRunningSomewhere (the same per-device read D220 keeps): while one does, a dispatch timer on the watch's own queue runs the same read every second; once none does, the timer is stopped. With no microphone running there is no timer, so the app stays idle between calls and takes (ADR 0012 D62). The timer is a value of the HAL (`HAL.every`), so tests start each second themselves with the fake HAL and read which timers run. An app a second's read finds counts as heard (D220): the timer runs only while it is armed, so the read before ran at most about a second earlier and saw the app off the microphone, and the take is at most a second old, as tied to the microphone as a take a HAL notice reports, so the tab in front names a browser's call as reliably (ADR 0017 D48). Counting it unheard, as this record first did, would have kept a Meet call found this way under the browser's plain name, and a second's read that ran between a browser's take and the HAL's own notice of it would have marked a heard take unheard for good. Only the first read, at launch or when the watch starts again, and a read a signal not tied to the app sets off, count an app unheard. The watch's end stops the timer with the listeners.

Any running input device arms it, Awaaz's own dictation takes included, and so does a device that reports running all day: a virtual input device another app keeps open, or an app that holds a microphone between calls, keeps the read every second going for as long as it runs. While a meeting records both watches run one, the call watch's and the meeting's (D220), so a call costs two reads a second. One read is the process list, every input device's running state and the apps folded from them; `InputUseTests.aReadOfThisMacsAudioTakesFarLessThanTheSecondBetweenReads` times 50 of them through the live HAL and prints the median and slowest into the suite's log, which CI uploads as the verify-logs artifact when a run fails. On a CI runner (run 48393512606, AwaazAudioTests.log line 454) it printed a median of 9.1 ms and a slowest, cold first read of 354 ms over 14 audio processes and input devices: at one read a second, about 0.9% of one core per watch while a microphone runs, and about 1.8% while a meeting records. D207's 9 to 13 ms for 34 processes is the owner's Mac, about 1% a watch there.

### D222. A meeting of every app taps every process but Awaaz's own and the spared ones

Where: `Sources/AwaazAudio/CallTap.swift` (CallTap.everyApp(), CallTap.everyAppMatches), `Sources/AwaazAudio/OtherAudioMuter.swift` (AudioProcess.isSpared, MuteDecision.spared), `Tests/AwaazAudioTests/CallTapTests.swift` (CallTapTests.aTapOfEveryAppLeavesOutVoiceOverAndSpokenContent)

A meeting started by hand with no call app in front records all the sound the Mac plays (ADR 0017 D50). The call track already taps a set of process objects chosen by a predicate and rebuilds the tap when the HAL's process list changes (D188, D190), so every app is the same tap with a predicate that takes every process; Awaaz's own process is left out as for any call tap, so the grant check's tone (D214) and anything Awaaz plays is never heard as the call. The predicate also leaves out VoiceOver and spoken content, the processes the muter never mutes (`MuteDecision.spared`): what VoiceOver reads aloud is the screen, not the call, and a person relying on it would find the Mac's own speech in every meeting. Both read the one list through `AudioProcess.isSpared`, so a service added to it is spared by both. A global tap (`CATapDescription(monoGlobalTapButExcludeProcesses:)`) would hear the same without rebuilds, but it is a second kind of tap with its own exclusion list to keep current, while this one reuses the tested path: the mute exceptions, the splice of D184 and the 30 s stream. The cost is a rebuild, 29 to 32 ms spliced without a gap (D190), whenever any process joins or leaves the HAL's list during such a meeting, not only the call app's. It needs the same System Audio Recording grant as one app's tap, and without it reads zeros that ADR 0017 D46 catches. Everything any app plays is the call track then, so music or a video playing during the meeting is written down as the other side; the menu item says Record Meeting, All Sound, not a call app's name, and Record Meeting in <App> records one app when one can hold the call.

### D223. Headphones go quiet too, but not a call

Where: `Sources/AwaazAudio/OtherAudioMuter.swift` (MuteDecision.decide(route:processes:ownPID:exceptions:calls:), MuteDecision.callServices, AudioProcess.isSameApp(as:)), `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.meetingApp), `Tests/AwaazAudioTests/MuteDecisionTests.swift`, `Tests/AwaazTests/OtherAudioTakeTests.swift` (OtherAudioTakeTests.aVideoInHeadphonesIsMutedAndTheFirstWordIsKept)

Until 2026-12-22 a press left other audio alone whenever the default output was headphones, because the microphone does not hear them. But the person does: a video went on talking over the sentence they were trying to say, with "Mute other audio while dictating" on. A Bluetooth speaker counts as headphones as well (D105), so its video was never muted and did reach the microphone.

So what plays is muted on every route. Two things still depend on the route. A call: on the speakers it would be typed as the take, so it is muted as before, but in headphones the only thing a mute would do is make the person miss what is said to them. There an app stays audible when it runs a microphone (a call in a browser tab, whose helper plays and records under the same app), and, since an app can let go of the microphone while the person is muted in the call, also when it is one of the call apps (`CallApps.calls`), the app of the meeting awaaz is recording (`meetingApp`), or `com.apple.avconferenced`, the service outside any app that has its own audio process for FaceTime and iPhone calls. A process outside any app keeps only itself playing, so a listening service such as `corespeechd` does not keep Safari's player going. And the sound from before the press: it is dropped on the speakers, where it is the video (D155), and kept in headphones, where it is the person's first word.

What it does not cover: a call that awaaz is not recording, in a browser tab or in an app outside `CallApps.calls`, that lets go of the microphone when the person mutes themselves is muted for the take, and so is a webinar the person only listens to. A video in the same browser as a call keeps playing, since both come from one process. What to keep is read once, at the press, so a call joined during a take is quiet until it ends. A Bluetooth or USB speaker still counts as headphones: its video is now muted, but a call on it keeps playing and reaches the microphone, and a ready microphone keeps the video from before the press. An app a person wants to hear all the time, such as a music player, goes in Never mute.

### D225. A take carries on with the next microphone

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (MicrophoneCapture.openMicrophone, MicrophoneCapture.carryOn, MicrophoneCapture.openingLimit, MicrophoneCapture.Route), `Sources/AwaazAudio/AudioCapturing.swift` (CaptureChange, AudioCapturing.start(device:pressed:preRoll:priority:changed:)), `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.startCapture, TakeCoordinator.captureChanged(_:take:)), `Tests/AwaazAudioTests/MicrophoneLossTests.swift`, `Tests/AwaazTests/MicrophoneLossTakeTests.swift`

Until 2026-12-28 a microphone that went away ended the capture with an error, at any moment of a take, and the take was cancelled: everything said so far was thrown away, though the audio was there. A ready microphone that only changed its rate, and a microphone that would not open again at its new rate, did the same. Losing a microphone is ordinary (a cable, a dock, headphones back in their case), so it is not an error of the take.

The capture owns which microphone a take is on, so the choice of the next one lives there and not in the take. A take has one stream from its start to its end, and the inputs behind it change: one that goes away is stopped, which hands over the last audio it held, and the next microphone of the person's order (D230) opens into the same stream. The recognizer, the recording and the live words see one take with a gap of as long as the next microphone takes to open, which nothing can hear. A microphone that refuses to start is passed over in the same way, at the start of a take as well. That replaces the coordinator's one retry on the system default, which had its own rules for when to retry, went to the default even when the person had named a second microphone, and never retried when the default itself refused. The case behind that retry was the iPhone's Continuity microphone, listed as an input but refusing to start.

A device that went away or refused is not used again in the same take, by its uid. A take opens at most `openingLimit` devices in a row, 8, that end or refuse before they deliver any audio, rate changes included, so devices that come and go cannot keep it opening them for ever. One that delivered starts the count again: a microphone that is heard may change its rate as often as it likes in a long hands-free take and keep it. When none is left, or the limit is reached, the stream ends with `CaptureError.deviceGone` and all its audio, and the take ends as a release would (ADR 0001 D81). `changed` tells the app which microphone the take is on, for the name in the pill, and that the take ended by itself.

### D226. An input is one object from its opening to its stop

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (MicrophoneCapture.Input, MicrophoneCapture.begin, MicrophoneCapture.moveOn, MicrophoneCapture.Take.underWay)

An ending used to name only a device, and what it meant depended on what the take held when it arrived. One that came while the device was still being opened, before the take held it, found nothing and was dropped, and the take then heard nothing until its release. (A device that left before its listeners were in place told nobody at all: D233.) The bridge's ending was not listened to at all. Now each opened device is an `Input`, which notes its ending the moment it is told, and an ending is matched to its input by identity. An input that ended before it was handed to its take is found when it is (D97), and a late ending from an input already replaced matches nothing.

Endings, handovers and the stop all run on the capture's serial queue, so two of them never change one take at the same time. Opening a device during a take runs aside (D95); `underWay` holds those, so a loss while another input of the take is still opening waits for that one instead of opening a third. The question what the take has left is asked again each time one of them ends, by failing or by being handed over (`moveOn`): a headset lost while the bridge reopened at a new rate used to leave a take with no input at all, since the bridge handed over late was only stopped.

### D227. A stop learns what a take that ended by itself ran on

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (MicrophoneCapture.stop(), MicrophoneCapture.State.endedByItself)

A take whose last microphone went away is over before the stop its release asks for, and is still stored, so the stop returns what it ran on, once, and the history has its microphone. When the end comes while a stop waits for the release's tail, the wait ends too: no more audio is coming. The microphone in the history is the one the take began on.

### D228. Losing either side of a bridged take leaves it on the other

Where: `Sources/AwaazAudio/BridgeHandover.swift` (lose), `Sources/AwaazAudio/CaptureStream.swift` (CaptureStream.isBridging, CaptureStream.lose), `Sources/AwaazAudio/MicrophoneCapture.swift` (MicrophoneCapture.carryOn), `Tests/AwaazAudioTests/BridgeHandoverTests.swift`

While the Mac's microphone still carries a take on a headset, losing the headset costs nothing: the bridge goes on carrying the take to its end, and headset audio held for the cutover is dropped, since the bridge hears the same moments. Losing the bridge makes the headset carry the take from where the bridge's audio ended, its held audio included even when it is not yet known to be real (D30): a moment of noise is better than a missing word. After the handover a lost headset is a lost microphone like any other.

### D229. A new microphone starts a new handover on the same timeline

Where: `Sources/AwaazAudio/CaptureStream.swift` (CaptureStream.move)

Before a take opens its next microphone, the stream sends what the last one left in the handover and the resamplers, then starts with no bridge or with a fresh one. A bridge that did not start is no handover: the headset's audio goes straight in, as it does with the lid closed. The seconds bridged before the move still count.

### D230. The next microphone follows the person's order

Where: `Sources/AwaazAudio/AudioDevices.swift` (AudioDevices.next), `Sources/AwaazAudio/MicrophoneCapture.swift` (MicrophoneCapture.openAtPress), `Tests/AwaazAudioTests/AudioDevicesTests.swift`, `Tests/AwaazAudioTests/MicrophoneLossTests.swift`

The same choice as at the press (`pick`), among the inputs still listed that this take has not lost. Two kinds are left out, since they would record silence without failing: a virtual input the person did not name, and the Mac's own microphone while the lid is closed. When macOS has not yet moved the default away from the lost device, the Mac's own microphone comes before the rest, since the order the system lists devices in means nothing.

At the press the alternative to those two is an error, so when every microphone of that order refused, the take is opened on the system default whatever it is, if it was not among them, and outside the limit of openings (D225). That default can be the only way someone is heard: a mixer app's virtual input, or a headset in the jack of a closed laptop, should macOS call it built in. The app recorded on it before the order was followed too. After a loss in the middle of a take the alternative is a take that ends with its words kept and a message, which is better than an unknown stretch of silence, so there the two stay left out.

### D231. A device that cannot say it is alive is gone

Where: `Sources/AwaazAudio/DeviceInput.swift` (Watcher)

A device's listener reads whether the device is alive. A device that has left the system can fail that read, and a failed read used to count as alive, so the loss was not told and the take went on recording nothing.

### D232. A device that will not stop holds nothing up

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (MicrophoneCapture.close, MicrophoneCapture.stopLimit, MicrophoneCapture.Input.close), `Sources/AwaazAudio/DeviceInput.swift` (DeviceInput.stop, Consumer.flush), `Tests/AwaazAudioTests/MicrophoneLossTests.swift`, `Tests/AwaazAudioTests/DeviceInputTests.swift`

Stopping a device asks Core Audio, and nothing promises that the call returns for a device that has just vanished. The capture does everything on one serial queue, so a stop that never returned there would hold the next microphone, the release and the next take, and the release's deadline would throw away the words already heard. So every stop runs on a thread of its own and the capture waits for it at most `stopLimit`, 250 ms: longer than a stop should take, short enough to lose little speech between two microphones. That is a choice, not a measurement: no device that hangs has been seen. When the limit passes, the input is closed, which drops whatever it still sends, and the take goes on, ends, or makes way for the next one. The stop finishes by itself whenever it can.

The order stays: an input is stopped before its take lets go of it, so its last audio is heard. That audio can no longer wait for the stop to return, so `DeviceInput.stop` first asks its reader for the piece it is still filling (`Consumer.flush`), at most 20 ms of sound, and only then asks Core Audio. What the device sends while it stops still follows, as before. When a stop passes the limit and the same device is opened again, two inputs are on it for a moment, which Core Audio allows and D185 otherwise avoids.

### D233. A device is looked at once more when its watch begins

Where: `Sources/AwaazAudio/DeviceInput.swift` (DeviceInput.start, Watcher, Watcher.Condition), `Sources/AwaazAudio/ProcessTap.swift` (ProcessTap), `Tests/AwaazAudioTests/DeviceInputTests.swift`

The listeners that tell of a loss or a new rate go in after the device started, and a change before that told nobody: the take stayed on a device that was gone, or read a headset at the rate it had before its call profile. So the watcher looks once itself as soon as its listeners are in, and an ending it finds is told like any other. `running` is set in the same lock, so a stop asked for that ending finds the device.

It looks for a change since the device was opened, not for a state: a device whose nominal rate never matches its format, or that never says it is alive, works today, and would otherwise be ended at every start until the take ran out of openings. The tap of a call app is not looked at. Its device is Awaaz's own and nothing can unplug it, and a track opens a new one each time one ends, without a limit, so a device that settles just after it starts could keep a meeting opening taps and recording nothing.

### D234. A take whose audio broke off is heard again soon, or goes on without that input

Where: `Sources/AwaazAudio/Interruption.swift` (Interruption), `Sources/AwaazAudio/CaptureStream.swift` (CaptureStream.Silence, CaptureStream.breakOff, CaptureStream.interruption), `Sources/AwaazAudio/MicrophoneCapture.swift` (MicrophoneCapture.interrupt, MicrophoneCapture.waitToHear, MicrophoneCapture.giveUp), `Tests/AwaazAudioTests/MicrophoneLossTests.swift`, `Tests/AwaazTests/MicrophoneLossTakeTests.swift`

A next microphone could take any time to open, or open and never deliver a buffer, and the take waited for it with the pill on Listening: the words before the loss were kept, and everything after it went nowhere without a word. An iPhone's microphone may do either; no device that does has been seen. So the stream keeps why its audio broke off, an `Interruption`, and that decides how long the take waits (`patience`) and what the person is told (D235). There are two, and they are not the same thing.

After a loss the microphone is not coming back, so waiting has no point beyond giving the next one a fair chance: each step has 3 s, one for the next microphone to open and, once it has, one for its first audio. A microphone that opens and stays silent is treated as gone, so the one after it is tried, and the limit of openings (D225) counts it. An opening that does not return is left behind (D236). The two steps are timed apart because a Bluetooth headset without a bridge can be slow at both, a second or more, and must not lose the take for it. The exact zeros it sends while it switches to its call profile already count as audio here.

After a rate change the microphone is still there. A Bluetooth headset changes its rate on its way to its call profile, and one that is slow after that is the ordinary case, so it gets 10 s for each step. Only then is it treated as gone, since a person who goes on talking into a microphone that will not come back loses more with every second. An input that will not open again at its new rate, or that leaves after all, turns the interruption into a loss at once.

When the time is up, one thing goes at a time: a bridge first, then an opening, then the microphone, and what is left gets its own time. A bridge that opened and stays silent hides a headset that has sent nothing but zeros (D30), so without it the headset is heard and stays.

A take that has heard nothing yet has nothing to break off, so a rate change before the first audio is not timed, just as a first microphone that starts and stays silent is not: with nothing said to keep, giving it up would turn a slow start into an error. A loss is timed at any moment. All the times are choices, not measurements: a device that works should need far less.

### D235. A take knows whether words went unheard

Where: `Sources/AwaazAudio/CaptureStream.swift` (CaptureStream.breakOff, CaptureStream.resume, CaptureStream.missed), `Sources/AwaazAudio/Interruption.swift` (Interruption.unheard), `Sources/AwaazAudio/CaptureSummary.swift` (CaptureSummary.missedWords), `Sources/AwaazAudio/MicrophoneCapture.swift` (MicrophoneCapture.missedLimit), `Tests/AwaazAudioTests/MicrophoneLossTests.swift`

Between two microphones nothing hears the person, and a take let go before the next one delivered ended like any other. The stream now notes where its audio broke off (D234), measures by host time to the first audio after it, and at the release adds what is still open. A take that ends by itself has no release yet, so there it adds what is open at its end: a release a moment later used to find a take that knew of no gap. From `missedLimit`, half a second, the summary says that words were missed, and the pill does (ADR 0001 D82). A shorter gap is not told: it holds a word at most, and an ordinary change of microphones would then warn every time. For the same reason the gap of a rate change counts only from 2 s on: a headset with no bridge changes its rate at the start of every take, and would warn at each of them. What is measured is time and not speech, so the pill can also say it after a pause. Audio lost after the release counts for nothing, since the person had finished.

### D236. An opening that hangs is left behind

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (MicrophoneCapture.Opening, MicrophoneCapture.conclude, MicrophoneCapture.passOver, MicrophoneCapture.stuckLimit), `Tests/AwaazAudioTests/MicrophoneLossTests.swift`

Opening a device asks Core Audio, and a call that does not return cannot be taken back. One microphone that hung there used to end the take after 3 s, though a working one was next. Now the take leaves that opening behind and tries the next microphone while the first call is still out.

That is safe in the app because nothing the late call does can reach the take. Each opening runs on a thread of its own, away from the capture's queue (D95), and is an `Opening` that notes each device it tries. Leaving it behind closes it under its lock, and from then on it moves no handover, passes no audio on and opens no further device. When the call returns after all, its input finds that nobody waits for it and is stopped. The device it hung on is not used again in the take, and only that one: a headset whose bridge hung is opened alone.

What cannot be known here is whether Core Audio opens a second device while a first call hangs. So this is done once: when the next opening hangs too, the fault is not one microphone, and the take ends with its words and says so instead of going through the whole list 3 s at a time. A microphone that was heard in between makes it count anew. A call that never returns keeps its thread, at most two for each such take.
