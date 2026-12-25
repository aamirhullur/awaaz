import AppKit
import CoreText
import SwiftUI

struct Idx: TextAttribute { let index: Int }

final class Box: @unchecked Sendable {
    var layout: [Line] = []
    var draws = 0
}
struct Line: Equatable {
    var word: Int
    var char: Int
    var rect: CGRect
}

struct Capture: TextRenderer {
    let box: Box
    var dropped = 0
    var scale: CGFloat = 1
    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        box.draws += 1
        var first: Text.Layout.CharacterIndex?
        for line in layout {
            for run in line {
                for i in run.characterIndices { first = first.map { min($0, i) } ?? i }
            }
        }
        box.layout = layout.map { line in
            var word = Int.max
            var char = Int.max
            for run in line {
                word = min(word, run[Idx.self]?.index ?? Int.max)
                for i in run.characterIndices { char = min(char, first!.distance(to: i)) }
            }
            return Line(word: word, char: char, rect: line.typographicBounds.rect)
        }
        if dropped > 0, layout.count > 1, let top = layout.first, let low = layout.last {
            let pitch =
                (low.typographicBounds.rect.minY - top.typographicBounds.rect.minY)
                / CGFloat(layout.count - 1)
            func height(_ lines: Int) -> CGFloat {
                ((CGFloat(lines) * pitch - spacing) * scale).rounded(.up) / scale
            }
            context.translateBy(
                x: 0,
                y: height(layout.count) - height(layout.count + dropped) + CGFloat(dropped) * pitch)
        }
        for line in layout { for run in line { context.draw(run) } }
    }
}

func nested(_ words: [String], _ base: Int) -> Text {
    words.enumerated().reduce(Text(verbatim: "")) {
        Text("\($0)\(Text(verbatim: $1.element).customAttribute(Idx(index: base + $1.offset)))")
    }
}
func balanced(_ words: ArraySlice<String>, _ base: Int) -> Text {
    if words.count <= 1 {
        return words.first.map {
            Text(verbatim: $0).customAttribute(Idx(index: base + words.startIndex))
        } ?? Text(verbatim: "")
    }
    let mid = words.startIndex + words.count / 2
    return Text("\(balanced(words[..<mid], base))\(balanced(words[mid...], base))")
}

let spacing: CGFloat = {
    let f = NSFont.systemFont(ofSize: 15)
    return max(0, 20 - (f.ascender - f.descender + f.leading))
}()

struct Out {
    var lines: [Line]
    var size: CGSize
    var pixels: [UInt8]
    var ms: Double
}

@MainActor func lay(
    _ text: Text, _ width: CGFloat, rtlEnv: Bool = false, dropped: Int = 0, scale: CGFloat = 1
) -> Out {
    let box = Box()
    var size = CGSize.zero
    let view = text.font(.system(size: 15, weight: .regular)).lineSpacing(spacing)
        .foregroundStyle(Color.white)
        .textRenderer(Capture(box: box, dropped: dropped, scale: scale))
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGSize.self) {
            $0.size
        } action: {
            size = $0
        }
        .frame(height: 100, alignment: .bottom).clipped()
        .frame(width: width)
        .environment(\.locale, Locale(identifier: "en_US"))
        .environment(\.displayScale, scale)
        .environment(\.layoutDirection, rtlEnv ? .rightToLeft : .leftToRight)
        .background(Color.black)
    let host = NSHostingView(rootView: view)
    let window = NSWindow(
        contentRect: CGRect(x: 0, y: 0, width: width, height: 100), styleMask: [.borderless],
        backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    window.contentView = host
    host.frame = CGRect(x: 0, y: 0, width: width, height: 100)
    let t = ContinuousClock.now
    host.layoutSubtreeIfNeeded()
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(width) * 2, pixelsHigh: 200, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = CGSize(width: width, height: 100)
    host.cacheDisplay(in: host.bounds, to: rep)
    let ms = (ContinuousClock.now - t) / .milliseconds(1)
    RunLoop.main.run(until: Date())
    let bytes = Array(
        UnsafeBufferPointer(start: rep.bitmapData!, count: rep.bytesPerRow * rep.pixelsHigh))
    window.contentView = nil
    window.close()
    return Out(lines: box.layout, size: size, pixels: bytes, ms: ms)
}

