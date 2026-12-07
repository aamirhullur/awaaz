import Foundation
import Testing

@Suite nonisolated struct CommentRuleTests {
    static let pointAt = "AGENTS.md, Documentation, says which comments the code may hold"

    @Test func everyCommentIsAnAllowedKind() throws {
        let violations = try CommentRule.scan().violations.map(\.report)
        #expect(
            violations.isEmpty,
            "\(violations.count) comments are not an allowed kind (\(Self.pointAt)):\n\(violations.joined(separator: "\n"))"
        )
    }

    @Test func everyADRPointerNamesAnEntry() throws {
        let unresolved = try CommentRule.scan().unresolved
        #expect(
            unresolved.isEmpty,
            "\(unresolved.count) ADR pointers name no ### Dn. heading in docs/adr:\n\(unresolved.joined(separator: "\n"))"
        )
    }

    @Test func everyADREntryHasAPointer() throws {
        let orphans = try CommentRule.scan().orphans
        #expect(
            orphans.isEmpty,
            "\(orphans.count) ADR entries have no pointer beside the code they govern (\(Self.pointAt)):\n\(orphans.joined(separator: "\n"))"
        )
    }

    @Test func theScanReadsEveryKindOfSource() throws {
        let scan = try CommentRule.scan()
        let paths = Set(scan.found.map(\.path))
        for path in [
            "Package.swift", "script/verify.py", "script/build.sh", ".github/workflows/ci.yml",
            "Tests/AwaazTests/SourceScan.swift", "Sources/AwaazCore/Settings.swift",
        ] {
            #expect(paths.contains(path), "the scan found no comment in \(path)")
        }
        #expect(scan.pointers.contains { $0.path.hasPrefix(".claude/") })
        #expect(scan.pointers.contains { $0.path == "Tests/Emulators/meet/server.mjs" })
        #expect(scan.entries.count > 1000)
    }

    static func judged(
        _ text: String, at path: String = "Sources/AwaazCore/Sample.swift"
    )
        -> [String]
    {
        CommentRule.violations(CommentRule.found(in: text, path: path, language: .swift))
            .map { "\($0.line) \($0.kind)" }
    }

    @Test func docCommentsOnlyOnPublicAPI() {
        let text = #"""
            /// Public.
            public func a() {}

            /// Not public.
            func b() {}

            /// Two
            /// lines.
            public func c() {}

            public struct S {
                /// Member without public.
                var d: Int
                /// Member with public.
                public var e: Int
            }

            public protocol P {
                /// Requirement.
                func f()
            }

            public enum E {
                /// A case.
                case g
                /// Not a case.
                static let h = 1
                func i() {
                    switch self {
                    /// A switch case.
                    case .g: break
                    }
                }
            }

            /// After an attribute.
            @MainActor
            public final class C {}

            /// A gap below.

            public func j() {}

            enum Internal {
                /// An internal case.
                case k
            }
            public extension Internal {
                /// From a public extension.
                func l() {}
                /// Private in a public extension.
                private func m() {}
                /// A public getter.
                private(set) var n: Int { 0 }
                /// An argument label, not an access level.
                func o(internal value: Int) {}
            }
            """#
        #expect(
            Self.judged(text) == [
                "4 doc comment on non-public declaration",
                "7 multi-line doc comment",
                "12 doc comment on non-public declaration",
                "26 doc comment on non-public declaration",
                "30 doc comment on non-public declaration",
                "40 doc comment on no declaration",
                "45 doc comment on non-public declaration",
                "51 doc comment on non-public declaration",
            ])
    }

    @Test func docCommentsOnlyInLibraries() {
        let text = "/// Public.\npublic func a() {}\n"
        #expect(
            Self.judged(text, at: "Sources/Awaaz/App/Sample.swift") == [
                "1 doc comment outside a library module"
            ])
        #expect(
            Self.judged(text, at: "Tests/AwaazCoreTests/Sample.swift") == [
                "1 doc comment outside a library module"
            ])
        #expect(Self.judged(text, at: "Sources/AwaazCore/Sample.swift").isEmpty)
    }

    @Test func pointersDirectivesAndCopiedCode() {
        let text = """
            // ADR 0001 D1
            let a = 1 // ADR 0001 D2
            // swift-format-ignore
            let b = 2
            // a note
            let c = 3 // ADR 1 D2
            /* block */
            """
        #expect(Self.judged(text) == ["5 comment", "6 trailing comment", "7 block comment"])
        #expect(Self.judged(text, at: "Sources/AwaazParakeet/FluidAudio/Sample.swift").isEmpty)
        #expect(Self.judged(text, at: "Sources/AwaazSpeakers/FluidAudio/Sample.swift").isEmpty)
        #expect(Self.judged("// swift-tools-version: 6.2\n", at: "Package.swift").isEmpty)
        #expect(
            Self.judged("let a = 1\n// swift-tools-version: 6.2\n", at: "Package.swift") == [
                "2 comment"
            ])
    }

    @Test func hashDirectives() {
        let python =
            "#!/usr/bin/env python3\nimport os  # noqa: F401\nx = 1  # type: ignore\n# note\n"
        let shell = "#!/usr/bin/env bash\n# shellcheck source=script/a.sh\n# ADR 0014 D1\n# note\n"
        #expect(
            CommentRule.violations(
                CommentRule.found(in: python, path: "script/a.py", language: .python)
            )
            .map(\.line) == [4])
        #expect(
            CommentRule.violations(
                CommentRule.found(in: shell, path: "script/a.sh", language: .shell)
            )
            .map(\.line) == [4])
    }

    @Test func aPinnedActionKeepsItsVersion() {
        let yaml =
            "steps:\n  - uses: actions/checkout@0123abcd # v4.4.0\n  - run: make # note\n"
            + "  - run: make # v1\n"
        #expect(
            CommentRule.violations(
                CommentRule.found(in: yaml, path: ".github/workflows/a.yml", language: .yaml)
            )
            .map(\.line) == [3, 4])
        #expect(
            CommentRule.violations(
                CommentRule.found(in: yaml, path: ".github/dependabot.yml", language: .yaml)
            )
            .map(\.line) == [2, 3, 4])
    }
}
