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

@MainActor func lay(_ text: Text, _ width: CGFloat, rtlEnv: Bool = false) -> Out {
    let box = Box()
    var size = CGSize.zero
    let view = text.font(.system(size: 15, weight: .regular)).lineSpacing(spacing)
        .foregroundStyle(Color.white)
        .textRenderer(Capture(box: box))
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
    "من فضلك انقل اجتماع الحديقة إلى يوم الجمعة وأخبر الفريق أن المسودة تحتاج مراجعة أخرى، قبل الغداء 25"
    .split(separator: " ").map(String.init)
let he = "בבקשה להעביר את פגישת הגן ליום שישי ולספר לכולם שהטיוטה צריכה עוד בדיקה.".split(
    separator: " "
).map(String.init)
let hi = "कृपया बगीचे की बैठक शुक्रवार को ले जाएँ और सबको बताएँ कि मसौदे को एक और समीक्षा चाहिए।".split(separator: " ").map(
    String.init)
let zh = Array("请把花园会议改到星期五,告诉大家我们的草稿在午饭前还需要再仔细检查一遍。我们也可以在窗边画一个小水壶")
let ja = Array("庭の会議を金曜日に移してください。みんなに原稿は昼食の前にもう一度見直しが必要だと伝えてください、カーテンも")
let th = "กรุณาย้ายการประชุมสวนไปวันศุกร์และบอกทุกคนว่าร่างของเราต้องตรวจทานอีกครั้งก่อนอาหารกลางวัน"
let em = ["🎉", "👩‍👩‍👧", "🇮🇳", "ok", "👍🏽", "fine", "now"]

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

@MainActor func compare(_ name: String) {
    var bad: [String: Int] = [:]
    var sample: [String: String] = [:]
    var total = 0
    var cuts = 0
    func miss(_ k: String, _ s: @autoclosure () -> String) {
        bad[k, default: 0] += 1
        if sample[k] == nil { sample[k] = s() }
    }
    for seed in 0..<16 {
        var r = Rng(s: UInt64(seed) &* 7919 &+ 13)
        let few = ["chinese", "japanese", "thai"].contains(name)
        let span = few ? 3...8 : name == "letters" ? 300...600 : 60...220
        let words = corpus(name, Int.random(in: span, using: &r), &r)
        let width: CGFloat = seed % 4 == 3 ? 333 : 452
        let rtl = seed % 5 == 4
        let full = lay(nested(words, 0), width, rtlEnv: rtl)
        total += 1
        let bal = lay(balanced(words[...], 0), width, rtlEnv: rtl)
        if bal.lines != full.lines { miss("balanced lines", "") }
        if bal.pixels != full.pixels { miss("balanced pixels", "") }
        let starts = full.lines.map(\.char)
        var offsets: [Int] = []
        var at = 0
        for w in words {
            offsets.append(at)
            at += w.utf16.count
        }
        let split = attributed(words, [], split: true)
        let found: [(String, [Int])] = [
            ("tk2", tk2(attributed(words, [], split: false), width)),
            ("tk2 split", tk2(split, width)),
            ("tk2 pushOut", tk2(attributed(words, .pushOut, split: true), width)),
            ("tk2 standard", tk2(attributed(words, .standard, split: true), width)),
            ("tk1", tk1(split, width)),
            ("ct", ct(split, width)),
            ("ctframe", ctFrame(split, width)),
        ]
        for (label, s) in found where s != starts {
            let d = zip(s, starts).enumerated().first { $0.element.0 != $0.element.1 }
            miss(
                label,
                "seed \(seed) lines \(s.count) vs \(starts.count) first diff \(String(describing: d))"
            )
        }
        let string = words.joined() as NSString
        for keep in [6, 8, 11] where full.lines.count > keep + 1 {
            let line = full.lines[full.lines.count - keep]
            guard line.char < string.length else {
                miss("odd char", "\(line)")
                continue
            }
            let word = offsets.lastIndex { $0 <= line.char }!
            let end = offsets[word] + words[word].utf16.count
            var piece =
                [string.substring(with: NSRange(location: line.char, length: end - line.char))]
                + words[(word + 1)...]
            if piece[0].allSatisfy(\.isWhitespace) {
                miss("empty first", "")
                piece.removeFirst()
            }
            cuts += 1
            let cut = lay(balanced(piece[...], word), width, rtlEnv: rtl)
            let a = full.lines.suffix(5).map(\.word)
            let b = cut.lines.suffix(5).map(\.word)
            if cut.lines.count != keep {
                miss("cut\(keep) count", "seed \(seed) \(cut.lines.count)")
            }
            if a != b { miss("cut\(keep) words", "seed \(seed) \(a) \(b)") }
            func low(_ out: Out) -> [CGRect] {
                out.lines.suffix(5).map {
                    CGRect(
                        x: $0.rect.minX, y: $0.rect.minY - out.size.height, width: $0.rect.width,
                        height: $0.rect.height)
                }
            }
            let ra = low(full)
            let rb = low(cut)
            let far =
                zip(ra, rb).map {
                    max(
                        abs($0.minX - $1.minX),
                        max(abs($0.minY - $1.minY), abs($0.width - $1.width)))
                }.max() ?? 0
            if far > 0.001 {
                miss(
                    "cut\(keep) rects",
                    "seed \(seed) rtl \(rtl) far \(far) full \(ra[0]) \(full.size) cut \(rb[0]) \(cut.size)"
                )
            }
            if cut.pixels != full.pixels {
                let differing = zip(cut.pixels, full.pixels).map { abs(Int($0) - Int($1)) }
                miss(
                    "cut\(keep) pixels",
                    "seed \(seed) \(differing.filter { $0 > 0 }.count) bytes, max \(differing.max()!)"
                )
            }
        }
    }
    say("== \(name): \(total) texts, \(cuts) cuts")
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
    NSApplication.shared.setActivationPolicy(.prohibited)
    let font = NSFont.systemFont(ofSize: 15)
    say("spacing \(spacing) font \(font.ascender) \(font.descender) \(font.leading)")
    let one = lay(nested(["hello", " there"], 0), 452)
    say("one line \(one.size) \(one.lines)")
    for name in names { compare(name) }
    times()
}
