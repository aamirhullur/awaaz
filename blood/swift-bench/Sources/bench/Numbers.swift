@testable import AwaazParakeet
import Foundation

@testable import AwaazSpeakers

/// The call of blood/speakers/synthetic.blood, each row scaled to length one.
func linkage(windows: Int, runs: Int) throws {
    var dice = Dice(state: 7)
    let centers = (0..<6 * 256).map { _ in dice.signed() }
    var rows: [Double] = []
    rows.reserveCapacity(windows * 2 * 256)
    for _ in 0..<windows {
        let first = Int(dice.next() % 6)
        let second = (first + 1 + Int(dice.next() % 5)) % 6
        for voice in [first, second] {
            let row = (0..<256).map { Double(Float(centers[voice * 256 + $0] + 0.65 * dice.signed())) }
            var sum = 0.0
            for x in row { sum += x * x }
            let scale = 1 / sum.squareRoot()
            rows.append(contentsOf: row.map { $0 * scale })
        }
    }
    var times: [Double] = []
    var check: UInt64 = 0
    for _ in 0..<runs {
        times.append(
            try milliseconds {
                let out = try CentroidLinkage.linkage(rows, count: windows * 2, dimension: 256)!
                check = out[out.count - 2].bitPattern
            })
    }
    report("linkage", times, check: "\(check)")
}

func speechlike(_ count: Int) -> [Float] {
    var seed: UInt32 = 7
    return (0..<count).map { i in
        seed = seed &* 1_664_525 &+ 1_013_904_223
        let noise = Double(seed) / 4_294_967_295 * 2 - 1
        let t = Double(i) / 16_000
        let tone =
            0.2 * sin(2 * Double.pi * 220 * t) + 0.1 * sin(2 * Double.pi * (300 + 400 * t) * t)
        return Float(tone + 0.01 * noise)
    }
}

func mel(runs: Int) throws {
    let audio = speechlike(960_000)
    let mel = AudioMelSpectrogram()
    var times: [Double] = []
    var sum = 0.0
    for _ in 0..<runs {
        times.append(
            milliseconds {
                let out = mel.computeFlatTransposed(
                    audio: audio, lastAudioSample: 0, paddingMode: .center, expectedFrameCount: nil)
                sum = 0
                for x in out.mel { sum += Double(x) }
            })
    }
    report("mel of 60 s", times, check: "\(sum)")
}
