import SwiftUI

// ADR 0011 D384
nonisolated struct LinesFollow: Equatable {
    static let slack: CGFloat = 6
    static let least: CGFloat = 1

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

        func rose(from old: Place) -> Bool {
            offset < old.offset && bottom - offset > old.bottom - old.offset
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

    enum Scroll {
        case stay
        case hold
        case bottom
        case end
    }

    private(set) var isFollowing = true
    private var asked = Scroll.stay
    private var from: CGFloat?
    private var scrolling = false
    private var shrunk: CGFloat = 0

    static func == (lhs: LinesFollow, rhs: LinesFollow) -> Bool {
        lhs.isFollowing == rhs.isFollowing && lhs.asked == rhs.asked && lhs.from == rhs.from
            && lhs.scrolling == rhs.scrolling
    }

    mutating func moved(from old: Place, to new: Place, by mover: Mover) -> Scroll {
        let shifted = measured(from: old, to: new, by: mover)
        if mover == .nobody, let from, new.offset == from, old.offset != from {
            return .stay
        }
        let held =
            mover == .nobody && !scrolling && new.offset != old.offset && !new.isAtBottom
            && !new.grew(from: old)
        if !shifted, new.rose(from: old), !new.isAtBottom {
            isFollowing = false
            asked = .stay
            from = nil
            return held ? .hold : .stay
        }
        switch mover {
        case .person:
            asked = .stay
            from = nil
            scrolling = false
            isFollowing = new.isAtBottom || isFollowing && new.offset >= old.offset
            return .stay
        case .list:
            from = nil
            return .stay
        case .nobody:
            if asked == .end {
                if new.isAtBottom {
                    asked = .stay
                    return .stay
                }
                let stopped = new.offset == old.offset && new.offset != from
                return new.grew(from: old) && stopped ? .end : .stay
            }
            if new.grew(from: old), old.isAtBottom || asked == .bottom {
                return catchUp(at: new)
            }
            if asked == .bottom, !new.isAtBottom {
                return catchUp(at: new)
            }
            if new.isAtBottom {
                asked = .stay
                isFollowing = true
            } else if asked == .stay {
                isFollowing = false
            }
            return held ? .hold : .stay
        }
    }

    private mutating func measured(from old: Place, to new: Place, by mover: Mover) -> Bool {
        guard mover != .person, scrolling else {
            shrunk = 0
            return false
        }
        if new.offset == old.offset, new.content < old.content {
            shrunk += old.content - new.content
            return false
        }
        let drop = old.offset - new.offset
        guard new.content == old.content, drop > 0, drop < shrunk + LinesFollow.least else {
            shrunk = 0
            return false
        }
        shrunk = max(0, shrunk - drop)
        return true
    }

    mutating func settled(at place: Place) -> Scroll {
        shrunk = 0
        asked = .stay
        from = nil
        scrolling = false
        if place.isAtBottom { isFollowing = true }
        return isFollowing ? catchUp(at: place) : .hold
    }

    mutating func jump(at place: Place) -> Scroll {
        isFollowing = true
        from = place.offset
        asked = place.isFlush ? .stay : .end
        scrolling = asked == .end
        return asked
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
