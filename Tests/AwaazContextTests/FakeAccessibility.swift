import AwaazContext
import Darwin

struct FakeAccessibility: AccessibilityReading {
    var app: FrontmostApp?
    var titles: [pid_t: String] = [:]
    var text = FocusedText()

    func frontmostApp() -> FrontmostApp? {
        app
    }

    func windowTitle(pid: pid_t) -> String? {
        titles[pid]
    }

    func focusedText() -> FocusedText {
        text
    }
}
