import Foundation

/// What a meeting knows from its calendar event: its title and the names that may be said in it; it lives in memory only, for that meeting.
public struct MeetingEventContext: Sendable, Equatable {
    public let title: String?
    /// The invited people's names, the person's own included.
    public let people: [String]
    /// The companies in the title, as the invitees' work addresses or its capitalized names give them.
    public let companies: [String]
    // ADR 0017 D55
    /// The one person invited besides the person, when the event invites exactly one other person and links a call the recorded app can be; nil otherwise.
    public let invited: String?
    // ADR 0017 D57
    /// The people the call's voices can be named from.
    public let invites: InviteList

    /// Creates a context.
    public init(
        title: String?, people: [String], companies: [String], invited: String? = nil,
        invites: InviteList = InviteList()
    ) {
        self.title = title
        self.people = people
        self.companies = companies
        self.invited = invited
        self.invites = invites
    }

    /// Reads a context from `event`, recorded in the call app `callApp`, a browser when `isBrowser` says so.
    public init(_ event: CalendarEvent, callApp: String? = nil, isBrowser: Bool = false) {
        let title = Self.oneLine(event.title)
        let people = Self.unique(event.people.compactMap(Self.name(of:)))
        let fromMail = Self.unique(
            event.people.compactMap { $0.email.flatMap { Self.company(at: $0, title: title) } })
        let taken = Set((people + fromMail).map { $0.lowercased() })
            .union(people.flatMap { $0.lowercased().split(separator: " ").map(String.init) })
        let fromTitle = Self.names(in: title).filter { !taken.contains($0.lowercased()) }
        self.init(
            title: title.isEmpty ? nil : title, people: people,
            companies: Self.unique(fromMail + fromTitle),
            invited: Self.invited(in: event, callApp: callApp, isBrowser: isBrowser),
            invites: InviteList(event))
    }

    // ADR 0017 D55
    static func invited(in event: CalendarEvent, callApp: String?, isBrowser: Bool) -> String? {
        guard let callApp,
            event.services.contains(where: { $0.runs(in: callApp, isBrowser: isBrowser) })
        else { return nil }
        return invited(in: event)
    }

    // ADR 0017 D55
    // ADR 0017 D61
    /// The one person `event` invites besides the person, whose name its call takes in an app its link opens in; nil when it links no call or invites no one else or several.
    public static func invited(in event: CalendarEvent) -> String? {
        guard !event.services.isEmpty else { return nil }
        let invitees = event.guests.filter { $0.response != .declined }
        guard invitees.allSatisfy({ $0.kind == .person }) else { return nil }
        var seen = Set<String>()
        let others = invitees.filter { attendee in
            let email = attendee.email?.lowercased()
            guard let key = email ?? name(of: attendee)?.lowercased() else { return true }
            return seen.insert(key).inserted
        }
        guard others.count == 1 else { return nil }
        return name(of: others[0])
    }

    // ADR 0017 D61
    /// Who an event invites besides the person, without those who declined.
    public struct Others: Sendable, Equatable {
        public let names: [String]
        /// How many more are invited: groups, and people whose name neither the calendar nor their address gives.
        public let unnamed: Int
    }

    // ADR 0017 D61
    /// Reads who `event` invites besides the person, each address counted once.
    public static func others(in event: CalendarEvent) -> Others {
        let coming = event.guests.filter { $0.response != .declined }
        let named = coming.filter { $0.kind != .group && name(of: $0) != nil }
        var counted = Set(named.compactMap { $0.email?.lowercased() })
        let unnamed = coming.filter { guest in
            guard guest.kind == .group || name(of: guest) == nil else { return false }
            return guest.email.map { counted.insert($0.lowercased()).inserted } ?? true
        }
        return Others(names: unique(named.compactMap(name(of:))), unnamed: unnamed.count)
    }

    /// Every name the meeting's lines can be checked against: the people, then the companies.
    public var knownNames: [String] { people + companies }

    static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func unique(_ names: [String]) -> [String] {
        var seen = Set<String>()
        return names.filter { seen.insert($0.lowercased()).inserted }
    }

    // ADR 0017 D28
    static func name(of attendee: CalendarEvent.Attendee) -> String? {
        let given = attendee.name.map(oneLine) ?? ""
        if !given.isEmpty, !given.contains("@") {
            return InvitedNames.isGroup(given) ? nil : given
        }
        guard let email = attendee.email, let local = email.split(separator: "@").first else {
            return nil
        }
        let parts = local.split(whereSeparator: { ".-_".contains($0) })
        guard (2...3).contains(parts.count),
            parts.allSatisfy({ $0.count >= 2 && $0.allSatisfy(\.isLetter) })
        else { return nil }
        let name = parts.map { $0.prefix(1).uppercased() + $0.dropFirst().lowercased() }
            .joined(separator: " ")
        return InvitedNames.isGroup(name) ? nil : name
    }

