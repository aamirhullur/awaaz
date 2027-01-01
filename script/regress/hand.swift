// ADR 0013 D458
import AVFoundation
import AppKit
import ApplicationServices
import CryptoKit

struct Refusal: Error { let why: String }
typealias Request = [String: Any]

guard ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true" else {
    FileHandle.standardError.write(Data("hand uses the pointer and the keyboard, so it runs on GitHub's runners only\n".utf8))
    exit(2)
}

func now() -> Double { Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e6 }

struct Seen {
    let element: AXUIElement
    let role: String
    let id: String
    let texts: [String]
    let box: CGRect
    let depth: Int
    var text: String { texts.first ?? "" }
}

let actionable: Set<String> = [
    "AXButton", "AXCheckBox", "AXSwitch", "AXPopUpButton", "AXMenuButton", "AXTextField", "AXTextArea", "AXRadioButton", "AXMenuItem",
    "AXLink", "AXSlider", "AXSearchField",
]

func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var out: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &out) == .success ? out : nil
}

func box(of element: AXUIElement) -> CGRect? {
    guard let position = value(element, kAXPositionAttribute), let size = value(element, kAXSizeAttribute),
        CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID()
    else { return nil }
    var box = CGRect.zero
    AXValueGetValue(position as! AXValue, .cgPoint, &box.origin)
    AXValueGetValue(size as! AXValue, .cgSize, &box.size)
    return box
}

func look(at element: AXUIElement, _ depth: Int) -> Seen {
    var texts: [String] = []
    for name in [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute] {
        if let text = value(element, name) as? String, !text.isEmpty, !texts.contains(text) { texts.append(text) }
    }
    if let number = value(element, kAXValueAttribute) as? NSNumber { texts.append("=\(number)") }
    return Seen(
        element: element, role: value(element, kAXRoleAttribute) as? String ?? "",
        id: value(element, kAXIdentifierAttribute) as? String ?? "", texts: texts, box: box(of: element) ?? .zero, depth: depth)
}

func walk(_ element: AXUIElement, _ depth: Int = 0, _ visit: (Seen) -> Bool) -> Bool {
    if depth > 60 { return true }
    guard visit(look(at: element, depth)) else { return false }
    for child in value(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] where !walk(child, depth + 1, visit) { return false }
    return true
}

func roots(of pid: pid_t, _ part: String) -> [AXUIElement] {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 3)
    func one(_ name: String) -> [AXUIElement] {
        guard let found = value(app, name), CFGetTypeID(found) == AXUIElementGetTypeID() else { return [] }
        return [found as! AXUIElement]
    }
    switch part {
    case "item": return one("AXExtrasMenuBar")
    case "menubar": return one(kAXMenuBarAttribute)
    default:
        let windows = value(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
        let children = value(app, kAXChildrenAttribute) as? [AXUIElement] ?? []
        let rest = children.filter { child in
            !windows.contains { CFEqual($0, child) } && value(child, kAXRoleAttribute) as? String != "AXMenuBar"
        }
        return windows + rest
    }
}

func pid(_ request: Request) throws -> pid_t {
    if let pid = request["pid"] as? Int { return pid_t(pid) }
    guard let bundle = request["app"] as? String else { throw Refusal(why: "no pid and no app") }
    guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first(where: { !$0.isTerminated }) else {
        throw Refusal(why: "\(bundle) is not running")
    }
    return app.processIdentifier
}

func matches(_ seen: Seen, _ request: Request) -> Bool {
    if let id = request["id"] as? String, seen.id != id { return false }
    if let prefix = request["id_prefix"] as? String, !seen.id.hasPrefix(prefix) { return false }
    if let role = request["role"] as? String, seen.role != role { return false }
    if let text = request["text"] as? String, !seen.texts.contains(text) { return false }
    if let part = request["has"] as? String, !seen.texts.contains(where: { $0.range(of: part, options: .caseInsensitive) != nil }) { return false }
    return true
}
func find(_ request: Request, first: Bool = false) throws -> [Seen] {
    var found: [Seen] = []
    for root in roots(of: try pid(request), request["part"] as? String ?? "windows") {
        _ = walk(root) { seen in
            if matches(seen, request) { found.append(seen) }
            return !(first && !found.isEmpty)
        }
    }
    if first { return found }
    if request["control"] as? Bool == true {
        let inside = found.flatMap { outer -> [Seen] in
            var all: [Seen] = []
            _ = walk(outer.element) { seen in
                if actionable.contains(seen.role) { all.append(seen) }
                return true
            }
            return all
        }
        if !inside.isEmpty { return inside }
    }
    return found.filter { actionable.contains($0.role) } + found.filter { !actionable.contains($0.role) }
}

