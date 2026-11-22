# ADR 0003: Audio capture

Status: accepted.

Context: How AwaazAudio opens the microphone, follows devices, bridges a Bluetooth headset, converts formats and mutes other audio. Each decision below was a comment beside the code it governs. The code keeps a pointer, `ADR 0003 Dn`, where the comment was.

## Decisions

### D1. Bridge: Mac mic covers a Bluetooth start

Where: `Sources/Awaaz/History/HistoryRow.swift` (HistoryRow.bridged)

How much of the start the Mac's microphone carried for a Bluetooth headset; nil when no bridge ran.

### D2. Playing apps read on appear and hover

Where: `Sources/Awaaz/Pages/Settings/NeverMuteList.swift` (NeverMuteList.playing)

The apps playing audio, read when the list appears and again as the pointer reaches Add App, so the menu is current when it opens; asking the HAL takes 40 to 220 ms, too much to poll.

### D3. Browser exceptions keep every tab playing

Where: `Sources/Awaaz/Pages/Settings/NeverMuteList.swift` (NeverMuteList.browsers)

Browsers play every tab as one app, so an exception for one keeps its videos playing too.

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

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.Session.captureOpening)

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

### D11. No pre-roll after a muting press

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.startCapture)

What the ready microphone heard before a muting press is the video that was playing.

### D12. Microphone opens off the main actor

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.startCapture)

The microphone opens off the main actor: a task there first waited for the preview and the menu bar to redraw for the press, about 20 ms of the 70 the microphone took to run.

### D13. Capture waits for the previous microphone

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.startCapture)

The take before may still be letting go of the microphone.

### D14. One retry on the default input

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.retryCapture)

Retries a capture that failed to start on `device`. A pinned microphone that refuses (the iPhone's Continuity microphone is listed as an input but will not start the engine) gets one retry on the system default, whose name the hint then shows; any other failure, and a second one, is thrown.

### D15. No retry for a cancelled take

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator capture retry)

A take cancelled meanwhile needs no second try.

### D16. Capture stop waits for its start

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.releaseCapture)

Stops the take's capture once, whether its release or a cancel gets there first, keeps what it ran on for the store, and lets the next take in line have the microphone. A start still under way finishes first, since the engine ignores a stop that races its start; a take that never started capture has nothing to stop.

### D17. Unmute only after the tail

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.releaseCapture)

After the tail, so the take never hears the other audio come back.

### D18. Take end reopens the ready microphone

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator capture stop)

A take that opened a microphone of its own hands it back to the ready one, which stays open a while for the next take.

### D19. A failed conversion drops all samples

Where: `Sources/Awaaz/Take/TakeSamples.swift` (TakeSamples)

A take's samples at `SpeechAudio.sampleRate`, mono Float32, converted from whatever the capture or the replayed file delivers. A conversion that fails drops them all, rather than keep part of a take.

### D20. Device listener typed as one block

Where: `Sources/AwaazAudio/AudioDevices.swift` (AudioDevices)

Typed as a block so the same object is handed to add and remove.

### D21. HAL string comes back retained

Where: `Sources/AwaazAudio/AudioDevices.swift` (AudioDevices)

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

Where: `Sources/AwaazAudio/BridgeHandover.swift` (BridgeHandover.slice)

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

The source restarted on another format: its old resampler's tail goes first.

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

Adds one cycle of `frames` frames of `channels` interleaved samples, which began at `sampleTime` on the device's clock and at `hostTime` when known; returns the buffers it completed, oldest first.

### D53. Capture reads the HAL directly, no AVAudioEngine

Where: `Sources/AwaazAudio/DeviceInput.swift` (DeviceInput)

Captures one input device straight from the HAL in 20 ms buffers, with no `AVAudioEngine`. A new engine binds its input node to the system default before it can be pointed at another device. With AirPods as the default that wakes their microphone, costs over a second and posts a configuration change; this opens the one device asked for and nothing else, in about the time the device takes to start. The I/O proc runs on the HAL's real-time thread, so it only copies each cycle into a ring allocated up front. A thread of its own drains the ring, builds the buffers (`ChunkAssembler`) and hands them to the sink. Host times are moved back by the device's input latency and safety offset, to when the sound reached the microphone, so two devices cut on host time line up.

### D54. Input format is Float32 deinterleaved

Where: `Sources/AwaazAudio/DeviceInput.swift` (format)

The format buffers go out in: Float32, deinterleaved, at the device's rate.

### D55. Latency is mic to I/O proc ticks

