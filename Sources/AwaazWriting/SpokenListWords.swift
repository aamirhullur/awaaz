// ADR 0008 D148
enum SpokenListWords {
    static let cardinals = numbered(
        "one two three four five six seven eight nine ten eleven twelve")
    static let ordinals = numbered(
        "first second third fourth fifth sixth seventh eighth ninth tenth")
    static let ordinalAdverbs = numbered(
        "firstly secondly thirdly fourthly fifthly sixthly seventhly eighthly ninthly tenthly")
    static let prefixes = words("number step")
    static let entries = words("point item task reason question topic")
    static let openers = words("and then so okay ok oh")
    static let closers = words("finally lastly last")

    // ADR 0008 D149
    static let verbs = words(
        """
        add apply arrive ask assemble attach attend avoid be bring buy cancel choose collect compare
        confirm create decide define delete deliver describe discuss do dont ensure enter explain
        explore get give grab identify install invite keep learn make notify prepare remove remind
        replace send submit tell unplug verify wear write
        """)
    static let nounVerbs = words(
        """
        answer arrange book break build call change charge check clean click close cook copy download
        draft drive drop eat email empty feed file fill find finish fix follow go hang hire lock look mail
        measure meet merge message move open order organize pack paint pay phone pick plan plant post
        press print pull push put read record refill rename renew reply report reset rest restart
        return review rewrite run save scan schedule search select set share ship sign sort start
        stop sweep switch tag take talk tap test text throw track train try turn type update upgrade
        upload use visit wait walk wash water wipe wrap
        """)
    static let actions = verbs.union(nounVerbs)
    static let object = words(
        """
        a an the my your our his her their its every any some no it them him me us this that these
        those
        """)
    static let particles = words("up out off back")
    static let objects = object.union(particles).union(words("all each"))
    static let ordinalObjects = words("the a an my your our it them him me us")
    static let requested = ordinalObjects.union(particles).union(words("his her their everything"))
    static let towardVerbs = words("go listen move reply return switch talk try write")
    static let tensed = words("is are was were has have had went came")
    static let subjects = words(
        """
        i we you they he she it im ill id ive were well youll theyll lets theres thats hes shes youre
        theyre weve youve
        """)

    static let quantities = words(
        "couple few some several these following many various multiple numerous")
    static let askedFor = words(
        """
        things items tasks steps pointers questions notes goals topics changes requests priorities
        updates errands chores rules jobs todos tips favours favors asks
        """)
    static let things = askedFor.union(
        words(
            """
            points reasons ideas options issues problems ways choices parts conditions concerns
            suggestions comments
            """))
    static let listNames = words(
        """
        agenda list plan feedback advice summary recap overview reminders decisions lessons
        instructions bugs findings observations symptoms results highlights complaints benefits
        risks thoughts facts pros cons causes requirements deadlines differences
        """)
    static let judgements = words("good great bad nice fair lovely terrible awful wild no any")
    static let headings = words(
        "agenda list plan process todo todos groceries chores errands following follows")
    static let listWords = things.union(headings)
    static let here = words("here heres")
    static let planners = words(
        "i we ill id ive here heres there theres these so okay today tomorrow")
    static let planned = words("do cover say mention remember finish discuss share note list")
    static let having = words("have got here heres there theres")
    static let others = words("you your please give")

    static let doubts = words(
        """
        or maybe perhaps actually sorry possibly probably almost nearly plus minus times point
        percent of
        """)
    static let determiners = words(
        """
        a an the this that these those my your our his her their its every each no any some another
        one brand which whose
        """)
    static let countedAfter = words(
        """
        at by until till from to of for with in on after before about around or between than page
        room number version chapter option part phase step gate table floor line the these those all
        any only just like say said press dial
        """)
    static let notBullets = words(
        """
        train trains journal journals hole holes proof points list lists style type format wound
        wounds fragment fragments casing casings resistant
        """)
    static let asides = words(
        """
        in for with like as on by at of to from which that who whose where not if when while because
        so but or are is was were you i we they he she it please though although however then
        instead maybe into about
        """)
    static let bulletOrder = words("new next last final").union(ordinals.keys)
        .union(ordinalAdverbs.keys)
    static let helpers = words(
        """
        is are was were am has have had will would can could should may might must does do did isnt
        arent wasnt werent hasnt havent hadnt wont wouldnt cant cannot couldnt shouldnt doesnt dont
        didnt need needs
        """)
    static let finite = helpers.union(
        words(
            """
            be help helps hurt hurts work works make makes look looks matter matters beat beats win
            wins seem seems feel feels get gets keep keeps save saves take takes mean means
            """))
    static let requests = words(
        """
        list tell give summarize summarise explain describe show compare outline name break provide
        write make put format send keep use include
        """)
    static let naming = words("the my your our")
    static let joins = asides.subtracting(subjects).union(words("and after number"))
    static let bare = words(
        """
        please thanks thank sorry let ok okay yes no yeah right well alright so congratulations
        congrats guys folks maybe perhaps
        """)
    static let greetings = words("hi hey hello dear good")

