import AwaazCore
import AwaazMeetings
import Testing

@testable import Awaaz

@Suite struct CallRuleRowTests {
    static let installed = [
        "com.apple.FaceTime": "FaceTime", "com.cisco.webexmeetingsapp": "Webex Meetings",
        "us.zoom.xos": "Zoom Workplace", "com.microsoft.teams": "teams",
    ]

    static func appName(_ bundleID: String) -> String? { installed[bundleID] }

    // ADR 0017 D41
    @Test func eachRuleIsARowNamedForItsAppOrServiceInNameOrder() {
        let rules: [String: CallRule] = [
            "com.cisco.webexmeetingsapp": .always, "meet": .never, "com.apple.FaceTime": .ask,
        ]
        let rows = CallRuleRow.rows(rules, appName: Self.appName)
        #expect(rows.map(\.name) == ["FaceTime", "Google Meet", "Webex Meetings"])
        #expect(rows.map(\.note) == [nil, "In any browser", nil])
        #expect(
            rows.map(\.kind) == [
                .app("com.apple.FaceTime"), .service(.meet), .app("com.cisco.webexmeetingsapp"),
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

    // ADR 0017 D35
    @Test func aBrowsersOwnRowOffersNoAlwaysAndShowsASavedAlwaysAsAsk() throws {
        let rules: [String: CallRule] = [
            "com.example.ember": .always, "meet": .always, "us.zoom.xos": .always,
        ]
        let rows = CallRuleRow.rows(
            rules, appName: { $0 == "com.example.ember" ? "Ember" : Self.appName($0) },
            isBrowser: { $0 == "com.example.ember" })
        let ember = try #require(rows.first { $0.key == "com.example.ember" })
        #expect(ember.options == [.ask, .never])
        #expect(ember.shown(.always) == .ask)
        #expect(ember.shown(.never) == .never)
        for key in ["meet", "us.zoom.xos"] {
            let row = try #require(rows.first { $0.key == key })
            #expect(row.options == [.ask, .always, .never])
            #expect(row.shown(.always) == .always)
        }
        let chrome = CallRuleRow(key: "com.google.Chrome", appName: { _ in "Google Chrome" })
        #expect(chrome.options == [.ask, .never])
    }

    @Test func addOffersInstalledCallAppsAndServicesWithNoRuleYet() {
        let additions = CallRuleRow.additions(
            ["com.apple.FaceTime": .always, "meet": .never], appName: Self.appName)
        #expect(additions.apps.map(\.name) == ["teams", "Webex Meetings", "Zoom Workplace"])
        #expect(additions.services.map(\.name) == ["FaceTime", "Slack", "Teams", "Webex", "Zoom"])
    }
}