func attributed(
    _ words: [String], _ strategy: NSParagraphStyle.LineBreakStrategy, split: Bool
) -> NSAttributedString {
    let style = NSMutableParagraphStyle()
    style.lineSpacing = spacing
    style.lineBreakStrategy = strategy
    let base: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 15), .paragraphStyle: style,
    ]
    guard split else { return NSAttributedString(string: words.joined(), attributes: base) }
    let out = NSMutableAttributedString()
    for (i, w) in words.enumerated() {
        var a = base
        a[.init("w")] = i
        out.append(NSAttributedString(string: w, attributes: a))
    }
    return out
}

func tk2(_ s: NSAttributedString, _ width: CGFloat) -> [Int] {
    let storage = NSTextContentStorage()
    let manager = NSTextLayoutManager()
    storage.addTextLayoutManager(manager)
    let container = NSTextContainer(size: CGSize(width: width, height: 0))
    container.lineFragmentPadding = 0
    manager.textContainer = container
    storage.attributedString = s
    var starts: [Int] = []
    manager.enumerateTextLayoutFragments(
        from: storage.documentRange.location, options: [.ensuresLayout]
    ) { f in
        let at = storage.offset(from: storage.documentRange.location, to: f.rangeInElement.location)
        for l in f.textLineFragments { starts.append(at + l.characterRange.location) }
        return true
    }
    return starts
}
func tk1(_ s: NSAttributedString, _ width: CGFloat) -> [Int] {
    let storage = NSTextStorage(attributedString: s)
    let manager = NSLayoutManager()
    let container = NSTextContainer(size: CGSize(width: width, height: 1e7))
    container.lineFragmentPadding = 0
    manager.addTextContainer(container)
    storage.addLayoutManager(manager)
    var starts: [Int] = []
    manager.enumerateLineFragments(forGlyphRange: manager.glyphRange(for: container)) {
        _, _, _, g, _ in
        starts.append(manager.characterRange(forGlyphRange: g, actualGlyphRange: nil).location)
    }
    return starts
}
func ct(_ s: NSAttributedString, _ width: CGFloat) -> [Int] {
    let setter = CTTypesetterCreateWithAttributedString(s)
    var starts: [Int] = []
    var at = 0
    while at < s.length {
        starts.append(at)
        at += max(1, CTTypesetterSuggestLineBreak(setter, at, Double(width)))
    }
    return starts
}
func ctFrame(_ s: NSAttributedString, _ width: CGFloat) -> [Int] {
    let setter = CTFramesetterCreateWithAttributedString(s)
    let frame = CTFramesetterCreateFrame(
        setter, CFRange(),
        CGPath(rect: CGRect(x: 0, y: 0, width: width, height: 1e6), transform: nil), nil)
    return (CTFrameGetLines(frame) as! [CTLine]).map { CTLineGetStringRange($0).location }
}