func describe(_ seen: Seen) -> Request {
    var out: Request = [
        "role": seen.role, "id": seen.id, "texts": seen.texts, "depth": seen.depth,
        "box": [seen.box.minX, seen.box.minY, seen.box.width, seen.box.height],
    ]
    if actionable.contains(seen.role) { out["enabled"] = value(seen.element, kAXEnabledAttribute) as? Bool ?? true }
    if let selected = value(seen.element, kAXSelectedAttribute) as? Bool, selected { out["selected"] = true }
    return out
}

struct Shown {
    let id: Int
    let pid: Int
    let owner: String
    let layer: Int
    let box: CGRect
}

func windows() -> [Shown] {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [Request] ?? []
    return list.compactMap { one in
        guard let id = one[kCGWindowNumber as String] as? Int, let pid = one[kCGWindowOwnerPID as String] as? Int,
            (one[kCGWindowAlpha as String] as? Double ?? 1) > 0.01, let bounds = one[kCGWindowBounds as String] as? NSDictionary,
            let box = CGRect(dictionaryRepresentation: bounds)
        else { return nil }
        return Shown(
            id: id, pid: pid, owner: one[kCGWindowOwnerName as String] as? String ?? "", layer: one[kCGWindowLayer as String] as? Int ?? 0,
            box: box)
    }
}

let source = CGEventSource(stateID: .hidSystemState)
let modifiers: [String: (code: CGKeyCode, flags: UInt64)] = [
    "ropt": (61, 0x80040), "opt": (58, 0x80020), "cmd": (55, 0x100008), "rcmd": (54, 0x100010), "ctrl": (59, 0x40001),
    "shift": (56, 0x20002),
]
let keys: [String: CGKeyCode] = [
    "a": 0, "s": 1, "d": 2, "f": 3, "z": 6, "c": 8, "v": 9, "q": 12, "w": 13, "n": 45, "k": 40, "m": 46, "comma": 43, "return": 36,
    "tab": 48, "space": 49, "delete": 51, "escape": 53, "left": 123, "right": 124, "down": 125, "up": 126, "end": 119, "home": 115,
]

func modifier(_ name: String, down: Bool, held: UInt64) throws {
    guard let key = modifiers[name], let event = CGEvent(keyboardEventSource: source, virtualKey: key.code, keyDown: down) else {
        throw Refusal(why: "no modifier \(name)")
    }
    event.type = .flagsChanged
    event.flags = CGEventFlags(rawValue: down ? held | key.flags : held)
    event.post(tap: .cghidEventTap)
}

func pause(_ ms: Double) { usleep(useconds_t(max(ms, 0) * 1000)) }

func tap(_ chord: String, hold: Double) throws {
    var held: UInt64 = 0
    let parts = chord.split(separator: "+").map(String.init)
    guard let last = parts.last else { throw Refusal(why: "no key") }
    for part in parts.dropLast() {
        try modifier(part, down: true, held: held)
        held |= modifiers[part]?.flags ?? 0
        pause(30)
    }
    if modifiers[last] != nil {
        try modifier(last, down: true, held: held)
        pause(hold)
        try modifier(last, down: false, held: held)
    } else {
        guard let code = keys[last] else { throw Refusal(why: "no key \(last)") }
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)
            event?.flags = CGEventFlags(rawValue: held)
            event?.post(tap: .cghidEventTap)
            pause(hold)
        }
    }
    for part in parts.dropLast().reversed() {
        held &= ~(modifiers[part]?.flags ?? 0)
        try modifier(part, down: false, held: held)
        pause(20)
    }
}

func pointer(_ type: CGEventType, _ point: CGPoint, clicks: Int64 = 1) {
    let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
    event?.setIntegerValueField(.mouseEventClickState, value: clicks)
    event?.post(tap: .cghidEventTap)
}

func click(_ point: CGPoint, times: Int) {
    pointer(.mouseMoved, point)
    pause(120)
    for count in 1...max(times, 1) {
        pointer(.leftMouseDown, point, clicks: Int64(count))
        pause(50)
        pointer(.leftMouseUp, point, clicks: Int64(count))
        pause(50)
    }
}

