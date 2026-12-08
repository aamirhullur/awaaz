import AwaazCore
import AwaazMeetings
import Testing

@testable import Awaaz

@Suite struct CallRuleRowTests {
    static let installed = [
        "com.example.parley": "Parley", "com.apple.FaceTime": "FaceTime",
        "us.zoom.xos": "zoom.us",
    ]

    static func appName(_ bundleID: String) -> String? { installed[bundleID] }

    // ADR 0017 D41
    @Test func eachRuleIsARowNamedForItsAppOrServiceInNameOrder() {
        let rules: [String: CallRule] = [
            "com.example.parley": .always, "meet": .never, "com.apple.FaceTime": .ask,
        ]
        let rows = CallRuleRow.rows(rules, appName: Self.appName)
        #expect(rows.map(\.name) == ["FaceTime", "Google Meet", "Parley"])
        #expect(rows.map(\.note) == [nil, "In any browser", nil])
        #expect(
            rows.map(\.kind) == [
                .app("com.apple.FaceTime"), .service(.meet), .app("com.example.parley"),
            ])
    }

    @Test func anAppNotOnThisMacIsNamedFromItsServiceElseItsBundle() {
        let rules: [String: CallRule] = [
            "com.microsoft.teams2": .always, "com.example.gone": .never,
        ]
        let rows = CallRuleRow.rows(rules, appName: Self.appName)
        #expect(rows.map(\.name) == ["com.example.gone", "Teams"])
        #expect(rows.allSatisfy { $0.note == "Not on this Mac" })
    }

    @Test func addOffersInstalledCallAppsAndServicesWithNoRuleYet() {
        let additions = CallRuleRow.additions(
            ["com.apple.FaceTime": .always, "meet": .never], appName: Self.appName)
        #expect(additions.apps.map(\.key) == ["us.zoom.xos"])
        #expect(additions.services.map(\.name) == ["FaceTime", "Slack", "Teams", "Webex", "Zoom"])
    }
}
