# AwaazSpeech

To smoke-test Apple's recognizer without a microphone, use a built Awaaz Dev and a synthetic file.

```sh
(
  set -e
  speech_sample_dir=$(mktemp -d)
  trap 'rm -r "$speech_sample_dir"' EXIT
  say -o "$speech_sample_dir/sample.aiff" "The lantern is ready"
  "dist/Awaaz Dev.app/Contents/MacOS/Awaaz Dev" --transcribe "$speech_sample_dir/sample.aiff" --locale en-US
)
```

For a streaming change, feed the same kind of recording to [AppleSpeechRecognizer](AppleSpeechRecognizer.swift) in pieces and compare the final text. Keep buffers in sample order with valid sample positions. Apple's analyzer can reject overlaps or trap on a missing sample position.
