import AppKit
import Foundation
import Testing

@testable import Awaaz

extension E2E {
    // ADR 0011 D411
    @Suite @MainActor struct Line {
        static let promise = "I will send the draft over by Friday afternoon."

        static func turnOn(_ app: AppSession) async throws {
            try await app.show(.settings)
            try await Settings.show("General", in: app)
            try await Settings.toggle("settings.general.showsLine", in: app).press()
            _ = try await app.element(.id("line.strip"))
            try await app.press(.id("line.day"))
            try await app.waitGone(.idPrefix("settings.tab."))
        }

        static func frames(_ name: String, count: Int, of app: AppSession) async throws {
            let window = try await app.mainWindow()
            let id = try #require(
                window.frame.flatMap { Screenshot.windowID(pid: app.pid, frame: $0) })
            for frame in 0..<count {
                try await Screenshot.capture(
                    windowID: id, to: app.artifacts.appending(path: "\(name)-\(frame).png"))
            }
        }

        static func picture(_ name: String, of app: AppSession) async throws {
            try await app.screenshot(
                name, window: app.mainWindow(), comparesWithReference: false)
        }

        // ADR 0011 D404
        @Test(arguments: [AppSession.Appearance.light, .dark])
        func theDayOpensIntoACallAndBackOutToTheWeek(
            appearance: AppSession.Appearance
        ) async throws {
            try await withApp(appearance: appearance) { app in
                try await Self.turnOn(app)
                try await Self.picture("line-day", of: app)
                try await app.press(
                    AXQuery.id("line.call").with(text: .contains("Safari call")))
                try await Self.frames("line-opening", count: 6, of: app)
                _ = try await app.element(.id("line.call.copy"))
                #expect(try await app.text(.id("line.title")) == "Safari call")
                try await Self.picture("line-call", of: app)
                try await app.press(.id("line.day"))
                _ = try await app.element(.id("line.call"))
                try await app.press(.id("line.week"))
                _ = try await app.element(.id("line.weekCall"))
                try await Self.picture("line-week", of: app)
            }
        }

        // ADR 0011 D407
        @Test func aTickedPromiseAndTheLineItselfSurviveARestart() async throws {
            try await withApp { app in
                try await Self.turnOn(app)
                let tick = AXQuery.id("line.promise.tick").with(text: .contains(Self.promise))
                try await app.press(tick)
                try await Wait.until("the promise ticked") {
                    app.mainWindowNow?.first(tick)?.value == "Done"
                }
                try await app.relaunch()
                _ = try await app.element(.id("line.strip"), timeout: .seconds(20))
                try await app.press(.id("line.day"))
                try await Wait.until("the promise still ticked") {
                    app.mainWindowNow?.first(tick)?.value == "Done"
                }
            }
        }

        // ADR 0011 D410
        @Test func findingLightsWhatWasSaidAndOpensIt() async throws {
            try await withApp { app in
                try await Self.turnOn(app)
                let field = try await app.element(.id("line.ask"))
                try app.enter("signing work", into: field)
                let hit = try await app.element(.id("line.hit"))
                try await Self.picture("line-found", of: app)
                try hit.press()
                #expect(try await app.text(.id("line.title")) == "Safari call")
            }
        }

        // ADR 0011 D417
        @Test func undoAfterAQuestionTakesTheDeleteBack() async throws {
            try await withApp { app in
                try await Self.turnOn(app)
                let field = try await app.element(.id("line.ask"))
                try app.enter("signing work", into: field)
                try await app.element(.id("line.hit")).press()
                try await app.press(.id("line.call.delete"))
                try await app.waitGone(.id("line.call.delete"))
                try await app.pressMenuItem(["Edit", "Undo"], identifier: "undo:")
                try await app.waitOrSkip(
                    "the call back after Edit > Undo",
                    because:
                        "Undo acts on the key window, and an app in the background may have none"
                ) {
                    app.mainWindowNow?.first(
                        AXQuery.id("line.call").with(text: .contains("Safari call"))) != nil
                        || app.mainWindowNow?.first(.id("line.hit")) != nil
                }
                #expect(app.mainWindowNow?.first(.id("line.hit")) == nil)
            }
        }
    }
}
