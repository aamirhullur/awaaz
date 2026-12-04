import AwaazTestSupport
import Darwin
import Foundation
import Testing

@testable import AwaazSpeakers

// ADR 0016 D19
@Suite(
    .serialized,
    .enabled(
        if: Fixture.models != nil && CallRecording.folder != nil,
        "set AWAAZ_SPEAKER_MODELS to the speaker models and AWAAZ_CALL_AUDIO to a call's audio"))
struct RealCallTests {
    private static func footprint() -> (now: UInt64, peak: UInt64) {
        var info = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        return result == 0 ? (info.ri_phys_footprint, info.ri_lifetime_max_phys_footprint) : (0, 0)
    }

    @Test func anHourOfARealCallSortsInSecondsAfterItEnds() async throws {
        let call = try CallRecording.samples(in: try #require(CallRecording.folder))
        let rate = WindowFeed.sampleRate
        let hour = 3600 * rate
        let pass = SpeakerPass(models: try #require(Fixture.models))
        let before = Self.footprint()
        let clock = ContinuousClock()
        var at = 0
        var turn = 0
        var work = Duration.zero
        var longest = Duration.zero
        while at < hour {
            let count = min(
                hour - at,
                Int(SpeakerPassTests.pieces[turn % SpeakerPassTests.pieces.count] * 16_000))
            let samples = (at..<(at + count)).map { call[$0 % call.count] }
            let began = clock.now
            try await pass.add(samples, at: Double(at) / Double(rate))
            let took = clock.now - began
            work += took
            longest = max(longest, took)
            at += count
            turn += 1
        }
        let began = clock.now
        let sorting = try await pass.finish()
        let finish = clock.now - began
        let after = Self.footprint()
        print(
            """
            speakers: an hour of a real call in \(turn) pieces, \(sorting.speakers) voices, \
            work \(work) (longest piece \(longest)), finish \(finish), footprint \
            \(before.now / 1_000_000) MB before, peak \(after.peak / 1_000_000) MB, \
            \((after.peak - min(after.peak, before.now)) / 1_000_000) MB over the start, \
            held \(String(format: "%.2f", pass.mostHeldSeconds)) s
            """)
        #expect(sorting.speakers >= 4)
        #expect(pass.mostHeldSeconds <= 20)
        #expect(finish < .seconds(5))
        #expect(after.peak < 400_000_000)
    }
}
