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
    // ADR 0017 D35
    let options: [CallRule]

    var id: String { key }

    init(
        key: String, appName: (String) -> String?,
        isBrowser: (String) -> Bool = { Browsers.contains($0) }
    ) {
        self.key = key
        if let service = CallApps.Service(rawValue: key) {
            kind = .service(service)
            name = service.title
            note = "In any browser"
            options = CallRule.allCases
        } else {
            kind = .app(key)
            let installed = appName(key)
            name = installed ?? CallApps.service(ofApp: key)?.title ?? key
            note = installed == nil ? "Not on this Mac" : nil
            options = isBrowser(key) ? [.ask, .never] : CallRule.allCases
        }
    }

    // ADR 0017 D35
    func shown(_ rule: CallRule) -> CallRule { options.contains(rule) ? rule : .ask }

    static func rows(
        _ rules: [String: CallRule], appName: (String) -> String?,
        isBrowser: (String) -> Bool = { Browsers.contains($0) }
    ) -> [CallRuleRow] {
        sorted(rules.keys.map { CallRuleRow(key: $0, appName: appName, isBrowser: isBrowser) })
    }

    private static func sorted(_ rows: [CallRuleRow]) -> [CallRuleRow] {
        rows.sorted {
            switch $0.name.localizedStandardCompare($1.name) {
            case .orderedSame: $0.key < $1.key
            case let order: order == .orderedAscending
            }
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
        return (sorted(apps), sorted(services))
    }
}
