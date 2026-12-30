// A person at the Mac: reads the screen by its text, and uses the real pointer and keyboard. Only for GitHub's runners.
//   person see TEXT [SECONDS] | gone TEXT [SECONDS] | texts | click TEXT [NTH] | right-of TEXT DX | click-at X Y | down KEY | up KEY | tap KEY[+KEY...] | type TEXT | shot FILE
import AppKit
import ApplicationServices

struct Found { let text: String; let box: CGRect }

let screen = CGDisplayBounds(CGMainDisplayID())

/// The windows from the front one back, as (program, place).
func windows() -> [(pid_t, CGRect)] {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    return list.compactMap { one in
        guard let pid = one[kCGWindowOwnerPID as String] as? pid_t, (one[kCGWindowAlpha as String] as? Double ?? 1) > 0,
            let bounds = one[kCGWindowBounds as String] as? NSDictionary, let box = CGRect(dictionaryRepresentation: bounds)
        else { return nil }
        // The Dock and the window server have clear windows over everything.
        let owner = one[kCGWindowOwnerName as String] as? String ?? ""
        if ["Dock", "Window Server", "WindowManager", "Notification Center"].contains(owner) { return nil }
        return (pid, box)
    }
}

func value(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
    var out: CFTypeRef?
    return AXUIElementCopyAttributeValue(e, name as CFString, &out) == .success ? out : nil
}

func place(_ e: AXUIElement) -> CGRect? {
    guard let position = value(e, kAXPositionAttribute), let size = value(e, kAXSizeAttribute) else { return nil }
    var box = CGRect.zero
    AXValueGetValue(position as! AXValue, .cgPoint, &box.origin)
    AXValueGetValue(size as! AXValue, .cgSize, &box.size)
    return box.width > 0 && box.height > 0 ? box : nil
}

func gather(_ e: AXUIElement, _ depth: Int, _ take: (String, CGRect) -> Void) {
    if depth > 40 { return }
    if let box = place(e) {
        for name in [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute] {
            if let text = value(e, name) as? String, !text.isEmpty { take(text, box) }
        }
    }
    for child in value(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] { gather(child, depth + 1, take) }
}

/// What the windows, menus and menu bar items say, where no other window is over it.
func said() -> [Found] {
    let shown = windows()
    var out: [Found] = []
    for pid in Set(shown.map(\.0)) {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1.5)
        var roots = value(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
        for name in ["AXExtrasMenuBar", "AXFocusedWindow"] { if let one = value(app, name) { roots.append(one as! AXUIElement) } }
        for root in roots {
            gather(root, 0) { text, box in
                let middle = CGPoint(x: box.midX, y: box.midY)
                let front = shown.first { $0.1.contains(middle) }
                if front == nil || front!.0 == pid || box.minY < 40 { out.append(Found(text: text, box: box)) }
            }
        }
    }
    return out
}

/// What the picture of the screen says, for programs that tell nothing.
func seen() -> [Found] {
    let base = NSTemporaryDirectory() + "person-\(getpid())"
    defer { try? FileManager.default.removeItem(atPath: base + ".png") }
    func run(_ path: String, _ arguments: [String]) -> String {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = arguments
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
    _ = run("/usr/sbin/screencapture", ["-x", "-m", base + ".png"])
    // Small letters are read better when they are larger.
    _ = run("/usr/bin/sips", ["-Z", "3840", base + ".png"])
    // White letters on blue are read only from the negative.
    if let image = NSImage(contentsOfFile: base + ".png")?.cgImage(forProposedRect: nil, context: nil, hints: nil),
        let c = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    {
        let all = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        c.draw(image, in: all)
        c.setBlendMode(.difference)
        c.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        c.fill(all)
        if let negative = c.makeImage() { try? NSBitmapImageRep(cgImage: negative).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: base + "-n.png")) }
    }
    defer { try? FileManager.default.removeItem(atPath: base + "-n.png") }
    var lines: [(String, CGRect)] = []
    var last = ""
    let rows = [base + ".png", base + "-n.png"].flatMap { file in run("/opt/homebrew/bin/tesseract", [file, "-", "--psm", "11", "tsv"]).split(separator: "\n").dropFirst().map { file + "\t" + $0 } }
    for named in rows {
        let row = named.split(separator: "\t", maxSplits: 1)[1]
        let cells = row.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        guard cells.count == 12, !cells[11].trimmingCharacters(in: .whitespaces).isEmpty, let x = Double(cells[6]), let y = Double(cells[7]), let w = Double(cells[8]), let h = Double(cells[9]) else { continue }
        let scale = max(screen.width, screen.height) / 3840
        let box = CGRect(x: x * scale, y: y * scale, width: w * scale, height: h * scale)
        let line = String(named.prefix(base.count + 6)) + cells[2...4].joined(separator: ".")
        if line == last { lines[lines.count - 1] = (lines[lines.count - 1].0 + " " + cells[11], lines[lines.count - 1].1.union(box)) } else { lines.append((cells[11], box)) }
        last = line
    }
    return lines.map { Found(text: $0.0, box: $0.1) }
}