    // ADR 0017 D28
    static func company(at email: String, title: String) -> String? {
        guard let domain = email.split(separator: "@").last?.lowercased(),
            email.contains("@"), !MailDomains.isPersonal(domain),
            let label = MailDomains.organization(of: domain)
        else { return nil }
        let words = title.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        let spans = words.indices.flatMap { index in
            [words[index...index], words[index..<min(index + 2, words.count)]]
        }
        let squeezed = label.replacing("-", with: "")
        let spelled = spans.first { $0.joined().lowercased() == squeezed }?.joined(separator: " ")
        return spelled?.contains(where: \.isUppercase) == true ? spelled : nil
    }

    // ADR 0017 D28
    static func names(in title: String) -> [String] {
        var runs: [[String]] = [[]]
        for token in title.split(whereSeparator: \.isWhitespace) {
            let word = token.trimmingCharacters(in: .letters.inverted)
            let isName =
                word.count >= 2 && word.first?.isUppercase == true
                && word.allSatisfy { $0.isLetter || $0 == "'" }
                && !TitleWords.common.contains(word.lowercased())
            if !isName || !token.hasPrefix(word) { runs.append([]) }
            if isName { runs[runs.count - 1].append(word) }
            if !isName || !token.hasSuffix(word) { runs.append([]) }
        }
        return runs.filter { !$0.isEmpty }.map { $0.joined(separator: " ") }
    }
}

extension MeetingEventContext {
    // ADR 0017 D28
    enum MailDomains {
        static let personal: Set<String> = [
            "gmail.com", "googlemail.com", "outlook.com", "hotmail.com", "live.com", "msn.com",
            "yahoo.com", "ymail.com", "icloud.com", "me.com", "mac.com", "aol.com", "proton.me",
            "protonmail.com", "pm.me", "gmx.com", "gmx.de", "gmx.net", "web.de", "mail.com",
            "zoho.com", "zohomail.com", "yandex.com", "yandex.ru", "fastmail.com", "hey.com",
            "tutanota.com", "tuta.io", "qq.com", "163.com", "126.com", "naver.com",
            "rediffmail.com",
            "hotmail.co.uk", "yahoo.co.uk", "yahoo.co.in", "outlook.in", "live.co.uk",
            "btinternet.com", "comcast.net", "verizon.net", "att.net", "sbcglobal.net",
        ]

        static let calendarSystems = ["calendar.google.com"]

        static let twoPartSuffixes: Set<String> = [
            "co.uk", "org.uk", "ac.uk", "gov.uk", "com.au", "net.au", "org.au", "co.nz", "co.in",
            "co.jp", "co.kr", "com.br", "com.mx", "com.sg", "com.cn", "com.hk", "co.za", "com.tr",
            "co.il",
        ]

        static func isPersonal(_ domain: String) -> Bool {
            personal.contains(domain) || isCalendar(domain)
        }

        static func isCalendar(_ domain: String) -> Bool {
            calendarSystems.contains { domain == $0 || domain.hasSuffix("." + $0) }
        }

        // ADR 0017 D55
        static func isCalendar(address: String?) -> Bool {
            address?.split(separator: "@").last.map { isCalendar($0.lowercased()) } ?? false
        }

        static func organization(of domain: String) -> String? {
            let labels = domain.split(separator: ".").map(String.init)
            guard labels.count >= 2 else { return nil }
            let suffix = labels.suffix(2).joined(separator: ".")
            let index = twoPartSuffixes.contains(suffix) ? labels.count - 3 : labels.count - 2
            guard labels.indices.contains(index), labels[index].contains(where: \.isLetter) else {
                return nil
            }
            return labels[index]
        }
    }

    // ADR 0017 D28
    enum TitleWords {
        static let common: Set<String> = [
            "a", "about", "agenda", "all", "an", "and", "at", "biweekly", "board", "brainstorm",
            "busy", "by", "call", "canceled", "cancelled", "catch", "catchup", "chat", "check",
            "client", "coffee", "customer", "daily", "demo", "design", "discussion", "eng",
            "engineering", "external", "facetime", "focus", "follow", "followup", "for", "from",
            "fw", "fwd", "general", "google", "hands", "hold", "hours", "huddle", "in", "internal",
            "interview", "intro", "introduction", "invitation", "kick", "kickoff", "lunch",
            "marketing", "meet", "meeting", "microsoft", "monthly", "my", "new", "notes", "of",
            "off", "office", "on", "one", "ops", "our", "pair", "pairing", "partner", "partners",
            "phone", "plan", "planning", "prep", "product", "project", "quarterly", "re",
            "recurring",
            "retro", "retrospective", "review", "roadmap", "sales", "session", "stand", "standing",
            "standup", "status", "strategy", "sprint", "sync", "team", "teams", "the", "time", "to",
            "training", "up", "update", "updated", "updates", "video", "webex", "weekly", "with",
            "workshop", "zoom",
        ]
    }
}
