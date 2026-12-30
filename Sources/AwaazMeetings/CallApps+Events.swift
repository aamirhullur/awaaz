import Foundation

// ADR 0017 D27
extension CallApps.Service {
    static let inEvents = allCases.filter { $0 != .slackHuddle }

    var placeName: String {
        switch self {
        case .teams: "microsoft teams"
        default: title.lowercased()
        }
    }

    var opensInBrowser: Bool { self != .facetime }

    // ADR 0017 D27
    /// Whether a call in the app `bundleID`, a browser when `isBrowser` says so, can be one of this service's: its own app, or a browser for a service that opens in one.
    public func runs(in bundleID: String, isBrowser: Bool) -> Bool {
        CallApps.service(ofApp: bundleID) == self || (opensInBrowser && isBrowser)
    }

    static func linked(in text: String) -> Set<Self> {
        let text = text.lowercased()
        let hosts = text.matches(of: /[a-z0-9-]+(?:\.[a-z0-9-]+)+/)
            .filter { text[..<$0.range.lowerBound].last != "@" }
            .map { String($0.output) }
        return Set(inEvents.filter { service in hosts.contains(where: service.isAt(host:)) })
    }

    // ADR 0017 D27
    static func placed(in location: String) -> Set<Self> {
        let places = location.lowercased().split(separator: ";").map {
            $0.trimmingCharacters(in: .whitespaces)
        }
        return Set(
            inEvents.filter { service in
                let names = ["", " meeting", " call"].map { service.placeName + $0 }
                return places.contains { names.contains($0) }
            })
    }
}
