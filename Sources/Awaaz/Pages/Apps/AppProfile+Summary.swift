import AwaazCore
import Foundation

extension AppProfile {
    // ADR 0006 D47
    var summary: String {
        guard id != AppProfile.default.id else { return "Every app without a profile of its own" }
        return switch bundleIDs.count {
        case 0: "No apps yet"
        case 1: "1 app"
        default: "\(bundleIDs.count) apps"
        }
    }

    var listName: String {
        id == AppProfile.default.id ? "Everything else" : name
    }
}
