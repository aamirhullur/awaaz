// A person at the Mac: reads the screen by its text, and uses the real pointer and keyboard. Only for GitHub's runners.
//   person see TEXT [SECONDS] | gone TEXT [SECONDS] | texts | click TEXT [NTH] | right-of TEXT DX | click-at X Y | down KEY | up KEY | tap KEY[+KEY...] | type TEXT | shot FILE
import AppKit
import CoreML
import Vision

struct Found { let text: String; let box: CGRect }

let screen = CGDisplayBounds(CGMainDisplayID())

func picture() -> CGImage? {
    let path = NSTemporaryDirectory() + "person-\(getpid()).png"
    defer { try? FileManager.default.removeItem(atPath: path) }
    let shot = Process()
    shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    shot.arguments = ["-x", "-m", path]
    guard (try? shot.run()) != nil else { return nil }
    shot.waitUntilExit()
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(source, 0, nil)
}

/// Where a text is on the screen, in its points from the top left.
func read(_ wanted: String? = nil) -> [Found] {
    guard let image = picture() else {
        print("  no picture of the screen")
        return []
    }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = false
    // The virtual Mac's graphics and neural engine refuse the work.
    for (stage, devices) in (try? request.supportedComputeStageDevices) ?? [:] {
        for one in devices { if case .cpu = one { request.setComputeDevice(one, for: stage) } }
    }
    do { try VNImageRequestHandler(cgImage: image).perform([request]) } catch { print("  the screen was not read: \(error)") }
    var out: [Found] = []
    for line in request.results ?? [] {
        guard let best = line.topCandidates(1).first else { continue }
        var part = best.string.startIndex..<best.string.endIndex
        if let wanted {
            guard let range = best.string.range(of: wanted, options: [.caseInsensitive]) else { continue }
            part = range
        }
        let box = (try? best.boundingBox(for: part))??.boundingBox ?? line.boundingBox
        let place = CGRect(
            x: screen.minX + box.minX * screen.width, y: screen.minY + (1 - box.maxY) * screen.height,
            width: box.width * screen.width, height: box.height * screen.height)
        out.append(Found(text: best.string, box: place))
    }
    // The whole of a line before a part of one, then from the top.
    return out.sorted {
        let first = $0.text.count == wanted?.count, second = $1.text.count == wanted?.count
        return first != second ? first : $0.box.minY < $1.box.minY
    }
}

let modifiers: [String: (CGKeyCode, UInt64)] = [
    "ropt": (61, 0x80040), "opt": (58, 0x80020), "cmd": (55, 0x100008), "rcmd": (54, 0x100010), "ctrl": (59, 0x40001), "shift": (56, 0x20002),
]
let keys: [String: CGKeyCode] = [
    "escape": 53, "return": 36, "tab": 48, "space": 49, "delete": 51, "a": 0, "c": 8, "k": 40, "j": 38, "n": 45, "q": 12, "v": 9, "w": 13, "y": 16, "z": 6, "f5": 96, "comma": 43,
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
    for one in read() { print("  \(Int(one.box.minX)),\(Int(one.box.minY)) \(one.text)") }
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
