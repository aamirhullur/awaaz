import AwaazCore
import Foundation

/// A video call service a calendar event can link to, and the apps its calls run in.
public enum CallService: String, Sendable, CaseIterable {
    case meet
    case zoom
    case teams
    case webex
    case facetime

    // ADR 0017 D27
    var hosts: [String] {
        switch self {
        case .meet: ["meet.google.com"]
        case .zoom: ["zoom.us", "zoomgov.com"]
        case .teams: ["teams.microsoft.com", "teams.live.com"]
        case .webex: ["webex.com"]
        case .facetime: ["facetime.apple.com"]
        }
    }

    var apps: [String] {
        switch self {
        case .meet: []
        case .zoom: ["us.zoom.xos"]
        case .teams: ["com.microsoft.teams2", "com.microsoft.teams"]
        case .webex: ["com.cisco.webexmeetingsapp", "Cisco-Systems.Spark"]
        case .facetime: ["com.apple.FaceTime"]
        }
    }

    var placeName: String {
        switch self {
        case .meet: "google meet"
        case .zoom: "zoom"
        case .teams: "microsoft teams"
        case .webex: "webex"
        case .facetime: "facetime"
        }
    }

    var opensInBrowser: Bool { self != .facetime }

    // ADR 0017 D27
    /// Whether a call in the app `bundleID`, a browser when `isBrowser` says so, can be one of this service's: its own app, or a browser for a service that opens in one.
    public func runs(in bundleID: String, isBrowser: Bool) -> Bool {
        apps.contains(bundleID) || (opensInBrowser && isBrowser)
    }

    static func linked(in text: String) -> Set<CallService> {
        let text = text.lowercased()
        let hosts = text.matches(of: /[a-z0-9-]+(?:\.[a-z0-9-]+)+/)
            .filter { text[..<$0.range.lowerBound].last != "@" }
            .map { String($0.output) }
        return Set(
            allCases.filter { service in
                hosts.contains { host in
                    service.hosts.contains { host == $0 || host.hasSuffix("." + $0) }
                }
            })
    }

    // ADR 0017 D27
    static func placed(in location: String) -> Set<CallService> {
        let places = location.lowercased().split(separator: ";").map {
            $0.trimmingCharacters(in: .whitespaces)
        }
        return Set(
            allCases.filter { service in
                let names = ["", " meeting", " call"].map { service.placeName + $0 }
                return places.contains { names.contains($0) }
            })
    }
}
