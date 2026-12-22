import ApplicationServices
import AwaazCore

// ADR 0005 D258
enum LineBreaks {
    static let terminalClasses: Set<String> = ["xterm", "xterm-helper-textarea"]
    static let manyLineRoles: Set<String> = [kAXTextAreaRole, "AXWebArea"]

    static func stay(in role: String?, classNames: [String]?, app bundleID: String?) -> Bool {
        guard let role, manyLineRoles.contains(role), let classNames, let bundleID,
            !bundleID.isEmpty,
            AppProfileResolver(profiles: [.terminal]).profile(for: bundleID).allowsLists,
            terminalClasses.isDisjoint(with: classNames)
        else { return false }
        return !classNames.isEmpty || !isCodeEditor(bundleID)
    }

    private static func isCodeEditor(_ bundleID: String) -> Bool {
        BoxesModel.codeEditors.contains(bundleID) || bundleID.hasPrefix("com.jetbrains.")
    }
}