    // ADR 0008 D152
    static let askers = words("what how why where who when which")
    static let pointingAhead = [["do", "this"], ["like", "this"]]
    static let clauseWords = subjects.union(finite).union(tensed)
    static let notPlurals = finite.union(tensed).union(
        words("sometimes always perhaps besides nowadays"))
    static let notCounted = finite.union(tensed).union(
        words("seconds minutes hours days nights weeks months years times us this its his as"))

    // ADR 0008 D149
    static let people = words(
        "i we you they he she it there nobody everybody everyone somebody someone")
    static let pronouns = people.union(subjects)
    static let equals = words("is are")
    static let speakers = words("i we they he she")
    static let contracting = people.union(words("that what who"))
    static let acting = helpers.union(
        words(
            """
            gets goes comes runs starts stops ends leaves says sounds costs stays opens closes lives
            takes makes wants keeps works looks feels seems means matters helps wins saves gives puts pays
            loses
            """))
    static let unsure = words("maybe perhaps possibly probably")
    static let leadingIn = words("to of for with in about like say")
    static let giving = words(
        """
        give gave giving send sent show offer hand call name make rate rated lend owe pay paid
        """)
    static let articles = words("a an the my your our his their its")
    static let pointing = words("this that these those no")
    static let being = words("is are was were am came")
    static let holding = words("of at to from by for with than between through")
    static let reaching = holding.union(tensed).union(words("in on"))
    static let needing = words(
        "need needs want wants get grab buy bring order pack me us are is include includes")
    static let tails = words(
        """
        today tomorrow yesterday tonight now first later last again twice once already too instead
        here there home back this next early late
        """)
    static let goingOn = acting.subtracting(subjects).subtracting(words("do dont need have"))
    static let conditions = words("if when while until unless")
    static let linking = words("and or but so then number as like")
    static let fillers = openers.union(bare).union(words("um uh well look listen"))

    // ADR 0008 D153
    static let joiners = openers.union(words("also plus but or finally lastly"))
    static let late = closers.union(words("next also plus"))
    static let notLeast = ["last", "but", "not", "least"]

    // ADR 0008 D151
    static let goingAfter = words("and or but so then of after")

    // ADR 0008 D149
    static let degrees = words(
        """
        most least best worst same other bit lot few couple while week month year day hour minute
        """)
    static let making = words("make making made need want write writing start starting")
    static let vague = things.subtracting(askedFor).union(["things"])
    static let sequence = words("next then")
    static let imperativeHelpers = words("have do need")
    static let past = tensed.union(
        words(
            """
            said told made took got gave left met sent rang called found thought knew saw felt lost
            won paid ran broke fell wrote slept began became blew bought brought built caught chose
            drew drove flew forgot froze grew heard held hid kept rose sang sat sold spent spoke
            stood stole taught threw wore
            """))
    static let notPast = words("bed shed red hundred")
    static let prepositions = words(
        """
        of in on at by for from to with about into onto as like between under over behind near
        beside inside outside through across during against along around beyond below above toward
        towards until since plus past off out up down among except upon per via after before without
        within than
        """)
    static let nounFollows = prepositions.union(
        words("a an the my your our his her its their every no and"))
    static let beforeThings = determiners.union(asides).union(prepositions).union(["and"])
    static let titleLinks = beforeThings.union(words("today tomorrow"))
    static let measures = words(
        "seconds minutes hours days nights weeks months years times once twice")
    static let endsPlainWords = pronouns.union(helpers).union(
        beforeThings.subtracting(determiners))
    static let neverRequests = people.union(acting).union(beforeThings).union(portions)
    static let links = words(
        "because if when while until unless before after so once that who which where")
    static let portions = words("half all both only just not even most none more less enough then")
    static let spoken = words("thanks thank sorry yeah congratulations congrats wow ouch")

    static let bulletPhrases = phrases(
        """
        bullet points
        bulleted points
        bullet point list
        bulleted list
        bullet list
        """)
    static let numberPhrase = ["numbered", "list"]
    static let closingsAnywhere = phrases(
        """
        thats it
        thats all
        that is all
        anyway
        """)
    static let closings = phrases(
        """
        overall
        all in all
        all told
        in short
        in summary
        in conclusion
        to sum up
        to summarize
        to summarise
        either way
        that should do it
        that covers it
        that about covers it
        thats about it
        thats everything
        thanks
        thank you
        let me know
        please let me know
        see you
        talk soon
        talk to you soon
        speak soon
        cheers
        """)
    static let titles = words("dr mr mrs ms mx prof st mt jr sr vs capt lt sgt gen rev")

    private static func words(_ text: String) -> Set<String> {
        Set(text.split(whereSeparator: \.isWhitespace).map(String.init))
    }

    private static func numbered(_ text: String) -> [String: Int] {
        let words = text.split(separator: " ").map(String.init)
        return Dictionary(uniqueKeysWithValues: zip(words, 1...))
    }

    private static func phrases(_ text: String) -> [[String]] {
        text.split(separator: "\n").map { $0.split(separator: " ").map(String.init) }
    }
}
