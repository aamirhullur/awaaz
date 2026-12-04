import CryptoKit
import Foundation
import Testing

@Suite nonisolated struct ModelScriptTests {
    private let path = "Embedding.mlmodelc/coremldata.bin"
    private let payload = "real-data"

    @Test func corruptResumedDownloadRestartsFromZero() async throws {
        try await withScript("fetch-models.sh") { root in
            try write(
                "junk", to: root.appending(path: "models/speaker-diarization.partial/\(path).part"))
            try write(payload, to: root.appending(path: "payload"))
            try writeExecutable(
                #"""
                #!/bin/bash
                set -euo pipefail
                out=
                resume=
                while [ "$#" -gt 0 ]; do
                  case "$1" in
                    --continue-at) resume="$2"; shift 2 ;;
                    -o) out="$2"; shift 2 ;;
                    *) shift ;;
                  esac
                done
                [ -n "$out" ]
                [ "$resume" = "-" ]
                offset=0
                if [ -f "$out" ]; then
                  offset="$(stat -f %z "$out")"
                fi
                printf '%s\n' "$offset" >> curl-offsets
                tail -c "+$((offset + 1))" payload >> "$out"
                """#,
                to: root.appending(path: "curl"))

            let (status, log) = try await bash(["fetch-models.sh", "speakers"], in: root)
            let offsets = try String(
                contentsOf: root.appending(path: "curl-offsets"), encoding: .utf8)
            #expect(offsets == "4\n0\n")
            try #require(status == 0, "\(log)")
            let installed = root.appending(path: "models/speaker-diarization/\(path)")
            #expect(try String(contentsOf: installed, encoding: .utf8) == payload)
            let manifest = root.appending(path: "models/speaker-diarization.manifest")
            #expect(
                try Data(contentsOf: manifest)
                    == Data(contentsOf: root.appending(path: "speakers.manifest")))
        }
    }

    @Test(arguments: [
        (false, "real", "0\n4\n"), (true, "real", "0\n0\n"),
        (false, "junk", "0\n4\n0\n"), (false, "junk-data", "0\n0\n"),
    ])
    func unifiedDownloadRecoversWithCorruptSeedCache(
        repairDecoder: Bool, partial: String, expectedOffsets: String
    ) async throws {
        try await withScript("fetch-models.sh") { root in
            let name = "parakeet-unified-en-0.6b"
            let decoder = "parakeet_unified_decoder.mlmodelc/coremldata.bin"
            let joint = "parakeet_unified_joint_decision_single_step.mlmodelc/coremldata.bin"
            let files = [decoder, joint, "vocab.json", "metadata.json", "config.json"]
            let corrupt = repairDecoder ? [decoder, joint] : [decoder]
            let cache = root.appending(path: "Library/Caches/awaaz/eval/models/unified/\(name)")
            var manifest = ""
            for file in files {
                try write(
                    corrupt.contains(file) ? "junk-data" : payload, to: cache.appending(path: file))
                manifest += "\(file)\t\(payload.utf8.count)\t\(payloadDigest)\n"
            }
            try write(manifest, to: root.appending(path: "unified.manifest"))
            try write(payload, to: root.appending(path: "payload"))
            try write(partial, to: root.appending(path: "partial"))
            try writeExecutable(
                "#!/bin/bash\ncat unified.manifest\n", to: root.appending(path: "jq"))
            try writeExecutable(
                #"""
                #!/bin/bash
                set -euo pipefail
                url="${@: -3:1}"
                out="${!#}"
                case "$url" in
                  */api/models/*) printf '[]\n' > "$out"; exit 0 ;;
                  */parakeet_unified_decoder.mlmodelc/coremldata.bin) ;;
                  */parakeet_unified_joint_decision_single_step.mlmodelc/coremldata.bin) ;;
                  *) exit 22 ;;
                esac
                [[ " $* " == *" --continue-at - "* ]]
                offset=0
                if [ -f "$out" ]; then
                  offset="$(stat -f %z "$out")"
                fi
                if [ ! -e curl-offsets ]; then
                  printf '%s\n' "$offset" > curl-offsets
                  cat partial > "$out"
                  exit 18
                fi
                printf '%s\n' "$offset" >> curl-offsets
                tail -c "+$((offset + 1))" payload >> "$out"
                """#,
                to: root.appending(path: "curl"))

            let (interrupted, interruptedLog) = try await bash(
                ["fetch-models.sh", "unified"], in: root)
            try #require(interrupted == 18, "\(interruptedLog)")
            let part = root.appending(path: "models/\(name).partial/\(decoder).part")
            #expect(try String(contentsOf: part, encoding: .utf8) == partial)
            if repairDecoder {
                try write(payload, to: cache.appending(path: decoder))
            }

            let (status, log) = try await bash(["fetch-models.sh", "unified"], in: root)
            let offsets = try String(
                contentsOf: root.appending(path: "curl-offsets"), encoding: .utf8)
            #expect(offsets == expectedOffsets)
            try #require(status == 0, "\(log)")
            let installed = root.appending(path: "models/\(name)")
            for file in files {
                #expect(
                    try String(contentsOf: installed.appending(path: file), encoding: .utf8)
                        == payload)
            }
            let installedPart = installed.appending(path: "\(decoder).part")
            #expect(
                !FileManager.default.fileExists(atPath: installedPart.path(percentEncoded: false)))
        }
    }

    @Test func unifiedRetryDiscardsPartialFromOlderListing() async throws {
        try await withScript("fetch-models.sh") { root in
            let name = "parakeet-unified-en-0.6b"
            let decoder = "parakeet_unified_decoder.mlmodelc"
            let obsolete = "\(decoder)/obsolete.bin"
            let currentFiles = [
                "\(decoder)/coremldata.bin", "\(decoder)/expected.part",
                "parakeet_unified_joint_decision_single_step.mlmodelc/coremldata.bin",
                "vocab.json", "metadata.json", "config.json",
            ]
            let manifest = root.appending(path: "unified.manifest")
            let currentListing = currentFiles.map {
                "\($0)\t\(payload.utf8.count)\t\(payloadDigest)\n"
            }.joined()
            try write(
                currentListing + "\(obsolete)\t\(payload.utf8.count)\t\(payloadDigest)\n",
                to: manifest)
            try write(payload, to: root.appending(path: "payload"))
            try writeExecutable(
                "#!/bin/bash\ncat unified.manifest\n", to: root.appending(path: "jq"))
            try writeExecutable(
                #"""
                #!/bin/bash
                set -euo pipefail
                url="${@: -3:1}"
                out="${!#}"
                case "$url" in
                  */api/models/*) printf '[]\n' > "$out" ;;
                  */obsolete.bin) head -c 4 payload > "$out"; exit 18 ;;
                  *) cp payload "$out" ;;
                esac
                """#,
                to: root.appending(path: "curl"))

            let (interrupted, interruptedLog) = try await bash(
                ["fetch-models.sh", "unified"], in: root)
            try #require(interrupted == 18, "\(interruptedLog)")
            let stagedPart = root.appending(path: "models/\(name).partial/\(obsolete).part")
            #expect(try String(contentsOf: stagedPart, encoding: .utf8) == "real")

            try write(currentListing, to: manifest)
            let (status, log) = try await bash(["fetch-models.sh", "unified"], in: root)
            try #require(status == 0, "\(log)")
            let installed = root.appending(path: "models/\(name)")
            for file in currentFiles {
                #expect(
                    try String(contentsOf: installed.appending(path: file), encoding: .utf8)
                        == payload)
            }
            let installedPart = installed.appending(path: "\(obsolete).part")
            #expect(
                !FileManager.default.fileExists(atPath: installedPart.path(percentEncoded: false)))
        }
    }

    @Test(arguments: [("junk-data", "SHA-256"), ("real", "expected size")])
    func stagingRejectsCorruptFiles(bytes: String, diagnostic: String) async throws {
        try await withScript("model-layout.sh") { root in
            try write(bytes, to: root.appending(path: "models/speaker-diarization/\(path)"))
            let (status, log) = try await bash(
                [
                    "-euo", "pipefail", "-c",
                    "source ./model-layout.sh; stage_speakers models staged",
                ],
                in: root)
            try #require(status == 1, "\(log)")
            #expect(log.contains("staged speaker model \(path)"))
            #expect(log.contains(diagnostic))
        }
    }

    private func withScript(_ name: String, _ test: (URL) async throws -> Void) async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-model-script-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        try write(
            "\(path)\t\(payload.utf8.count)\t\(payloadDigest)\n",
            to: root.appending(path: "speakers.manifest"))
        try FileManager.default.copyItem(
            at: SourceScan.root.appending(path: "script/\(name)"), to: root.appending(path: name))
        try await test(root)
    }

    private var payloadDigest: String {
        SHA256.hash(data: Data(payload.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func writeExecutable(_ text: String, to url: URL) throws {
        try write(text, to: url)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: url.path(percentEncoded: false))
    }

    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    private func bash(_ arguments: [String], in root: URL) async throws -> (Int32, String) {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/bash")
        process.currentDirectoryURL = root
        process.arguments = arguments
        let directory = root.path(percentEncoded: false)
        process.environment = [
            "HOME": directory,
            "TMPDIR": directory,
            "AWAAZ_MODELS_DIR": root.appending(path: "models").path(percentEncoded: false),
            "PATH": "\(directory):/usr/bin:/bin:/usr/sbin:/sbin",
        ]
        let log = root.appending(path: "log")
        try Data().write(to: log)
        let output = try FileHandle(forWritingTo: log)
        defer { try? output.close() }
        process.standardOutput = output
        process.standardError = output
        let status = try await withCheckedThrowingContinuation {
            (done: CheckedContinuation<Int32, any Error>) in
            process.terminationHandler = { done.resume(returning: $0.terminationStatus) }
            do { try process.run() } catch { done.resume(throwing: error) }
        }
        return (status, try String(contentsOf: log, encoding: .utf8))
    }
}
