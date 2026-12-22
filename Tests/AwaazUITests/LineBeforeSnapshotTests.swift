import AppKit
import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    // ADR 0011 D403
    @MainActor
    @Suite("Line before")
    struct LineBeforeSnapshots {
        private func before(_ name: String, _ prepare: (UIWorld) async throws -> Void) async throws
        {
            try await UIWorld.run(seeded: false, calendar: LineDemo.calendar) { world in
                try await AppClock.freeze(at: LineDemo.now) {
                    try await LineDemo.seed(world)
                    world.appState.showsLine = false
                    await world.appState.refreshCalendarAccess()
                    try await prepare(world)
                    Snapshots.assertScreens(
                        world.environment(MainWindow()), size: .fixed(LineSnapshots.wide),
                        named: "before-\(name)")
                }
            }
        }

        private static func write(_ image: NSImage, _ name: String) throws {
            guard Snapshots.compared else { return }
            let folder = URL(filePath: #filePath).deletingLastPathComponent()
                .appending(path: "__Snapshots__/LineFilm")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let sheet = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
            let data = sheet.flatMap {
                NSBitmapImageRep(cgImage: $0).representation(
                    using: .jpeg, properties: [.compressionFactor: 0.92])
            }
            try data?.write(to: folder.appending(path: "\(name).jpg"))
        }

        private static func pump(_ seconds: TimeInterval) {
            RunLoop.main.run(until: Date().addingTimeInterval(seconds))
        }

        private static func film(
            _ host: NSView, _ name: String, for span: TimeInterval = 0.8, _ change: () -> Void
        ) throws {
            var frames: [(Int, NSImage)] = []
            let start = Date()
            change()
            while Date().timeIntervalSince(start) < span {
                pump(0.002)
                host.layoutSubtreeIfNeeded()
                frames.append(
                    (Int(Date().timeIntervalSince(start) * 1000), Offscreen.draw(host)))
            }
            for (at, image) in frames {
                try write(image, "\(name)-\(String(format: "%04d", at))")
            }
        }

        @Test func film() async throws {
            for appearance in Offscreen.Appearance.allCases {
                try await UIWorld.run(seeded: false, calendar: LineDemo.calendar) { world in
                    try await AppClock.freeze(at: LineDemo.now) {
                        try await LineDemo.seed(world)
                        await world.appState.refreshCalendarAccess()
                        let line = world.appState.line
                        await line.readEvents(from: world.appState.meetings)
                        await line.reading?.value
                        try Offscreen.host(
                            LineFrame(world: world), size: .fixed(LineSnapshots.wide),
                            appearance: appearance
                        ) { host in
                            @MainActor func still(_ name: String) throws {
                                LineSnapshots.rest(host, line)
                                try Self.write(
                                    Offscreen.draw(host, scale: 2),
                                    "still-\(name)-\(appearance.rawValue)")
                            }
                            try still("day")
                            let isLight = appearance == .light
                            @MainActor func move(_ name: String, _ change: () -> Void) throws {
                                if isLight {
                                    try Self.film(host, name, change)
                                } else {
                                    change()
                                }
                            }
                            try move("1-into-call") { line.open(.call(LineDemo.releaseID)) }
                            try still("call")
                            let said = try #require(line.focused?.said.last)
                            try move("2-to-line") {
                                line.show(.turn(LineDemo.releaseID, said.turn))
                            }
                            try still("line")
                            try move("3-out-to-day") { line.zoomOut() }
                            line.lit = nil
                            try move("4-out-to-week") { line.zoomOut() }
                            try still("week")
                            try move("5-ask") { line.query = "what did we say about the beta" }
                            Self.pump(0.4)
                            try still("found")
                            let hit = try #require(line.hits.last)
                            try move("6-open-hit") { line.open(hit) }
                            try still("hit")
                        }
                    }
                }
            }
        }

        @Test func today() async throws {
            try await before("today") { $0.appState.page = .today }
        }

        @Test func takes() async throws {
            try await before("takes") { $0.appState.page = .takes }
        }

        @Test func call() async throws {
            try await before("call") { $0.appState.openMeeting(LineDemo.releaseID) }
        }
    }
}
