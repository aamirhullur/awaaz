// ADR 0017 D58
enum TalkWords {
    static let greetings = set("afternoon evening hello hey hi morning welcome")
    static let groups = set("all everybody everyone folks guys staff team")
    static let openers = greetings.union(groups).union(
        set(
            """
            again alright and cool good great now oh ok okay right so there uh um well yeah yep yes
            """))
    static let acknowledgements = set(
        """
        ah cool exactly great hmm huh mhm mm nice no oh ok okay right sure totally true uh wow
        yeah yep yes
        """)
    static let fillers = set("er erm uh um")
    static let heOrShe = set("he he'll he's her him his she she'll she's")
    static let thirdPersons = heOrShe.union(set("they they'll they're"))
    static let spokenOf = thirdPersons.union(set("which who whose"))
    static let ours = set("her his my our their")
    static let others = spokenOf.union(ours)
    static let anyone = set("anybody anyone else somebody someone who")
    static let whom = set("who who's whom whose")
    static let whereOrWhen = set("when when's where where's which")
    static let you = set("you you'd you'll you're you've your yours yourself")
    static let reports = set("asked asking asks goes like said saying says told went")
    static let roles = set(
        """
        boss client colleague contact customer designer engineer friend guest guy hire intern lead
        manager
        """)
    static let whoseRole = ours.union(set("new your"))
    static let thanks = phrases("cheers, thank you, thanks, thx")
    static let credit = phrases(
        """
        good point, great point, fair point, excellent point, good question, great question,
        excellent question, good idea, great idea, good call, great call, good catch, great catch,
        nice catch, good answer, great answer, great story, good story, great explanation, great
        overview, good summary, great summary, great update
        """)
    static let assent = phrases(
        """
        exactly, i agree, agreed, totally agree, well said, well put, makes sense, got it,
        perfect, awesome, you're right, you are right, like you said, as you said, to your point
        """)
    static let told = set(
        """
        answer context demo explaining explanation overview presentation question recap summary
        update walking walkthrough
        """)
    static let toldThat = phrases("that, sharing, sharing that")
    static let farewells = set("coming episode having hosting joining show")
    static let goodbyes = phrases(
        """
        bye, goodbye, have a good, have a great, i'll see you, see you, take care, take care of
        yourself, take care of yourselves, talk soon
        """)
    static let beforeName = set(
        """
        agree agreed alright awesome cool exactly explanation idea it ok okay one overview perfect
        right sense so sorry story summary sure think well yeah yep yes
        """)
    static let alsoVerbs = set("answer call catch point put question update")
    static let beforeNoun = set(
        """
        a an another any excellent fair final first good great last more my next nice other quick
        short status the well your
        """)
    static let being = set("be is isn't was wasn't")
    static let asks = set("are do go have take tell thoughts walk want you you're your")
    static let helpers = set("can could did will would")
    static let subjects = set("i we you")
    static let wonders = set("any how how's what what's when where where's which why")
    static let neverNames = openers.union(acknowledgements).union(you).union(wonders).union(
        set(
            """
            but christ dude ever for god goodness her him his i it just ma'am man much she sir that
            the then this very yo
            """))
    static let muted = phrases("you're on mute, you are on mute, you're muted")
    static let handoffs =
        muted
        + phrases(
            """
            go ahead, over to you, your turn, you're up, you are up, you're next, go first, go next,
            go for it, take it away, floor is yours, kick us off, take us, your thoughts, any
            thoughts, tell us, walk us, love to hear, what about you, how about you, you want to,
            can you, could you, would you, will you
            """)
    static let turns = phrases("over to, let's hear from, next up is, up next is")
    static let away = phrases(
        """
        can't make, cannot make, couldn't make, won't make, can't join, couldn't join, won't join,
        won't be, can't be, couldn't be, can't come, couldn't come, is out, is off, is away, is
        sick, is traveling, is travelling, isn't here, not here, isn't joining, not joining, isn't
        coming, not coming, had to drop, on leave, on vacation, on holiday, on pto, out today,
        out sick, sends
        """)
    static let interrupts =
        muted + phrases("can't hear, cannot hear, jump in, cut in, before we, before you")
    static let movingOn = phrases("guess not, move on, moving on")
    static let identity = phrases("is it you, that you, this you")
    static let tags = phrases("correct, is it, isn't it, no, right, yeah, yes")
    static let denying = thirdPersons.union(set("no nope not"))
    static let goingOn = set("and or who whose")
    static let articles = set("a an the")
    static let ownName = phrases("my name is, my name's, i'm, i am")
    static let shownName = phrases("this is, it's, it is")
    static let afterOwnName = set("again and at by calling from with")
    static let afterHere = set("again from with")
    static let honorifics = set("dr miss mr mrs ms prof sir")
    static let credentials = set("jr mba md phd sr")
    static let abbreviations = set("dr etc jr mr mrs ms prof sr st vs")
    // ADR 0017 D59
    static let alsoWords = set(
        """
        ace alexa amber an angel april archer art ash aspen august austin autumn bailey baker bank
        banks basil bay bear beau ben bill birch bishop blaze bliss blue bo bob bond boston brook
        brooklyn brown buck buddy can candy carol carter case cash chance charlotte chase chelsea
        cherry china chip christian christmas chuck claude clay clement cliff clover cook cooper
        coral crystal daisy dale dallas dash dawn day dean dear dec denver destiny dev devon do don
        dot drew duke dusty earl echo ernest eve even faith fern field fisher flash flora florence
        ford forest fox frank friday gale gemini gene general genesis georgia ginger glen grace
        grant gray green grey gus guy ha hang happy harmony harper hawk hazel he heath herb ho
        holly honey honor hope houston hunter in india indigo iris israel ivy jack jade jan jay
        jet jewel jordan joy judge june juniper justice kent king kit lance lane lark lee lily
        lincoln linden link london long love luna lyric madison major mar mark marsh marshall
        mason max may melody mercy merry miles min mint misty monday moss my nick noble nova odd
        olive on opal or page paige paris parker pat patience pearl penny per phoenix pierce piper
        poet pope porter prince prudence rain ranger ray red reed rex rich ridge river rob robin
        rocky rose rosemary royal ruby rush rusty sage saint sandy saturday savannah scarlet scout
        see sept sierra sing siri skip sky so song star sterling stone storm sue summer sun sunday
        sunny sydney tanner taylor than thursday tin tobin trinity trip tuesday turner valor van
        verity victor victoria viola violet virginia wade walker ward wednesday wells west white
        will willow win wing winter wolf wood worth wren ye yes young
        """)

    static func opening(_ keys: [String], from start: Int) -> Int {
        keys[start...].firstIndex { !openers.contains($0) } ?? keys.count
    }

    static func hold(
        _ keys: some Collection<String>, any phrases: [[String]], endingWithin slack: Int = .max
    ) -> Bool {
        let keys = Array(keys)
        return phrases.contains { phrase in
            let last = keys.count - phrase.count
            guard last >= 0 else { return false }
            let first = slack < last ? last - slack : 0
            return (first...last).contains { keys[$0...].starts(with: phrase) }
        }
    }

    private static func set(_ words: String) -> Set<String> {
        Set(words.split(whereSeparator: \.isWhitespace).map(String.init))
    }

    private static func phrases(_ list: String) -> [[String]] {
        list.split(separator: ",").map {
            $0.split(whereSeparator: \.isWhitespace).map(String.init)
        }
    }
}

extension Set<String> {
    func has(_ word: String?) -> Bool { word.map { contains($0) } == true }
}