func type(_ text: String) {
    for unit in text.utf16 {
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down)
            event?.flags = []
            event?.keyboardSetUnicodeString(stringLength: 1, unicodeString: [unit])
            event?.post(tap: .cghidEventTap)
            pause(12)
        }
    }
}
func target(_ request: Request) throws -> CGPoint {
    let nth = request["nth"] as? Int ?? 0
    var found = try find(request)
    guard nth < found.count else { throw Refusal(why: "only \(found.count) of \(name(request))") }
    AXUIElementPerformAction(found[nth].element, "AXScrollToVisible" as CFString)
    pause(150)
    if request["part"] == nil { wheelIntoView(found[nth]) }
    found = try find(request)
    guard nth < found.count, !found[nth].box.isEmpty else { throw Refusal(why: "\(name(request)) has no place on the screen") }
    let point = CGPoint(x: found[nth].box.midX, y: found[nth].box.midY)
    let owner = try pid(request)
    if let front = windows().first(where: { $0.box.contains(point) && !["Dock", "Window Server"].contains($0.owner) }),
        front.pid != Int(owner), request["part"] == nil
    {
        throw Refusal(why: "\(front.owner) covers \(name(request))")
    }
    return point
}

func scrollArea(around element: AXUIElement) -> CGRect? {
    var now = element
    for _ in 0..<40 {
        guard let parent = value(now, kAXParentAttribute), CFGetTypeID(parent) == AXUIElementGetTypeID() else { return nil }
        now = parent as! AXUIElement
        if value(now, kAXRoleAttribute) as? String == "AXScrollArea" { return box(of: now) }
    }
    return nil
}

func wheelIntoView(_ seen: Seen) {
    guard let area = scrollArea(around: seen.element), !area.isEmpty else { return }
    let inner = area.insetBy(dx: 0, dy: min(12, area.height / 4))
    var last = CGFloat.nan
    var still = 0
    for _ in 0..<80 {
        guard let place = box(of: seen.element), !place.isEmpty, place.midY < inner.minY || place.midY > inner.maxY else { return }
        still = place.midY == last ? still + 1 : 0
        last = place.midY
        if still > 4 { return }
        pointer(.mouseMoved, CGPoint(x: area.midX, y: area.midY))
        let by = Int32(max(-160, min(160, inner.midY - place.midY)))
        CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 1, wheel1: by, wheel2: 0, wheel3: 0)?.post(tap: .cghidEventTap)
        pause(60)
    }
}

func name(_ request: Request) -> String {
    ["id", "id_prefix", "text", "has", "role"].compactMap { key in (request[key] as? String).map { "\(key) \"\($0)\"" } }.joined(separator: ", ")
}

