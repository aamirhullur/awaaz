"""Apple's speech models do not run in a virtual machine. In the runner's own build only, French
gets a stand-in for them: installing fetches a page from Apple over the real network, so it fails
when the network does. The settings page, its messages and Retry stay the app's own."""

import os
import re
import sys

if os.environ.get("GITHUB_ACTIONS") != "true":
    sys.exit("runs on GitHub Actions only")

PATH = "Sources/AwaazSpeech/SpeechAssets.swift"
MARK = 'FileManager.default.temporaryDirectory.appending(path: "hands-on-french")'
text = open(PATH).read()


def put(after, body):
    global text
    assert text.count(after) == 1, after
    text = text.replace(after, after + "\n" + body)


put("func status(locale: Locale) async -> SpeechAssetStatus {", f"""
        if locale.language.languageCode?.identifier == "fr" {{
            let mark = {MARK}
            return FileManager.default.fileExists(atPath: mark.path) ? .installed : .notInstalled
        }}""")
put("func install(locale: Locale) async throws(RecognitionError) {", f"""
        if locale.language.languageCode?.identifier == "fr" {{
            do {{
                let page = URL(string: "https://www.apple.com/")!
                _ = try await URLSession(configuration: .ephemeral).data(from: page)
                try await Task.sleep(for: .seconds(3))
                try Data().write(to: {MARK})
                return
            }} catch {{
                throw .installFailed(locale, String(describing: error))
            }}
        }}""")
text, count = re.subn(
    r"await SpeechTranscriber\.supportedLocales\n",
    '[Locale(identifier: "en_US"), Locale(identifier: "fr_FR")]\n', text)
assert count == 1
open(PATH, "w").write(text)
