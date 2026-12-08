import AwaazCore
import AwaazMeetings
import Foundation

// ADR 0017 D41
struct CallRuleRow: Equatable, Identifiable {
    enum Kind: Equatable {
        case app(String)
        case service(CallApps.Service)
    }

    let key: String
    let kind: Kind
    let name: String
    let note: String?

    var id: String { key }

    init(key: String, appName: (String) -> String?) {
        self.key = key
        if let service = CallApps.Service(rawValue: key) {
            kind = .service(service)
            name = service.title
            note = "In any browser"
        } else {
            kind = .app(key)
            let installed = appName(key)
            name = installed ?? CallApps.service(ofApp: key)?.title ?? key
            note = installed == nil ? "Not on this Mac" : nil
        }
    }

    static func rows(_ rules: [String: CallRule], appName: (String) -> String?) -> [CallRuleRow] {
        rules.keys
            .map { CallRuleRow(key: $0, appName: appName) }
            .sorted {
                ($0.name.localizedLowercase, $0.key) < ($1.name.localizedLowercase, $1.key)
            }
    }

    static func additions(
        _ rules: [String: CallRule], appName: (String) -> String?
    ) -> (
        apps: [CallRuleRow], services: [CallRuleRow]
    ) {
        let apps = CallApps.calls.keys
            .filter { rules[$0] == nil && appName($0) != nil }
            .map { CallRuleRow(key: $0, appName: appName) }
        let services = CallApps.Service.allCases
            .filter { rules[$0.rawValue] == nil }
            .map { CallRuleRow(key: $0.rawValue, appName: appName) }
        return (apps.sorted { $0.name < $1.name }, services.sorted { $0.name < $1.name })
    }
}
