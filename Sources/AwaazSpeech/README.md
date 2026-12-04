# AwaazSpeech

`SpeechRecognizing` and its Apple implementation, `AppleSpeechRecognizer`, an actor around `SpeechAnalyzer` and `SpeechTranscriber` from the Speech framework with volatile and fast results on and the take vocabulary passed as `AnalysisContext` contextual strings under the general tag. `SpeechAssets` wraps `AssetInventory` for status, install and locale lists. The app hears English takes with Parakeet Unified (`AwaazParakeet`, picked by `RoutedRecognizer` in `Sources/Awaaz/Take/LiveEngine.swift`); Apple's recognizer hears every other language, and English too until the Unified models are ready. The replay command picks the same way.

## Checking it without a microphone

The module has no test target of its own because the analyzer needs installed assets and real audio; `Tests/AwaazTests/AppleSpeechRecognizerTests.swift` runs a few live checks against the installed model (finish returns with no audio, with silence, and a second session starts after an empty one) and skips when the model is missing. Check the rest with a file instead; on-device `SpeechAnalyzer` needs no speech recognition permission and never records.

1. Make a file: `say -o smoke.aiff "hello from awaaz, this is a test"`. Any format `AVAudioFile` reads works (aiff, wav, m4a).
2. Build the modules: `swift build --scratch-path .build-audio --target AwaazSpeech`.
3. Transcribe it through `AppleSpeechRecognizer.transcribe(file:locale:)`, the entry point the replay command uses for a language other than English or a build without the Unified models, from a one-file program compiled against the build products:

```swift
import AwaazSpeech
import Foundation

let text = try await AppleSpeechRecognizer().transcribe(
    file: URL(filePath: "smoke.aiff"), locale: Locale(identifier: "en_US"))
print(text)
```

```sh
P=.build-audio/out/Products/Debug
swiftc check.swift -o check -I $P $P/AwaazSpeech.o $P/AwaazAudio.o \
    -framework AVFoundation -framework CoreAudio -framework Speech
./check
```

`transcribe(file:)` reads the file with `SpeechAnalyzer.analyzeSequence(from:)` and then `finalizeAndFinish(through:)` the last sample, which is the pattern Apple documents for whole files; `SpeechAnalyzer.start(inputAudioFile:finishAfterFile:)` is the equivalent for a file that should stream. To check the streaming path a live take on Apple's recognizer takes, read the file in 100 ms `AVAudioPCMBuffer`s and push each through `start(locale:vocabulary:)`, `feed(_:)` and `finish()` wrapped in a `CapturedBuffer`; the updates stream shows volatile text firming up into committed text.

## Behaviour worth knowing

- The analyzer format is chosen at `start` with `SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith:considering:)`, considering the `preferredFormat` given to the initializer (pass the input node's format when you have it, nil otherwise). Every fed buffer is converted from its own format by an `AnalyzerInputConverter`, so a capture format that differs from the preference still works, and a change of format midway is taken too. What a session does not take is audio that goes back in time: a buffer stamped before the end of the last one fails it with SFSpeechErrorDomain 17 (`audioDisordered`), which is why `AudioCapturing` promises buffers back to back. A buffer's time must carry a sample position, since the analyzer traps on one without; `feed` places such a buffer right after the last one.
- `TranscriptUpdate.committed` is the concatenation of the final results as the transcriber emits them, spacing included; `volatile` is the latest non-final text. `volatileConfidence` holds, for each word of `volatile`, the engine's lowest token confidence in it when the engine reports one (Unified does; Apple's recognizer leaves it empty). `finish` returns the committed text trimmed of surrounding whitespace.
- Besides `start`, `feed`, `finish` and `cancel`, `SpeechRecognizing` has `released()`, called when the key is let go while capture still hears the take's tail so an engine can begin its last work early, and `lastFinishUsedFallback`, true when the last `finish` returned words another engine heard; learning from fixes skips such takes. Both have default implementations (do nothing, and false), which `AppleSpeechRecognizer` uses.
- A session that was fed no audio at all is cancelled by `finish`, which returns an empty string at once: `finalizeAndFinishThroughEndOfInput` returns for such a session, but `SpeechTranscriber.results` never ends, not even after `cancelAndFinishNow`, and awaiting it hung the app's first live take. With audio fed, the results end a moment after the analyzer finishes; `finish` waits `drainGrace` (3 s) for that and then returns the committed text it has.
- `HeardPiece` is what an engine heard in one piece of audio, a meeting's: its words, each with its text, when the engine emitted it in seconds from the piece's start (an emission time, not an alignment) and its least sure token's confidence; its text is the words joined with spaces. `PieceHearing` is the call that makes one, with `piecesReady()` to wait for an engine still loading; `UnifiedRecognizer.hear(piece:)` in `AwaazParakeet` makes it on the loaded whole-take engine, and the app reaches it through `RoutedRecognizer`.
- Errors are `RecognitionError` cases: locale unsupported, assets missing (with the asset status), format unavailable, analyzer failed, already running, not started, file unreadable, install failed, models preparing (an engine whose models are still loading refuses the take, and the next press tries again), and piece too long (a piece longer than one run of the engine).
- `SpeechAssets.status(locale:)` and `install(locale:)` resolve the locale through `SpeechTranscriber.supportedLocale(equivalentTo:)` first, so `en_US`, `en-US` and a plain `en` all reach the same model.
- `AssetInventory.status(forModules:)` answers `.installed` only for locales this app has reserved with `AssetInventory.reserve(locale:)`; an unreserved model that macOS already has answers `.supported`. `SpeechAssets.status` therefore also checks `SpeechTranscriber.installedLocales`, and `install` downloads when needed and then reserves. A session on a locale the app never reserved fails with "Cannot use modules with unallocated locales", so `start` and `transcribe(file:)` call `SpeechAssets.ensureReserved` first, which reserves the locale without downloading when macOS already has the model.
