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

    private enum Asked {
        case nothing
        case catchUp
        case jump
    }

    private(set) var isFollowing = true
    private var asked = Asked.nothing

    mutating func moved(from old: Place, to new: Place, by mover: Mover) -> Bool {
        if new.rose(from: old), !new.isAtBottom {
            isFollowing = false
            asked = .nothing
            return false
        }
        switch mover {
        case .person:
            asked = .nothing
            isFollowing = new.isAtBottom || isFollowing && new.offset >= old.offset
            return false
        case .list:
            return false
        case .nobody:
            if asked == .jump {
                if new.isAtBottom { asked = .nothing }
                return false
            }
            if new.grew(from: old), old.isAtBottom || asked == .catchUp {
                return catchUp(at: new)
            }
            if new.isAtBottom {
                asked = .nothing
                isFollowing = true
            } else if asked == .nothing {
                isFollowing = false
            }
            return false
        }
    }

    mutating func settled(at place: Place) -> Bool {
        asked = .nothing
        return catchUp(at: place)
    }

    mutating func jump() {
        isFollowing = true
        asked = .jump
    }

    private mutating func catchUp(at place: Place) -> Bool {
        guard isFollowing, !place.isFlush else { return false }
        asked = .catchUp
        return true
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
