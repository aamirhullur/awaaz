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
func all(_ app: String, _ roles: [String]) -> [AXUIElement] {
    var out: [AXUIElement] = []
    for r in roots(app) {
        _ = walk(r, 0) { e, _ in
            if roles.contains(s(e, "AXRole")) { out.append(e) }
            return false
        }
    }
    return out
}
func type(_ text: String) {
    for u in text.utf16 {
        var c = u
        for d in [true, false] {
            let e = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: d)
            e?.flags = []
            e?.keyboardSetUnicodeString(stringLength: 1, unicodeString: &c)
            e?.post(tap: .cghidEventTap)
            usleep(15_000)
        }
    }
}
func holds(_ e: AXUIElement, _ text: String) -> Bool {
    texts(e).contains { $0.localizedCaseInsensitiveContains(text) }
}
func input(_ app: String, _ label: String) -> AXUIElement? {
    let boxes = all(app, ["AXTextField", "AXSecureTextField", "AXComboBox"])
    if let own = boxes.first(where: { holds($0, label) }) { return own }
    for w in all(app, ["AXStaticText"]) where holds(w, label) {
        let y = frame(w).midY
        let near = boxes.min { abs(frame($0).midY - y) < abs(frame($1).midY - y) }
        if let near, abs(frame(near).midY - y) < 14 { return near }
    }
    return nil
}
switch a[0] {
case "fill":
    for _ in 0..<10 {
        if let e = input(a[1], a[2]) {
            let q = frame(e)
            mouse(CGPoint(x: q.maxX - 12, y: q.midY))
            usleep(200_000)
            if !value(e).isEmpty {
                AXUIElementSetAttributeValue(e, "AXValue" as CFString, "" as CFString)
            }
            type(a[3])
            usleep(200_000)
            print("ok fill", a[2], texts(e), q)
            exit(0)
        }
        usleep(500_000)
    }
    print("NOT FOUND", a[2])
    exit(1)
case "off":
    for e in all(a[1], ["AXCheckBox"]) where holds(e, a[2]) {
        if value(e) == "1" { AXUIElementPerformAction(e, "AXPress" as CFString) }
        usleep(300_000)
        print("ok off", texts(e))
        exit(0)
    }
    print("NOT FOUND", a[2])
    exit(1)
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
            AXUIElementPerformAction(e, "AXScrollToVisible" as CFString)
            usleep(300_000)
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
case "has":
    exit(find(a[1], a[2], a.count > 3 ? a[3] : nil) == nil ? 1 : 0)
case "inside":
    guard let e = find(a[1], a[2], nil) else {
        print("NOT FOUND", a[2])
        exit(1)
    }
    let q = frame(e)
    let spot = CGPoint(
        x: q.minX + q.width * Double(a[3])!, y: q.minY + q.height * Double(a[4])!)
    mouse(spot)
    print("ok inside", s(e, "AXRole"), texts(e), q, spot)
case "pick":
    guard let popup = find(a[1], a[2], "AXPopUpButton") else {
        print("NOT FOUND", a[2])
        exit(1)
    }
    AXUIElementPerformAction(popup, "AXPress" as CFString)
    for _ in 0..<10 {
        usleep(500_000)
        if let item = find(a[1], a[3], "AXMenuItem") {
            AXUIElementPerformAction(item, "AXPress" as CFString)
            print("ok pick", texts(item))
            exit(0)
        }
    }
    print("NOT FOUND", a[3])
    exit(1)
case "type": type(a[1])
case "tab": key(48)
case "return": key(36)
case "all": key(0, .maskCommand)
default: print("?")
}
