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

    @Test func aPieceTakenBackComesOutNext() throws {
        var queue = PieceQueue()
        _ = queue.add(Self.piece(.call, at: 2))
        _ = queue.add(Self.piece(.you, at: 4))
        let next = queue.next()
        let taken = try #require(next)
        _ = queue.add(Self.piece(.call, at: 6))
        queue.putBack(taken)
        #expect(queue.next()?.start == 2)
        #expect(queue.next()?.start == 4)
        #expect(queue.seconds == 2)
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

    @Test func theOldestWaitingPieceOfATrack() {
        var queue = PieceQueue()
        #expect(queue.oldestStart(of: .call) == nil)
        _ = queue.add(Self.piece(.you, at: 1))
        _ = queue.add(Self.piece(.call, at: 7))
        _ = queue.add(Self.piece(.call, at: 4))
        #expect(queue.oldestStart(of: .call) == 4)
        #expect(queue.oldestStart(of: .you) == 1)
        #expect(queue.removeAll().count == 3)
        #expect(queue.isEmpty)
    }
}