func act(_ request: Request) throws {
    switch request["do"] as? String {
    case "down": try modifier(request["key"] as? String ?? "", down: true, held: 0)
    case "up": try modifier(request["key"] as? String ?? "", down: false, held: 0)
    case "tap":
        for count in 0..<(request["times"] as? Int ?? 1) {
            if count > 0 { pause(request["gap"] as? Double ?? 100) }
            try tap(request["key"] as? String ?? "", hold: request["hold"] as? Double ?? 40)
        }
    case "type": type(request["string"] as? String ?? "")
    case "click": click(try target(request), times: request["times"] as? Int ?? 1)
    case "press":
        guard let seen = try find(request).first else { throw Refusal(why: "no \(name(request))") }
        let pressed = AXUIElementPerformAction(seen.element, kAXPressAction as CFString)
        guard [.success, .failure, .cannotComplete, .attributeUnsupported, .invalidUIElement].contains(pressed) else {
            throw Refusal(why: "\(name(request)) does not press")
        }
    case "choose":
        guard var row = try find(request).first?.element else { throw Refusal(why: "no \(name(request))") }
        while value(row, kAXRoleAttribute) as? String != "AXRow" {
            guard let parent = value(row, kAXParentAttribute), CFGetTypeID(parent) == AXUIElementGetTypeID() else {
                throw Refusal(why: "\(name(request)) is in no row")
            }
            row = parent as! AXUIElement
        }
        AXUIElementSetAttributeValue(row, kAXSelectedAttribute as CFString, kCFBooleanTrue)
    case "resize":
        guard let window = try find(["pid": Int(try pid(request)), "role": "AXWindow"]).first else { throw Refusal(why: "no window") }
        var size = CGSize(width: request["width"] as? Double ?? 0, height: request["height"] as? Double ?? 0)
        guard let wanted = AXValueCreate(.cgSize, &size),
            AXUIElementSetAttributeValue(window.element, kAXSizeAttribute as CFString, wanted) == .success
        else { throw Refusal(why: "the window kept its size") }
    case "click_at": click(CGPoint(x: request["x"] as? Double ?? 0, y: request["y"] as? Double ?? 0), times: request["times"] as? Int ?? 1)
    case "move": pointer(.mouseMoved, CGPoint(x: request["x"] as? Double ?? 0, y: request["y"] as? Double ?? 0))
    case "launch":
        let open = Process()
        open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        open.arguments = request["arguments"] as? [String] ?? []
        try open.run()
        open.waitUntilExit()
        guard open.terminationStatus == 0 else { throw Refusal(why: "open left with \(open.terminationStatus)") }
    case "quit":
        guard NSRunningApplication(processIdentifier: try pid(request))?.terminate() == true else { throw Refusal(why: "it did not take the quit") }
    case "front":
        guard NSRunningApplication(processIdentifier: try pid(request))?.activate(options: [.activateAllWindows]) == true else {
            throw Refusal(why: "it did not come to the front")
        }
    case let other: throw Refusal(why: "cannot \(other ?? "nothing")")
    }
}
func holds(_ until: Request) -> Bool {
    if let panel = until["window"] as? Request {
        guard let owner = try? pid(until) else { return false }
        let floats = panel["floats"] as? Bool ?? false
        let isThere = windows().contains {
            $0.pid == Int(owner) && ($0.layer > 0 && $0.layer < 20) == floats && $0.box.width >= panel["width"] as? Double ?? 1
                && $0.box.height >= panel["height"] as? Double ?? 1 && ($0.layer == 0 || floats)
        }
        return isThere != (until["gone"] as? Bool ?? false)
    }
    if let before = until["not_value"] as? String {
        guard let seen = try? find(until).first, let text = value(seen.element, kAXValueAttribute) as? String else { return false }
        return text != before
    }
    if until["ended"] as? Bool == true { return (try? pid(until)) == nil }
    let found = (try? find(until, first: until["enabled"] == nil)) ?? []
    if until["gone"] as? Bool == true { return found.isEmpty }
    if until["enabled"] as? Bool == true { return found.contains { actionable.contains($0.role) && value($0.element, kAXEnabledAttribute) as? Bool ?? true } }
    return !found.isEmpty
}

func wait(_ until: Request, from began: Double) throws -> Double {
    let limit = (until["seconds"] as? Double ?? 10) * 1000
    let every = until["every_ms"] as? Double ?? 100
    repeat {
        if holds(until) { return now() - began }
        pause(every)
    } while now() - began < limit
    throw Refusal(why: "after \(Int(limit / 1000)) s, still not so: \(until["gone"] as? Bool == true ? "gone: " : "")\(until["window"] != nil ? "a window" : name(until))")
}

func usage(_ pid: pid_t) throws -> (cpu: Double, footprint: Double, peak: Double, wakeups: Double) {
    var info = rusage_info_v4()
    let answer = withUnsafeMutablePointer(to: &info) { pointer in
        pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
    }
    guard answer == 0 else { throw Refusal(why: "no counts for \(pid)") }
    var base = mach_timebase_info_data_t()
    mach_timebase_info(&base)
    let ticks = Double(info.ri_user_time + info.ri_system_time)
    return (
        ticks * Double(base.numer) / Double(base.denom) / 1e6, Double(info.ri_phys_footprint) / 1_048_576,
        Double(info.ri_lifetime_max_phys_footprint) / 1_048_576, Double(info.ri_interrupt_wkups)
    )
}
func scroll(_ request: Request) throws -> Request {
    let owner = try pid(request)
    let point = try target(request)
    pointer(.mouseMoved, point)
    pause(200)
    let app = AXUIElementCreateApplication(owner)
    AXUIElementSetMessagingTimeout(app, 5)
    let before = try usage(owner)
    let began = now()
    let length = (request["seconds"] as? Double ?? 3) * 1000
    var late: [Double] = []
    var step = 0
    while now() - began < length {
        let isDown = (step / 40) % 2 == 0
        CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 1, wheel1: isDown ? -24 : 24, wheel2: 0, wheel3: 0)?
            .post(tap: .cghidEventTap)
        let asked = now()
        _ = value(app, kAXFocusedWindowAttribute)
        let took = now() - asked
        late.append(took)
        pause(16 - took)
        step += 1
    }
    let after = try usage(owner)
    late.sort()
    return ["cpu_ms_per_s": (after.cpu - before.cpu) / (now() - began) * 1000, "worst_ms": late.last ?? 0, "p95_ms": late[late.count * 95 / 100]]
}
func clockRatio() throws -> Double {
    func known() -> Double {
        var use = rusage()
        getrusage(RUSAGE_SELF, &use)
        return Double(use.ru_utime.tv_sec + use.ru_stime.tv_sec) * 1000 + Double(use.ru_utime.tv_usec + use.ru_stime.tv_usec) / 1000
    }
    let before = (try usage(getpid()).cpu, known())
    let until = now() + 300
    while now() < until {}
    return (try usage(getpid()).cpu - before.0) / (known() - before.1)
}

