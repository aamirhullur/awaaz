import CoreGraphics
import Foundation

// Command line for Sheet (Tests/AwaazUITests/Harness/Sheet.swift), compiled with it by
// script/snapshot-review.sh and script/motion-strip.sh.
//   sheet review <out.png> <title> <after.png> [<before.png>]
//   sheet strip <out.png> <title> <scale> <frame.png> <label> [<frame.png> <label> ...]

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("sheet: \(message)\n".utf8))
    exit(1)
}

func image(_ path: String) -> CGImage {
    guard let image = Sheet.load(URL(filePath: path)) else { fail("cannot read \(path)") }
    return image
}

let arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.count >= 3 else { fail("usage: sheet review|strip <out.png> <title> ...") }
let out = URL(filePath: arguments[1])
let title = arguments[2]
let rest = Array(arguments.dropFirst(3))

let sheet: CGImage?
switch arguments[0] {
case "review":
    guard rest.count == 1 || rest.count == 2 else {
        fail("review takes <after.png> [<before.png>]")
    }
    sheet = Sheet.review(
        title: title, before: rest.count == 2 ? image(rest[1]) : nil, after: image(rest[0]))
case "strip":
    guard rest.count >= 3, rest.count % 2 == 1, let scale = Int(rest[0]) else {
        fail("strip takes <scale> and pairs of <frame.png> <label>")
    }
    let pairs = stride(from: 1, to: rest.count, by: 2).map {
        (label: rest[$0 + 1], image: image(rest[$0]))
    }
    sheet = Sheet.strip(title: title, frames: pairs, scale: scale)
default:
    fail("unknown command \(arguments[0])")
}
guard let sheet else { fail("could not compose \(out.path)") }
do {
    try Sheet.write(sheet, to: out)
} catch {
    fail("could not write \(out.path): \(error)")
}
