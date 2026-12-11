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

    private(set) var isFollowing = true
    var assisted = false
    private var asked = Scroll.stay
    private var from: CGFloat?
    private var scrolling = false
    private var reading = false
    private var live = false
    private var toward: Toward?
    private var bottomed = false
    private var wasFollowing = true
    private var start: CGFloat = 0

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
            return wheeled(way, at: place)
        case .scroller(let way):
            went(way)
            return marked(.scroller, at: place)
        }
    }

    private mutating func wheeled(_ way: Toward, at place: Place) -> Scroll {
        guard way == .top, isFollowing, !reading, place.offset >= Self.least else { return .stay }
        asked = .stay
        from = nil
        scrolling = false
        isFollowing = false
        return .hold
    }

    mutating func began() {
        if !reading {
            toward = nil
        }
    }

    mutating func went(_ way: Toward) {
        toward = way
        if way == .top {
            bottomed = false
        }
    }

    mutating func marked(_ marker: Marker, at place: Place) -> Scroll {
        asked = .stay
        from = nil
        scrolling = false
        if marker == .scroller {
            if reading {
                read(to: place)
            } else {
                isFollowing = toward == .bottom && place.isAtBottom
                toward = nil
            }
            return .hold
        }
        if !reading {
            reading = true
            wasFollowing = isFollowing
            start = place.offset
            bottomed = false
            read(to: place)
        }
        live = live || marker == .live
        isFollowing = false
        return .stay
    }

    mutating func liveEnded(at place: Place) -> Scroll {
        guard live else { return .stay }
        read(to: place)
        return ended(at: place)
    }

    mutating func moved(from old: Place, to new: Place, by mover: Mover) -> Scroll {
        if mover == .person, !reading {
            _ = marked(.phase, at: old)
        }
        if reading {
            read(to: new)
            return .stay
        }
        if assisted, mover != .list, isFollowing, new.offset < old.offset, new.offset != from,
            !new.isAtBottom
        {
            asked = .stay
            from = nil
            scrolling = false
            isFollowing = false
            return .hold
        }
        if mover == .list {
            if new.offset != from {
                from = nil
            }
            if scrolling {
                if new.offset > old.offset, !new.isAtBottom {
                    return .stay
                }
                scrolling = false
            }
            if !isFollowing {
                return .stay
            }
        }
        if let from, new.offset == from, old.offset != from {
            return .stay
        }
        if asked == .end {
            if new.isAtBottom {
                asked = .stay
                return .stay
            }
            let stopped = new.offset == old.offset && new.offset != from
            return new.grew(from: old) && stopped ? .end : .stay
        }
        guard isFollowing else {
            let held =
                !scrolling && new.offset != old.offset && !new.isAtBottom && !new.grew(from: old)
            return held ? .hold : .stay
        }
        if new.grew(from: old) || !new.isAtBottom || (new.offset < old.offset && !new.isFlush) {
            return catchUp(at: new)
        }
        asked = .stay
        return .stay
    }

    mutating func settled(at place: Place) -> Scroll {
        if live { return .stay }
        if reading {
            read(to: place)
            return ended(at: place)
        }
        asked = .stay
        from = nil
        scrolling = false
        return isFollowing ? catchUp(at: place) : .hold
    }

    mutating func jump(at place: Place) -> Scroll {
        toward = nil
        bottomed = false
        reading = false
        live = false
        isFollowing = true
        from = place.offset
        asked = place.isFlush ? .stay : .end
        scrolling = asked == .end
        return asked
    }

    private mutating func read(to place: Place) {
        if toward == .bottom, place.isAtBottom {
            bottomed = true
        }
    }

    private mutating func ended(at place: Place) -> Scroll {
        reading = false
        live = false
        if let toward {
            isFollowing = toward == .bottom && (bottomed || place.isAtBottom)
        } else {
            isFollowing = wasFollowing && (place.isAtBottom || start - place.offset < Self.jitter)
        }
        toward = nil
        return isFollowing ? catchUp(at: place) : .hold
    }

    private mutating func catchUp(at place: Place) -> Scroll {
        guard isFollowing, !place.isFlush else { return .stay }
        asked = .bottom
        from = place.offset
        scrolling = true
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