func answer(_ request: Request) throws -> Request {
    switch request["do"] as? String {
    case "enclave":
        guard SecureEnclave.isAvailable else { return ["enclave": false] }
        return ["enclave": (try? SecureEnclave.P256.KeyAgreement.PrivateKey()) != nil]
    case "clock": return ["ratio": try clockRatio()]
    case "pid": return ["pid": Int(try pid(request))]
    case "find": return ["found": try find(request).prefix(200).map(describe)]
    case "tree":
        var all: [Request] = []
        for root in roots(of: try pid(request), request["part"] as? String ?? "windows") {
            _ = walk(root) { seen in
                all.append(describe(seen))
                return all.count < 4000
            }
        }
        return ["tree": all]
    case "windows": return ["windows": windows().map { ["id": $0.id, "pid": $0.pid, "owner": $0.owner, "layer": $0.layer, "box": [$0.box.minX, $0.box.minY, $0.box.width, $0.box.height]] }]
    case "value":
        guard let seen = try find(request).first else { throw Refusal(why: "no \(name(request))") }
        return ["value": value(seen.element, kAXValueAttribute) as? String ?? ""]
    case "select":
        guard let seen = try find(request).first else { throw Refusal(why: "no \(name(request))") }
        var range = CFRange(location: request["from"] as? Int ?? 0, length: request["length"] as? Int ?? 0)
        guard let chosen = AXValueCreate(.cfRange, &range),
            AXUIElementSetAttributeValue(seen.element, kAXSelectedTextRangeAttribute as CFString, chosen) == .success
        else { throw Refusal(why: "the text was not selected") }
        return [:]
    case "wait": return ["ms": try wait(request, from: now())]
    case "time":
        guard let action = request["act"] as? Request, let until = request["until"] as? Request else { throw Refusal(why: "nothing to time") }
        var began = now()
        if action["do"] as? String == "click" {
            let point = try target(action)
            pointer(.mouseMoved, point)
            pause(120)
            began = now()
            pointer(.leftMouseDown, point)
            pause(50)
            pointer(.leftMouseUp, point)
        } else {
            try act(action)
        }
        return ["ms": try wait(until, from: began)]
    case "usage":
        let counts = try usage(try pid(request))
        return ["cpu_ms": counts.cpu, "footprint_mb": counts.footprint, "peak_mb": counts.peak, "wakeups": counts.wakeups]
    case "idle":
        let owner = try pid(request)
        let before = try usage(owner)
        let began = now()
        pause((request["seconds"] as? Double ?? 10) * 1000)
        let after = try usage(owner)
        let seconds = (now() - began) / 1000
        return ["cpu_ms_per_s": (after.cpu - before.cpu) / seconds, "wakeups_per_s": (after.wakeups - before.wakeups) / seconds]
    case "scroll": return try scroll(request)
    default:
        try act(request)
        return [:]
    }
}

setvbuf(stdout, nil, _IOLBF, 0)
while let line = readLine() {
    var out: Request
    do {
        guard let request = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? Request else { throw Refusal(why: "not a request") }
        out = try answer(request)
        out["ok"] = true
    } catch let refusal as Refusal {
        out = ["ok": false, "why": refusal.why]
    } catch {
        out = ["ok": false, "why": "\(error)"]
    }
    let data = (try? JSONSerialization.data(withJSONObject: out)) ?? Data("{\"ok\":false,\"why\":\"no words for the answer\"}".utf8)
    print(String(decoding: data, as: UTF8.self))
}
