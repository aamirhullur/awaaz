import AwaazContext
import Darwin

struct FakeAccessibility: AccessibilityReading {
    var app: FrontmostApp?
    var titles: [pid_t: String] = [:]
    var texts: [pid_t: FocusedText] = [:]

    func frontmostApp() -> FrontmostApp? {
        app
    }

    func windowTitle(pid: pid_t) -> String? {
        titles[pid]
    }

    func focusedText(pid: pid_t) -> FocusedText {
        texts[pid] ?? FocusedText()
    }
}
