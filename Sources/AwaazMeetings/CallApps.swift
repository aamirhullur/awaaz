import Foundation

// ADR 0017 D33
/// The apps calls run in and the service each carries, as data the call watch and the Record menu share.
public enum CallApps {
    /// A call service, named on the call it carries whether it runs in its own app or a browser tab.
    public enum Service: String, Sendable, Hashable, CaseIterable {
        case meet
        case slackHuddle
        case teams
        case zoom
        case facetime
        case webex

        /// How a call of this service is named, as in Record Slack Huddle.
        public var callName: String {
            switch self {
            case .meet: "Google Meet Call"
            case .slackHuddle: "Slack Huddle"
            case .teams: "Teams Call"
            case .zoom: "Zoom Call"
            case .facetime: "FaceTime Call"
            case .webex: "Webex Call"
            }
        }

        /// The service's own name, as in Always for Google Meet.
        public var title: String {
            switch self {
            case .meet: "Google Meet"
            case .slackHuddle: "Slack"
            case .teams: "Teams"
            case .zoom: "Zoom"
            case .facetime: "FaceTime"
            case .webex: "Webex"
            }
        }

        /// A call of this service in a sentence, as in Keep this Slack huddle as text.
        public var inSentence: String {
            self == .slackHuddle ? "Slack huddle" : "\(title) call"
        }

        // ADR 0017 D33
        private var hosts: [String] {
            switch self {
            case .meet: ["meet.google.com"]
            case .slackHuddle: ["app.slack.com"]
            case .teams: ["teams.microsoft.com", "teams.live.com", "teams.cloud.microsoft"]
            case .zoom: ["zoom.us", "zoomgov.com"]
            case .facetime: ["facetime.apple.com"]
            case .webex: ["webex.com"]
            }
        }

        func isAt(host: String) -> Bool {
            hosts.contains { host == $0 || host.hasSuffix("." + $0) }
        }
    }

    /// The call apps by bundle id, each with the service its calls carry.
    public static let calls: [String: Service] = [
        "us.zoom.xos": .zoom,
        "com.microsoft.teams2": .teams,
        "com.microsoft.teams": .teams,
        "com.tinyspeck.slackmacgap": .slackHuddle,
        "com.apple.FaceTime": .facetime,
        "Cisco-Systems.Spark": .webex,
        "com.cisco.webexmeetingsapp": .webex,
    ]

    /// The service of a call app's own calls, nil for an app off the table.
    public static func service(ofApp bundleID: String) -> Service? {
        calls[bundleID]
    }

    // ADR 0017 D56
    /// The call apps whose own calls carry `service`, sorted, none for a service with no app.
    public static func apps(of service: Service) -> [String] {
        calls.filter { $0.value == service }.map(\.key).sorted()
    }

    // ADR 0017 D33
    /// The service a browser tab on `host` carries, nil for any other site.
    public static func service(atHost host: String) -> Service? {
        let host = host.lowercased()
        return Service.allCases.first { $0.isAt(host: host) }
    }
}