/// Where a text is on the screen, the whole of a thing's text before a part of one, then the smallest thing.
func read(_ wanted: String) -> [Found] {
    func matching(_ all: [Found]) -> [Found] {
        let hits = all.filter { $0.text.range(of: wanted, options: .caseInsensitive) != nil }
        return hits.sorted {
            let first = $0.text.count == wanted.count, second = $1.text.count == wanted.count
            return first != second ? first : $0.box.width * $0.box.height < $1.box.width * $1.box.height
        }
    }
    let told = matching(said())
    return told.isEmpty ? matching(seen()) : told
}

let modifiers: [String: (CGKeyCode, UInt64)] = [
    "ropt": (61, 0x80040), "opt": (58, 0x80020), "cmd": (55, 0x100008), "rcmd": (54, 0x100010), "ctrl": (59, 0x40001), "shift": (56, 0x20002),
]
let keys: [String: CGKeyCode] = [
    "escape": 53, "return": 36, "tab": 48, "space": 49, "delete": 51, "a": 0, "c": 8, "k": 40, "j": 38, "n": 45, "q": 12, "v": 9, "right": 124, "w": 13, "y": 16, "z": 6, "f5": 96, "comma": 43,
]
let source = CGEventSource(stateID: .hidSystemState)

func modifier(_ name: String, _ isDown: Bool, _ held: UInt64) {
    guard let (code, flags) = modifiers[name], let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: isDown) else { fail("no key \(name)") }
    e.type = .flagsChanged
    e.flags = CGEventFlags(rawValue: isDown ? held | flags : held)
    e.post(tap: .cghidEventTap)
    usleep(60_000)
}

func click(_ p: CGPoint) {
    for (type, wait) in [(CGEventType.mouseMoved, 250_000), (.leftMouseDown, 80_000), (.leftMouseUp, 150_000)] {
        CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
        usleep(useconds_t(wait))
    }
}

func fail(_ why: String) -> Never {
    print("  NO: \(why)")
    exit(1)
}

func waitFor(_ text: String, _ seconds: Double, there: Bool) -> [Found]? {
    let end = Date().addingTimeInterval(seconds)
    repeat {
        let found = read(text)
        if found.isEmpty != there { return found }
        usleep(300_000)
    } while Date() < end
    return nil
}

let words = Array(CommandLine.arguments.dropFirst())
guard words.count > 0 else { fail("say what to do") }
let arg = words.count > 1 ? words[1] : ""
let number = words.count > 2 ? Double(words[2]) ?? 0 : 0
switch words[0] {
case "see":
    guard waitFor(arg, max(number, 8), there: true) != nil else { fail("\"\(arg)\" is not on the screen") }
    print("  saw \"\(arg)\"")
case "gone":
    guard waitFor(arg, max(number, 8), there: false) != nil else { fail("\"\(arg)\" is still on the screen") }
    print("  \"\(arg)\" is gone")
case "texts":
    for (from, all) in [("says", said()), ("picture", seen())] {
        for one in all { print("  \(from) \(Int(one.box.minX)),\(Int(one.box.minY)) \(one.text.prefix(120))") }
    }
case "click", "right-of":
    guard let found = waitFor(arg, 8, there: true) else { fail("\"\(arg)\" is not there to click") }
    let place = words[0] == "click" ? max(Int(number), 1) - 1 : 0
    guard place < found.count else { fail("only \(found.count) of \"\(arg)\"") }
    let box = found[place].box
    let p = CGPoint(x: words[0] == "click" ? box.midX : box.minX + number, y: box.midY)
    click(p)
    print("  clicked \"\(arg)\" at \(Int(p.x)),\(Int(p.y))")
case "click-at":
    click(CGPoint(x: Double(arg) ?? 0, y: number))
    print("  clicked at \(arg),\(Int(number))")
case "down": modifier(arg, true, 0)
case "up": modifier(arg, false, 0)
case "tap":
    var held: UInt64 = 0
    let parts = arg.split(separator: "+").map(String.init)
    for one in parts.dropLast() {
        modifier(one, true, held)
        held |= modifiers[one]!.1
    }
    guard let last = parts.last else { fail("no key") }
    if modifiers[last] != nil {
        modifier(last, true, held)
        modifier(last, false, held)
    } else {
        guard let code = keys[last] else { fail("no key \(last)") }
        for isDown in [true, false] {
            let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: isDown)
            e?.flags = CGEventFlags(rawValue: held)
            e?.post(tap: .cghidEventTap)
            usleep(60_000)
        }
    }
    for one in parts.dropLast().reversed() {
        held &= ~modifiers[one]!.1
        modifier(one, false, held)
    }
    print("  pressed \(arg)")
case "type":
    for c in arg.utf16 {
        for isDown in [true, false] {
            let e = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: isDown)
            e?.flags = []
            e?.keyboardSetUnicodeString(stringLength: 1, unicodeString: [c])
            e?.post(tap: .cghidEventTap)
            usleep(15_000)
        }
    }
    print("  typed \(arg)")
default: fail("cannot \(words[0])")
}