struct Rng: RandomNumberGenerator {
    var s: UInt64
    mutating func next() -> UInt64 {
        s &+= 0x9E37_79B9_7F4A_7C15
        var z = s
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

let en =
    "please move the garden meeting to friday and tell marlow that our draft needs another careful review before lunch. We could also paint a small kettle near the window, TV AV To Yo. half-finished well-known 3,400 it's (maybe) and/or https://example.com/a/long/path"
    .split(separator: " ").map(String.init)
let ar =
    "\u{645}\u{646} \u{641}\u{636}\u{644}\u{643} \u{627}\u{646}\u{642}\u{644} \u{627}\u{62C}\u{62A}\u{645}\u{627}\u{639} \u{627}\u{644}\u{62D}\u{62F}\u{64A}\u{642}\u{629} \u{625}\u{644}\u{649} \u{64A}\u{648}\u{645} \u{627}\u{644}\u{62C}\u{645}\u{639}\u{629} \u{648}\u{623}\u{62E}\u{628}\u{631} \u{627}\u{644}\u{641}\u{631}\u{64A}\u{642} \u{623}\u{646} \u{627}\u{644}\u{645}\u{633}\u{648}\u{62F}\u{629} \u{62A}\u{62D}\u{62A}\u{627}\u{62C} \u{645}\u{631}\u{627}\u{62C}\u{639}\u{629} \u{623}\u{62E}\u{631}\u{649}\u{60C} \u{642}\u{628}\u{644} \u{627}\u{644}\u{63A}\u{62F}\u{627}\u{621} 25"
    .split(separator: " ").map(String.init)
let he =
    "\u{5D1}\u{5D1}\u{5E7}\u{5E9}\u{5D4} \u{5DC}\u{5D4}\u{5E2}\u{5D1}\u{5D9}\u{5E8} \u{5D0}\u{5EA} \u{5E4}\u{5D2}\u{5D9}\u{5E9}\u{5EA} \u{5D4}\u{5D2}\u{5DF} \u{5DC}\u{5D9}\u{5D5}\u{5DD} \u{5E9}\u{5D9}\u{5E9}\u{5D9} \u{5D5}\u{5DC}\u{5E1}\u{5E4}\u{5E8} \u{5DC}\u{5DB}\u{5D5}\u{5DC}\u{5DD} \u{5E9}\u{5D4}\u{5D8}\u{5D9}\u{5D5}\u{5D8}\u{5D4} \u{5E6}\u{5E8}\u{5D9}\u{5DB}\u{5D4} \u{5E2}\u{5D5}\u{5D3} \u{5D1}\u{5D3}\u{5D9}\u{5E7}\u{5D4}."
    .split(
        separator: " "
    ).map(String.init)
let hi =
    "\u{915}\u{943}\u{92A}\u{92F}\u{93E} \u{92C}\u{917}\u{940}\u{91A}\u{947} \u{915}\u{940} \u{92C}\u{948}\u{920}\u{915} \u{936}\u{941}\u{915}\u{94D}\u{930}\u{935}\u{93E}\u{930} \u{915}\u{94B} \u{932}\u{947} \u{91C}\u{93E}\u{90F}\u{901} \u{914}\u{930} \u{938}\u{92C}\u{915}\u{94B} \u{92C}\u{924}\u{93E}\u{90F}\u{901} \u{915}\u{93F} \u{92E}\u{938}\u{94C}\u{926}\u{947} \u{915}\u{94B} \u{90F}\u{915} \u{914}\u{930} \u{938}\u{92E}\u{940}\u{915}\u{94D}\u{937}\u{93E} \u{91A}\u{93E}\u{939}\u{93F}\u{90F}\u{964}"
    .split(separator: " ").map(
        String.init)
let zh = Array(
    "\u{8BF7}\u{628A}\u{82B1}\u{56ED}\u{4F1A}\u{8BAE}\u{6539}\u{5230}\u{661F}\u{671F}\u{4E94},\u{544A}\u{8BC9}\u{5927}\u{5BB6}\u{6211}\u{4EEC}\u{7684}\u{8349}\u{7A3F}\u{5728}\u{5348}\u{996D}\u{524D}\u{8FD8}\u{9700}\u{8981}\u{518D}\u{4ED4}\u{7EC6}\u{68C0}\u{67E5}\u{4E00}\u{904D}\u{3002}\u{6211}\u{4EEC}\u{4E5F}\u{53EF}\u{4EE5}\u{5728}\u{7A97}\u{8FB9}\u{753B}\u{4E00}\u{4E2A}\u{5C0F}\u{6C34}\u{58F6}"
)
let ja = Array(
    "\u{5EAD}\u{306E}\u{4F1A}\u{8B70}\u{3092}\u{91D1}\u{66DC}\u{65E5}\u{306B}\u{79FB}\u{3057}\u{3066}\u{304F}\u{3060}\u{3055}\u{3044}\u{3002}\u{307F}\u{3093}\u{306A}\u{306B}\u{539F}\u{7A3F}\u{306F}\u{663C}\u{98DF}\u{306E}\u{524D}\u{306B}\u{3082}\u{3046}\u{4E00}\u{5EA6}\u{898B}\u{76F4}\u{3057}\u{304C}\u{5FC5}\u{8981}\u{3060}\u{3068}\u{4F1D}\u{3048}\u{3066}\u{304F}\u{3060}\u{3055}\u{3044}\u{3001}\u{30AB}\u{30FC}\u{30C6}\u{30F3}\u{3082}"
)
let th =
    "\u{E01}\u{E23}\u{E38}\u{E13}\u{E32}\u{E22}\u{E49}\u{E32}\u{E22}\u{E01}\u{E32}\u{E23}\u{E1B}\u{E23}\u{E30}\u{E0A}\u{E38}\u{E21}\u{E2A}\u{E27}\u{E19}\u{E44}\u{E1B}\u{E27}\u{E31}\u{E19}\u{E28}\u{E38}\u{E01}\u{E23}\u{E4C}\u{E41}\u{E25}\u{E30}\u{E1A}\u{E2D}\u{E01}\u{E17}\u{E38}\u{E01}\u{E04}\u{E19}\u{E27}\u{E48}\u{E32}\u{E23}\u{E48}\u{E32}\u{E07}\u{E02}\u{E2D}\u{E07}\u{E40}\u{E23}\u{E32}\u{E15}\u{E49}\u{E2D}\u{E07}\u{E15}\u{E23}\u{E27}\u{E08}\u{E17}\u{E32}\u{E19}\u{E2D}\u{E35}\u{E01}\u{E04}\u{E23}\u{E31}\u{E49}\u{E07}\u{E01}\u{E48}\u{E2D}\u{E19}\u{E2D}\u{E32}\u{E2B}\u{E32}\u{E23}\u{E01}\u{E25}\u{E32}\u{E07}\u{E27}\u{E31}\u{E19}"
let em = [
    "\u{1F389}", "\u{1F469}\u{200D}\u{1F469}\u{200D}\u{1F467}", "\u{1F1EE}\u{1F1F3}", "ok",
    "\u{1F44D}\u{1F3FD}", "fine", "now",
]

func corpus(_ name: String, _ n: Int, _ r: inout Rng) -> [String] {
    func pick(_ list: [String], _ i: Int, _ r: inout Rng) -> String {
        (i == 0 ? "" : " ") + list.randomElement(using: &r)!
    }
    var out: [String] = []
    for i in 0..<n {
        let gap = i == 0 ? "" : " "
        switch name {
        case "english": out.append(pick(en, i, &r))
        case "letters": out.append(pick(["a", "I", "i", "o", "x"], i, &r))
        case "arabic": out.append(pick(ar, i, &r))
        case "hebrew": out.append(pick(he, i, &r))
        case "english then arabic": out.append(pick(i < 12 ? en : ar, i, &r))
        case "arabic then english": out.append(pick(i < 12 ? ar : en, i, &r))
        case "mixed":
            let list = [en, en, ar, he].randomElement(using: &r)!
            out.append(pick(list, i, &r))
        case "hindi": out.append(pick(hi, i, &r))
        case "emoji": out.append(pick(em, i, &r))
        case "scripts":
            let list = [en, hi, em, zh.map(String.init), ja.map(String.init)].randomElement(
                using: &r)!
            out.append(pick(list, i, &r))
        case "newlines":
            let turn = i > 0 && Int.random(in: 0..<14, using: &r) == 0
            let lead = turn ? ["\n", "\n\n", "\n- ", " \n"].randomElement(using: &r)! : gap
            out.append(lead + en.randomElement(using: &r)!)
        case "newlines mixed":
            let turn = i > 0 && Int.random(in: 0..<14, using: &r) == 0
            let list = [en, ar].randomElement(using: &r)!
            out.append((turn ? "\n" : gap) + list.randomElement(using: &r)!)
        case "wide spaces":
            let lead = i == 0 ? "" : String(repeating: " ", count: Int.random(in: 1...4, using: &r))
            out.append(lead + en.randomElement(using: &r)!)
        case "long words":
            if Int.random(in: 0..<12, using: &r) == 0 {
                let letters = Array("abcdefghijklmnop")
                let count = Int.random(in: 60...300, using: &r)
                out.append(gap + String((0..<count).map { _ in letters.randomElement(using: &r)! }))
            } else {
                out.append(gap + en.randomElement(using: &r)!)
            }
        case "chinese", "japanese":
            let letters = name == "chinese" ? zh : ja
            let count = Int.random(in: 20...200, using: &r)
            out.append(gap + String((0..<count).map { _ in letters.randomElement(using: &r)! }))
        case "thai":
            out.append(gap + String(repeating: th, count: Int.random(in: 1...3, using: &r)))
        default: fatalError(name)
        }
    }
    return out
}
let names = [
    "english", "letters", "arabic", "hebrew", "english then arabic", "arabic then english", "mixed",
    "hindi", "emoji", "scripts", "newlines", "newlines mixed", "wide spaces", "long words",
    "chinese", "japanese", "thai",
]

func say(_ s: String) {
    print("BENCH " + s)
    fflush(stdout)
}

func holdsRTL(_ s: String) -> Bool {
    s.unicodeScalars.contains {
        switch $0.value {
        case 0x590...0x8FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF, 0x10800...0x10FFF, 0x1E800...0x1EFFF:
            true
        default: false
        }
    }
}

func directed(_ s: NSAttributedString, _ width: CGFloat) -> [(at: Int, rtl: Bool)] {
    let storage = NSTextContentStorage()
    let manager = NSTextLayoutManager()
    storage.addTextLayoutManager(manager)
    let container = NSTextContainer(size: CGSize(width: width, height: 0))
    container.lineFragmentPadding = 0
    manager.textContainer = container
    storage.attributedString = s
    var starts: [(at: Int, rtl: Bool)] = []
    manager.enumerateTextLayoutFragments(
        from: storage.documentRange.location, options: [.ensuresLayout]
    ) { f in
        let at = storage.offset(
            from: storage.documentRange.location, to: f.rangeInElement.location)
        let rtl = manager.baseWritingDirection(at: f.rangeInElement.location) == .rightToLeft
        for l in f.textLineFragments { starts.append((at + l.characterRange.location, rtl)) }
        return true
    }
    return starts
}

@MainActor func compare(_ name: String) {
    var bad: [String: Int] = [:]
    var sample: [String: String] = [:]
    var cuts = 0
    func miss(_ k: String, _ s: @autoclosure () -> String) {
        bad[k, default: 0] += 1
        if sample[k] == nil { sample[k] = s() }
    }
    for seed in 0..<12 {
        var r = Rng(s: UInt64(seed) &* 7919 &+ 13)
        let few = ["chinese", "japanese", "thai"].contains(name)
        let span = few ? 3...8 : name == "letters" ? 300...600 : 60...220
        let words = corpus(name, Int.random(in: span, using: &r), &r)
        let width: CGFloat = seed % 4 == 3 ? 333 : 452
        let rtlEnv = seed % 5 == 4
        let starts = directed(attributed(words, [], split: false), width)
        let string = words.joined() as NSString
        for scale in [CGFloat(1), 2] {
            let full = lay(nested(words, 0), width, rtlEnv: rtlEnv, scale: scale)
            if full.lines.count != starts.count {
                miss("line count", "seed \(seed) \(starts.count) vs \(full.lines.count)")
                continue
            }
            for keep in [6, 7, 9] where full.lines.count > keep {
                for marked in [true, false] {
                    let dropped = starts.count - keep
                    let start = starts[dropped]
                    var at = 0
                    var piece: [String] = []
                    for w in words {
                        let end = at + w.utf16.count
                        if end > start.at {
                            let from = max(at, start.at)
                            piece.append(
                                string.substring(with: NSRange(location: from, length: end - from)))
                        }
                        at = end
                    }
                    if marked, holdsRTL(piece.joined()) {
                        piece[0] = (start.rtl ? "\u{200F}" : "\u{200E}") + piece[0]
                    }
                    cuts += 1
                    let cut = lay(
                        balanced(piece[...], 0), width, rtlEnv: rtlEnv, dropped: dropped,
                        scale: scale)
                    let k = "keep\(keep) scale\(Int(scale)) \(marked ? "marked" : "bare")"
                    if cut.lines.count != keep {
                        miss(k + " count", "seed \(seed) \(cut.lines.count)")
                    }
                    if cut.pixels != full.pixels {
                        let off = zip(cut.pixels, full.pixels).map { abs(Int($0) - Int($1)) }
                        miss(
                            k + " pixels",
                            "seed \(seed) env \(rtlEnv) \(off.filter { $0 > 0 }.count) bytes, max \(off.max()!) full \(full.size) \(full.lines.last!.rect) cut \(cut.size) \(cut.lines.last!.rect)"
                        )
                    }
                }
            }
        }
    }
    say("== \(name): \(cuts) cuts")
    for k in bad.keys.sorted() { say("   \(name) MISS \(k): \(bad[k]!) \(sample[k]!)") }
}

@MainActor func times() {
    for n in [90, 1500, 9000] {
        var r = Rng(s: 5)
        let words = corpus("english", n, &r)
        let ways: [(String, () -> Int)] = [
            ("tk2", { tk2(attributed(words, [], split: false), 452).count }),
            ("tk2 split", { tk2(attributed(words, [], split: true), 452).count }),
            ("tk1", { tk1(attributed(words, [], split: true), 452).count }),
            ("ct", { ct(attributed(words, [], split: true), 452).count }),
            ("ct whole", { ct(attributed(words, [], split: false), 452).count }),
        ]
        for (label, f) in ways {
            let times = (0..<5).map { _ in ContinuousClock().measure { _ = f() } / .milliseconds(1)
            }.sorted()
            say("time \(label) \(n) words median \(times[2]) ms worst \(times[4])")
        }
    }
}

MainActor.assumeIsolated {
    if CommandLine.arguments.last == "times" {
        times()
        return
    }
    NSApplication.shared.setActivationPolicy(.prohibited)
    let font = NSFont.systemFont(ofSize: 15)
    say("spacing \(spacing) font \(font.ascender) \(font.descender) \(font.leading)")
    let one = lay(nested(["hello", " there"], 0), 452)
    say("one line \(one.size) \(one.lines)")
    let part = Int(CommandLine.arguments.last ?? "") ?? 0
    for (at, name) in names.enumerated() where at % 3 == part { compare(name) }
}
