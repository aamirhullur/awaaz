import SwiftUI

// ADR 0011 D384
nonisolated struct LinesFollow: Equatable {
    static let slack: CGFloat = 6
    static let least: CGFloat = 1
    static let jitter: CGFloat = 2

    struct Place: Equatable {
        var offset: CGFloat = 0
        var content: CGFloat = 0
        var visible: CGFloat = 0

        var isAtBottom: Bool {
            offset + visible >= content - LinesFollow.slack
        }

        var bottom: CGFloat {
            max(0, content - visible)
        }

        var isFlush: Bool {
            bottom - offset < LinesFollow.least
        }

        func grew(from old: Place) -> Bool {
            (content != old.content || visible != old.visible) && offset >= old.offset
        }
    }

    enum Mover {
        case person
        case list
        case nobody

        init(_ phase: ScrollPhase) {
            switch phase {
            case .tracking, .interacting, .decelerating: self = .person
            case .animating: self = .list
            default: self = .nobody
            }
        }
    }

    enum Marker {
        case live
        case phase
        case scroller
    }

    enum Scroll {
        case stay
        case hold
        case bottom
        case end
    }

    enum Toward {
        case top
        case bottom
    }

    enum Mark: Equatable {
        case liveStarted
        case liveEnded
        case wheelBegan
        case wheel(Toward)
        case scroller(Toward)
    }

    private struct Own: Equatable {
        var from: CGFloat?
        var scrolling = false
        var jumping = false
    }

    private struct Reading: Equatable {
        let wasFollowing: Bool
        let start: CGFloat
        var live = false
        var bottomed = false
    }

    private(set) var isFollowing = true
    var assisted = false
    private var own = Own()
    private var reading: Reading?
    private var toward: Toward?

    func showsLatest(at place: Place) -> Bool {
        !isFollowing && !place.isAtBottom
    }

    // ADR 0011 D384
    mutating func heard(_ mark: Mark, at place: Place) -> Scroll {
        switch mark {
        case .liveStarted:
            return marked(.live, at: place)
        case .liveEnded:
            return liveEnded(at: place)
        case .wheelBegan:
            began()
            return .stay
        case .wheel(let way):
            went(way)
            return way == .top && isFollowing && place.offset >= Self.least ? stop() : .stay
        case .scroller(let way):
            went(way)
            return marked(.scroller, at: place)
        }
    }

    private mutating func stop() -> Scroll {
        own = Own()
        isFollowing = false
        return .hold
    }

    mutating func began() {
        if reading == nil { toward = nil }
    }

    mutating func went(_ way: Toward) {
        toward = way
        if way == .top { reading?.bottomed = false }
    }

    mutating func marked(_ marker: Marker, at place: Place) -> Scroll {
        own = Own()
        if marker == .scroller {
            if reading != nil {
                read(to: place)
            } else {
                isFollowing = toward == .bottom && place.isAtBottom
                toward = nil
            }
            return .hold
        }
        if reading == nil {
            reading = Reading(wasFollowing: isFollowing, start: place.offset)
            read(to: place)
        }
        if marker == .live { reading?.live = true }
        isFollowing = false
        return .stay
    }

    mutating func liveEnded(at place: Place) -> Scroll {
        reading?.live == true ? ended(at: place) : .stay
    }

    mutating func moved(from old: Place, to new: Place, by mover: Mover) -> Scroll {
        if mover == .person, reading == nil {
            _ = marked(.phase, at: old)
        }
        if reading != nil {
            read(to: new)
            return .stay
        }
        if assisted, mover != .list, isFollowing, new.offset < old.offset, new.offset != own.from,
            !new.isAtBottom
        {
            return stop()
        }
        if mover == .list {
            if new.offset != own.from { own.from = nil }
            if own.scrolling, new.offset > old.offset, !new.isAtBottom { return .stay }
            own.scrolling = false
            if !isFollowing { return .stay }
        }
        if new.offset == own.from, old.offset != own.from { return .stay }
        if own.jumping {
            own.jumping = !new.isAtBottom
            let stopped = new.offset == old.offset && new.offset != own.from
            return own.jumping && new.grew(from: old) && stopped ? .end : .stay
        }
        guard isFollowing else {
            let held =
                !own.scrolling && new.offset != old.offset && !new.isAtBottom
                && !new.grew(from: old)
            return held ? .hold : .stay
        }
        let isShort =
            new.grew(from: old) || !new.isAtBottom || (new.offset < old.offset && !new.isFlush)
        return isShort ? catchUp(at: new) : .stay
    }

    mutating func settled(at place: Place) -> Scroll {
        if let reading { return reading.live ? .stay : ended(at: place) }
        own = Own()
        return isFollowing ? catchUp(at: place) : .hold
    }

    mutating func jump(at place: Place) -> Scroll {
        toward = nil
        reading = nil
        isFollowing = true
        own = Own(from: place.offset, scrolling: !place.isFlush, jumping: !place.isFlush)
        return own.jumping ? .end : .stay
    }

    private mutating func read(to place: Place) {
        if toward == .bottom, place.isAtBottom { reading?.bottomed = true }
    }

    private mutating func ended(at place: Place) -> Scroll {
        read(to: place)
        guard let ending = reading else { return .stay }
        if let toward {
            isFollowing = toward == .bottom && (ending.bottomed || place.isAtBottom)
        } else {
            isFollowing =
                ending.wasFollowing
                && (place.isAtBottom || ending.start - place.offset < Self.jitter)
        }
        reading = nil
        toward = nil
        return isFollowing ? catchUp(at: place) : .hold
    }

    private mutating func catchUp(at place: Place) -> Scroll {
        guard !place.isFlush else { return .stay }
        own = Own(from: place.offset, scrolling: true)
        return .bottom
    }
}

nonisolated extension LinesFollow.Place {
    init(_ geometry: ScrollGeometry) {
        self.init(
            offset: geometry.contentOffset.y,
            content: geometry.contentSize.height + geometry.contentInsets.bottom,
            visible: geometry.containerSize.height)
    }
}
