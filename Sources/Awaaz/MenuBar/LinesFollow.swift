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

    private(set) var isFollowing = true
    private var isCatchingUp = false

    mutating func moved(from old: Place, to new: Place, by mover: Mover) -> Bool {
        switch mover {
        case .person:
            isCatchingUp = false
            isFollowing = new.isAtBottom || isFollowing && new.offset >= old.offset
            return false
        case .list:
            return false
        case .nobody:
            if new.grew(from: old), old.isAtBottom || isCatchingUp {
                return catchUp(at: new)
            }
            if new.isAtBottom {
                isCatchingUp = false
                isFollowing = true
            } else if !isCatchingUp {
                isFollowing = false
            }
            return false
        }
    }

    mutating func settled(at place: Place) -> Bool {
        if place.isAtBottom { isCatchingUp = false }
        return catchUp(at: place)
    }

    mutating func jump() {
        isFollowing = true
        isCatchingUp = true
    }

    private mutating func catchUp(at place: Place) -> Bool {
        guard isFollowing, !place.isFlush else { return false }
        isCatchingUp = true
        return true
    }
}

nonisolated extension LinesFollow.Place {
    init(_ geometry: ScrollGeometry) {
        self.init(
            offset: geometry.contentOffset.y, content: geometry.contentSize.height,
            visible: geometry.containerSize.height)
    }
}