Where: `Sources/AwaazAudio/DeviceInput.swift` (latency)

Host ticks between the sound reaching the microphone and the I/O proc's input time.

### D56. Gone means unplugged or out of range

Where: `Sources/AwaazAudio/DeviceInput.swift` (gone)

Unplugged, or out of range.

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

### D74. Bridged take microphone starts nil

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (microphone)

The take's microphone; nil for a bridged take until the headset has started.

### D75. Bridge field carries Bluetooth start

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (bridge)

The Mac's microphone carrying the start of a Bluetooth take, until it hands over.

### D76. isBridged stays true after handover

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (isBridged)

Whether a bridge started for the take, which stays true once it has handed over.

### D77. Ready microphone outlives the take

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (isReady)

Whether the ready microphone carries the take, which then outlives it.

### D78. Ready microphone kept open between takes

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (Ready)

The microphone kept open between takes and what it heard last.

### D79. Ring holds last second when idle

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (ring)

The last `ringSeconds` heard, oldest first, while no take is on it.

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

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (MicrophoneCapture.start)

The bridge starts first: the Mac's microphone delivers within about 50 ms while the headset is still switching profiles.

### D89. Consumer termination ends the take off-handler

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (MicrophoneCapture.start)

A consumer that goes away ends the take, but never inside this handler: a cancel runs it holding the cancelled task's status lock, and stopping waits for the input thread's last buffer, whose yield resumes that task and needs the same lock. Awaaz Dev hung on it for good on 2026-10-02 when a failed locked take was cancelled mid-capture. The id keeps a late end from stopping a take that started since.

### D90. Ready mic pre-roll skipped when audio was muted

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (MicrophoneCapture.readyTake)

A take on the ready microphone, when it is open on `device` and still hearing: it feeds the take from now on, starting with the ring's audio from `preRoll` before `pressed` (from `pressed` itself without `preRoll`, when other audio was muted at the press). Nil otherwise, closing a ready microphone that went quiet or is on another device, so the take opens its own.

### D91. Backlog drains without feeding under the lock

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (MicrophoneCapture.drainBacklog)

Sends the take what the ready microphone held for it, then lets its audio go straight in. The input thread queues behind the backlog meanwhile, so the order holds without the stream being fed under the lock.

### D92. Ready buffer routing order

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (readyHeard)

One buffer from the ready microphone: into its take, behind the backlog, or the ring.

### D93. Ready microphone ending handling

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (readyEnded)

The ready microphone stopped on its own: a take on it ends as one on its own microphone would, and a new rate opens it again once no take runs.

### D94. Bridge failure falls back to headset

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (startBridge)

Starts the Mac's microphone for a Bluetooth take, or nil when it fails, in which case the take runs on the headset alone.

### D95. Headset start races take end

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (startHeadset)

Starts the headset of a bridged take and hands it to the take, or stops it again if the take ended meanwhile. A headset that fails to start leaves the take on the bridge.

### D96. Mid-take rate change reopens device

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (microphoneEnded)

The device left or changed rate mid-take. A new rate is read by a new input on the same device, which `CaptureStream` converts like the old one; a device that is gone ends the take.

### D97. Adopt checks the take is still running

Where: `Sources/AwaazAudio/MicrophoneCapture.swift` (adopt)

Hands a microphone started in the background to its take, or stops it when that take is over; returns whether the take took it.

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

Only awaaz, VoiceOver or a never-mute app is playing: nothing to silence.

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

### D135. Muting takes skip the pre-roll

Where: `Tests/AwaazAudioTests/MicrophoneCaptureTests.swift` (MicrophoneCaptureTests.aTakeWithoutPreRollHearsOnlyFromItsPress())

A take that muted other audio at its press hears nothing from before it: that audio is the video that was playing.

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

A press mutes other audio only when the room can hear it and something worth muting plays, never mutes awaaz itself or VoiceOver, and leaves the person's chosen apps playing, helpers and all.

### D146. Excepted app alone mutes nothing

Where: `Tests/AwaazAudioTests/MuteDecisionTests.swift` (onlyAnExceptedAppPlayingMutesNothing)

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

With other audio muted (the default), a press over playing audio mutes it, the take skips the ready microphone's audio from before the press (that audio is the video), and the audio comes back once the take's capture ends, on a release or an Escape alike.

### D154. Muting asks for grant at once

Where: `Tests/AwaazTests/OtherAudioTakeTests.swift` (OtherAudioTakeTests.turningMutingOnAsksForTheGrantAtOnce)

Turning muting on asks for the grant then, not at the next press.
