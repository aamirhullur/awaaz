import Testing

@testable import AwaazInsert

@Suite struct WatchedRegionTests {
    func edit(
        _ location: Int, removing removed: Int = 0, inserting inserted: Int = 0
    ) -> FieldEdit {
        FieldEdit(location: location, removed: removed, inserted: inserted)
    }

    @Test func editsBeforeShiftIt() {
        var region = WatchedRegion(range: 10..<20)
        #expect(region.apply(edit(0, inserting: 3)) == .outside(shift: 3))
        #expect(region.range == 13..<23)
        #expect(region.apply(edit(5, removing: 8)) == .outside(shift: -8))
        #expect(region.range == 5..<15)
        #expect(!region.isEdited)
    }

    @Test func typingRightAgainstEitherEdgeIsOutside() {
        var region = WatchedRegion(range: 10..<20)
        #expect(region.apply(edit(20, inserting: 1)) == .outside(shift: 0))
        #expect(region.apply(edit(10, inserting: 1)) == .outside(shift: 1))
        #expect(region.range == 11..<21)
        #expect(region.apply(edit(21, removing: 2)) == .outside(shift: 0))
    }

    @Test func editsInsideCount() {
        var region = WatchedRegion(range: 10..<20)
        #expect(region.apply(edit(12, removing: 4, inserting: 5)) == .inside)
        #expect(region.range == 10..<21)
        #expect(region.isEdited)
        #expect(region.apply(edit(15, inserting: 2)) == .inside)
        #expect(region.range == 10..<23)
    }

    @Test func editsAcrossAnEdgeLoseTheRegion() {
        var region = WatchedRegion(range: 10..<20)
        #expect(region.apply(edit(8, removing: 4)) == .straddles)
        #expect(region.apply(edit(18, removing: 4, inserting: 1)) == .straddles)
        #expect(region.apply(edit(5, removing: 20)) == .straddles)
    }

    @Test func deletingTheLastWordThenTypingKeepsTheTypingInside() {
        // "talk to Edne" at 0..<12: Edne backspaced from the end, Aedne typed.
        var region = WatchedRegion(range: 0..<12)
        for location in (8..<12).reversed() {
            #expect(region.apply(edit(location, removing: 1)) == .inside)
        }
        #expect(region.range == 0..<8)
        #expect(region.isOpenAtEnd)
        for offset in 0..<5 {
            #expect(region.apply(edit(8 + offset, inserting: 1)) == .inside)
        }
        #expect(region.range == 0..<13)
    }

    @Test func awaazsOwnPasteAgainstAnOpenEdgeIsOutside() {
        var region = WatchedRegion(range: 0..<12)
        #expect(region.apply(edit(8, removing: 4)) == .inside)
        #expect(region.isOpenAtEnd)
        #expect(region.apply(edit(8, inserting: 6), own: true) == .outside(shift: 0))
        #expect(region.range == 0..<8)
        #expect(!region.isOpenAtEnd)
    }

    @Test func aReplacementReachingTheEndKeepsTheTypingThatFollowsInside() {
        // The last word selected and typed over: its first letter replaces it, the rest follow.
        var region = WatchedRegion(range: 0..<12)
        #expect(region.apply(edit(8, removing: 4, inserting: 1)) == .inside)
        #expect(region.apply(edit(9, inserting: 1)) == .inside)
        #expect(region.range == 0..<10)
    }

    @Test func anEditElsewhereClosesTheEnd() {
        var region = WatchedRegion(range: 0..<12)
        _ = region.apply(edit(11, removing: 1))
        #expect(region.isOpenAtEnd)
        _ = region.apply(edit(30, inserting: 1))
        #expect(region.apply(edit(11, inserting: 1)) == .outside(shift: 0))
    }

    @Test func deletingTheFirstWordThenTypingAtTheStartIsInside() {
        var region = WatchedRegion(range: 5..<15)
        #expect(region.apply(edit(5, removing: 3)) == .inside)
        #expect(region.isOpenAtStart)
        #expect(region.apply(edit(5, inserting: 1)) == .inside)
        #expect(region.range == 5..<13)
    }

    @Test func aRegionEmptiedOneKeyAtATimeTakesTheRetyping() {
        var region = WatchedRegion(range: 4..<6)
        #expect(region.apply(edit(5, removing: 1)) == .inside)
        #expect(region.apply(edit(4, removing: 1)) == .inside)
        #expect(region.range == 4..<4)
        #expect(region.apply(edit(4, inserting: 1)) == .inside)
        #expect(region.apply(edit(5, inserting: 1)) == .inside)
        #expect(region.range == 4..<6)
    }

    @Test func theWholeUneditedRegionGoingAtOnceIsTheAppsUndo() {
        var removed = WatchedRegion(range: 4..<10)
        #expect(removed.apply(edit(4, removing: 6)) == .replacedWhole)
        var restored = WatchedRegion(range: 4..<10)
        #expect(restored.apply(edit(4, removing: 6, inserting: 3)) == .replacedWhole)
        var edited = WatchedRegion(range: 4..<10)
        _ = edited.apply(edit(6, removing: 1, inserting: 1))
        #expect(edited.apply(edit(4, removing: 6)) == .inside)
    }
}

@Suite struct FieldWindowTests {
    let window = FieldWindow(start: 10, units: Array("hello world".utf16), fieldCount: 40)

    func change(_ field: String) -> FieldWindow.Change {
        let units = Array(field.utf16)
        let span = window.span(forCount: units.count)
        return window.change(
            toCount: units.count, read: Array(units[span]), at: span.lowerBound)
    }

    let before = String(repeating: "a", count: 10)
    let after = String(repeating: "z", count: 19)

    @Test func anUntouchedWindowIsUnchanged() {
        #expect(change(before + "hello world" + after) == .unchanged)
        #expect(change(before + "hello world" + after + "more") == .unchanged)
    }

    @Test func anEditBeforeShiftsIt() {
        #expect(change("bb" + before + "hello world" + after) == .shifted(by: 2))
        #expect(change("aaa" + "hello world" + after) == .shifted(by: -7))
    }

    @Test func anEditInsideIsPlaced() {
        #expect(
            change(before + "hello brave world" + after)
                == .edit(locations: 15...16, removed: 0, inserted: 6))
        #expect(
            change(before + "jello world" + after)
                == .edit(locations: 10...10, removed: 1, inserted: 1))
    }

    @Test func repeatedLettersLeaveTheLocationOpen() {
        #expect(
            change(before + "helllo world" + after)
                == .edit(locations: 12...14, removed: 0, inserted: 1))
    }

    @Test func twoEditsBecomeOneCoveringBoth() {
        #expect(
            change("b" + before + "hello worlds" + after)
                == .edit(locations: 10...10, removed: 11, inserted: 13))
    }

    @Test func aDeletionLongerThanTheWindowIsUnresolved() {
        #expect(change(String(before.prefix(5)) + after) == .unresolved)
    }

    @Test func aWindowAtTheFieldsEndSeesAppendedText() {
        let atEnd = FieldWindow(start: 0, units: Array("free".utf16), fieldCount: 4)
        let units = Array("freee".utf16)
        let span = atEnd.span(forCount: 5)
        #expect(
            atEnd.change(toCount: 5, read: Array(units[span]), at: span.lowerBound)
                == .edit(locations: 2...4, removed: 0, inserted: 1))
    }
}
