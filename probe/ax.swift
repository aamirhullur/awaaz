import AppKit
import ApplicationServices

let a = Array(CommandLine.arguments.dropFirst())
func get(_ e: AXUIElement, _ k: String) -> CFTypeRef? {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil
}
func s(_ e: AXUIElement, _ k: String) -> String { (get(e, k) as? String) ?? "" }
func kids(_ e: AXUIElement) -> [AXUIElement] { (get(e, "AXChildren") as? [AXUIElement]) ?? [] }
func frame(_ e: AXUIElement) -> CGRect {
    var p = CGPoint.zero
    var z = CGSize.zero
    if let v = get(e, "AXPosition") { AXValueGetValue(v as! AXValue, .cgPoint, &p) }
    if let v = get(e, "AXSize") { AXValueGetValue(v as! AXValue, .cgSize, &z) }
    return CGRect(origin: p, size: z)
}
func value(_ e: AXUIElement) -> String {
    get(e, "AXValue").map { "\($0)" }.map { String($0.prefix(80)) } ?? ""
}
func texts(_ e: AXUIElement) -> [String] {
    [
        s(e, "AXTitle"), s(e, "AXDescription"), value(e), s(e, "AXIdentifier"),
        s(e, "AXPlaceholderValue"),
    ]
}
func roots(_ name: String) -> [AXUIElement] {
    NSWorkspace.shared.runningApplications.filter {
        $0.localizedName == name || $0.bundleIdentifier == name
    }.map { AXUIElementCreateApplication($0.processIdentifier) }
}
func walk(_ e: AXUIElement, _ d: Int, _ f: (AXUIElement, Int) -> Bool) -> AXUIElement? {
    if f(e, d) { return e }
    if d > 40 { return nil }
    for k in kids(e) where s(k, "AXRole") != "AXMenuBar" {
        if let hit = walk(k, d + 1, f) { return hit }
    }
    return nil
}
func find(_ app: String, _ text: String, _ role: String?) -> AXUIElement? {
    for exact in [true, false] {
        for r in roots(app) {
            if let e = walk(
                r, 0,
                { e, _ in
                    (role == nil || s(e, "AXRole") == role)
                        && texts(e).contains {
                            exact ? $0 == text : $0.localizedCaseInsensitiveContains(text)
                        }
                })
            {
                return e
            }
        }
    }
    return nil
}
func mouse(_ p: CGPoint) {
    for t in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
        CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: .left)?
            .post(tap: .cghidEventTap)
        usleep(80_000)
    }
}
func key(_ c: CGKeyCode, _ f: CGEventFlags = []) {
    for d in [true, false] {
        let e = CGEvent(keyboardEventSource: nil, virtualKey: c, keyDown: d)
        e?.flags = f
        e?.post(tap: .cghidEventTap)
        usleep(40_000)
    }
}
switch a[0] {
case "apps":
    for r in NSWorkspace.shared.runningApplications {
        print(r.processIdentifier, r.bundleIdentifier ?? "-", r.localizedName ?? "-")
    }
case "dump":
    for r in roots(a[1]) {
        _ = walk(r, 0) { e, d in
            let t = texts(e).filter { !$0.isEmpty }
            let role = s(e, "AXRole")
            if !t.isEmpty
                || ["AXTextField", "AXButton", "AXPopUpButton", "AXCheckBox"].contains(role)
            {
                let q = frame(e)
                print(
                    String(repeating: " ", count: d) + role, t,
                    "\(Int(q.minX)),\(Int(q.minY)) \(Int(q.width))x\(Int(q.height))")
            }
            return false
        }
    }
case "press", "click":
    for _ in 0..<20 {
        if let e = find(a[1], a[2], a.count > 3 ? a[3] : nil) {
            let q = frame(e)
            var how = "press"
            if a[0] == "click" || AXUIElementPerformAction(e, "AXPress" as CFString) != .success {
                mouse(CGPoint(x: q.midX, y: q.midY))
                how = "mouse"
            }
            print("ok", how, s(e, "AXRole"), texts(e), q)
            exit(0)
        }
        usleep(500_000)
    }
    print("NOT FOUND", a[2])
    exit(1)
case "type":
    for u in a[1].utf16 {
        var c = u
        for d in [true, false] {
            let e = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: d)
            e?.keyboardSetUnicodeString(stringLength: 1, unicodeString: &c)
            e?.post(tap: .cghidEventTap)
            usleep(15_000)
        }
    }
case "tab": key(48)
case "return": key(36)
case "all": key(0, .maskCommand)
default: print("?")
}
