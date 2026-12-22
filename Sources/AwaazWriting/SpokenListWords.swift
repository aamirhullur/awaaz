// ADR 0008 D148
enum SpokenListWords {
    static let cardinals = numbered(
        "one two three four five six seven eight nine ten eleven twelve")
    static let ordinals = numbered(
        "first second third fourth fifth sixth seventh eighth ninth tenth")
    static let ordinalAdverbs = numbered(
        "firstly secondly thirdly fourthly fifthly sixthly seventhly eighthly ninthly tenthly")
    static let prefixes = words("number step")
    static let entries = words("option point item task reason question idea topic rule")
    static let openers = words("and then so okay ok")
    static let closers = words("finally lastly")

    // ADR 0008 D149
    static let verbs = words(
        """
        add ask attend avoid bring buy cancel choose collect compare confirm create decide define
        delete deliver describe discuss do dont ensure enter explain explore get give grab identify
        install invite keep learn make notify prepare remove remind send submit tell verify write
        """)
    static let nounVerbs = words(
        """
        answer arrange book break build call change charge check clean click close cook copy download
        draft drive drop eat email feed file fill find finish fix follow go hang hire lock look mail
        measure meet merge message move open order organize pack paint pay phone pick plan plant post
        press print pull push put read record rename renew reply report rest return review rewrite
        run save scan schedule search select set share ship sign sort start stop switch take talk tap
        test text throw track train try turn type update upgrade upload use visit walk wash water
        wrap
        """)
    static let objects = words(
        """
        the a an my your our it them him me us this that these those his her their its some all every
        each up out off back
        """)
    static let ordinalObjects = words("the a an my your our it them him me us")
    static let towardVerbs = words("go listen move reply return switch talk try write")
    static let tensed = words("is are was were has have had went came")
    static let subjects = words(
        "i we you they he she it im ill id ive were well youll theyll lets theres")

    static let quantities = words(
        "couple few some several these following many various multiple numerous")
    static let things = words(
        """
        things items tasks steps points pointers reasons ideas options questions notes goals topics
        changes issues problems requests priorities updates errands chores rules ways choices parts
        jobs todos tips conditions concerns suggestions comments favours favors
        """)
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
        train trains journal journals hole holes proof point points list lists for in with to and or
        is was are were style type format from
        """)
    static let asides = words(
        """
        in for with like as on by at of to from which that who whose where not if when while because
        so but or are is was were you i we they he she it please though although however then
        instead maybe into about
        """)
    static let finite = words(
        """
        is are was were am be has have had will would can could should may might must does did help
        helps work works make makes look looks matter matters beat beats win wins seem seems feel
        feels get gets keep keeps save saves take takes mean means need needs dont doesnt didnt isnt
        arent wont cant wouldnt couldnt shouldnt
        """)
    static let requests = words(
        """
        list tell give summarize summarise explain describe show compare outline name break provide
        write make put format send keep use include
        """)
    static let naming = words("the my your our")
    static let joins = asides.subtracting(subjects).union(words("and after number"))
    static let bare = words(
        "please thanks thank sorry let ok okay yes no yeah right well alright so")
    static let greetings = words("hi hey hello dear good")

    // ADR 0008 D152
    static let askers = words("what how why where who when which")
    static let pointingAhead = [["do", "this"], ["like", "this"]]
    static let clauseWords = subjects.union(finite).union(tensed).union(
        words(
            """
            said told made took got gave left met sent rang called found thought knew saw
            felt lost won paid ran broke fell wrote slept began
            """))
    static let notPlurals = finite.union(tensed).union(
        words("sometimes always perhaps besides nowadays"))
    static let notCounted = finite.union(tensed).union(
        words("seconds minutes hours days nights weeks months years times us this its his as"))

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
        thanks
        thank you
        let me know
        see you
        talk soon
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
