import Testing

@testable import AwaazMeetings

@Suite struct PieceQueueTests {
    static func piece(
        _ track: Track, at start: Double, lasting duration: Double = 2
    ) -> PieceQueue.Piece {
        PieceQueue.Piece(
            track: track, start: start, samples: [Float](repeating: 0.1, count: 4),
            duration: duration, level: 0.1)
    }

    @Test func piecesFromBothTracksComeOutInTheOrderTheyStarted() {
        var queue = PieceQueue()
        for piece in [
            Self.piece(.you, at: 5), Self.piece(.call, at: 3), Self.piece(.call, at: 9),
            Self.piece(.you, at: 1), Self.piece(.call, at: 5),
        ] {
            #expect(queue.add(piece).isEmpty)
        }
        var heard: [(Track, Double)] = []
        while let next = queue.next() {
            heard.append((next.track, next.start))
        }
        #expect(heard.map(\.1) == [1, 3, 5, 5, 9])
        #expect(heard.map(\.0) == [.you, .call, .you, .call, .call])
        #expect(queue.isEmpty)
        #expect(queue.seconds == 0)
    }

    @Test func pastFiveMinutesTheOldestPiecesAreDropped() {
        var queue = PieceQueue()
        var dropped: [PieceQueue.Piece] = []
        for index in 0..<35 {
            dropped += queue.add(Self.piece(.call, at: Double(index) * 10, lasting: 10))
        }
        #expect(queue.seconds == PieceQueue.limit)
        #expect(dropped.map(\.start) == [0, 10, 20, 30, 40])
        #expect(queue.pieces.first?.start == 50)
        #expect(queue.pieces.last?.start == 340)
    }

    @Test func removingEveryPieceLeavesTheQueueEmpty() {
        var queue = PieceQueue()
        _ = queue.add(Self.piece(.you, at: 1))
        _ = queue.add(Self.piece(.call, at: 7))
        _ = queue.add(Self.piece(.call, at: 4))
        #expect(queue.removeAll().map(\.start) == [1, 4, 7])
        #expect(queue.isEmpty)
        #expect(queue.seconds == 0)
    }
}
