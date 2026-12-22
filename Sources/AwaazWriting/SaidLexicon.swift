// ADR 0020 D1
enum SaidLexicon {
    static let fillers = words(
        "um uh er erm ah uhm umm uhh hmm hm mm mhm oh eh like")

    static let openers = fillers.union(
        words(
            """
            yes yeah yep yup okay ok sure so well and but right alright good great perfect fine
            thanks sorry then now also actually anyway cool nice exactly absolutely agreed no
            """))

    static let openingPhrases = phrases(
        """
        all right, thank you, of course, no problem, no worries, in that case, sounds good,
        you know, i mean, that is fine, that 's fine, that works
        """)

    static let joining = words("then so and but case")

    static let adverbs = words(
        """
        just also then definitely certainly gladly happily personally quickly really actually
        still first now always simply immediately only even all both already finally go and
        """)

    static let hedges = words(
        """
        maybe perhaps probably possibly hopefully might could would eventually someday sometime
        easily
        """)

    static let negations = words("not never no nothing nobody none neither nor")

    static let supposing = phrases("i think, i guess, i suppose, i hope")

    static let quoting = words("say says said saying tell tells told telling")

    static let reporting = quoting.union(
        words(
            """
            think thinks thought believe believes believed hope hopes hoped guess guesses guessed
            suppose supposed know knows knew claim claims claimed ask asks asked mean means meant
            swear bet wish wishes wished imagine feel feels felt assume assumed expect expects
            figure figured suggest suggested suggests write writes wrote read reads heard hear see
            sees saw remember afraid sure
            """))

    static let saying = quoting.union(
        words("talk speak discuss mention explain describe show present ask"))

    static let subordinators = words(
        """
        that what which who whom whose where why how whether because cause although though while
        than as like
        """)

    static let pronouns = words(
        """
        it that this these those them one him her me us you they he she something anything
        everything stuff thing things
        """)

    static let people = words("you them him her everyone everybody us")

    static let owners = words("the my our your them him her")

    static let subjects = words("i you we they he she it")

    static let function = pronouns.union(fillers).union(hedges).union(negations).union(adverbs)
        .union(subordinators)
        .union(
            words(
                """
                i we my your our his its their mine yours ours theirs a an the some any each every
                another other others such same is am are was were been being be do does did done
                have has had having will shall should can may must ought going go get got let to of
                in on at by for with from into onto about over under up down out off through around
                after before until till since between without within against if unless when once or
                so but too very much many more most less few lot lots little quite there here 's re
                again back well okay yes yeah right kind sort want way please know posted
                somebody anybody someone anyone anywhere somewhere else use used ones
                """))
}

// ADR 0020 D3
extension SaidLexicon {
    static let states = words(
        """
        be have know see think guess feel like love hate miss remember forget understand believe
        need want hope hear wish mean prefer regret imagine suppose agree disagree enjoy notice
        recognize realize expect stay live die survive sleep relax manage care mind matter seem
        sound become keep last fit lose win stand sit assume bet get able recall doubt trust
        tolerate go come worry
        """)

    static let talking = words(
        """
        say tell admit mention explain describe talk speak repeat start begin stop finish end
        continue move skip leave pass show present introduce wait pause let summarize clarify
        add answer respond reply comment point note read play demonstrate illustrate interrupt
        quote return turn switch jump throw eat drink walk run step give take put use open close
        press click scroll draw try do make ask discuss stick quit sum wrap follow hand call list
        specify focus evaluate review consider count define concentrate vote decide save plug test
        look
        """)

    static let working = words(
        """
        add answer reply read put open close draw do make take give run move ask call present show
        finish start leave discuss talk use tell pass follow hand play list review test save look
        specify define decide return
        """)

    static let idle = states.union(talking).union(function)

    static let sending = words(
        """
        send email mail forward ship deliver text message post submit transfer copy share return
        circulate distribute
        """)

    static let giving = words(
        """
        send email mail forward give bring share get ship deliver text message ping return hand
        show pass post submit transfer drop copy tell
        """)

    static let contacting = words(
        """
        ask call email phone ring text message contact ping tell remind invite notify meet write
        talk speak check
        """)

    static let reportingBack = phrases(
        """
        let you know, let them know, let everyone know, let everybody know, get back to you,
        come back to you, get back to them, keep you posted, update you, report back
        """)

    static let workingOn = phrases(
        """
        find out, look into, work on, write up, put together, follow up, sort out, work out,
        set up, catch up, check with, talk to
        """)

    static let ready = words("ready done finished")

    static let conditions = words("if unless because but")

    static let requests = words("can could will would who")

    static let past = words(
        """
        was were had did ran went came got said took made gave left fell broke met saw found drove
        ate drank thought knew told felt kept held brought bought built sent spent lost sat stood
        wrote spoke began heard paid slept won grew threw flew sang swam caught taught fought led
        lay rode rose chose wore tore
        """)
}

// ADR 0020 D4
extension SaidLexicon {
    static let days = words(
        "monday tuesday wednesday thursday friday saturday sunday mondays")

    static let months = words(
        """
        january february march april june july august september october november december
        """)

    static let spans = words(
        """
        morning afternoon evening night weekend week month year quarter spring summer autumn fall
        winter meeting session sprint semester term time
        """)

    static let parts = words("morning afternoon evening weekend week month quarter")

    static let dayParts = words("morning afternoon evening")

    static let events = spans.union(days).union(months).union(
        words(
            """
            lunch dinner breakfast work school call class holidays christmas easter noon midnight
            then deadline launch release event trip
            """))

    static let lengths = words("hour hours day days week weeks month months")

    static let amounts = words("a an two three four five six few couple")

    static let hours = words(
        "one two three four five six seven eight nine ten eleven twelve noon midnight")

    static let halves = words("am pm a.m p.m")

    static let afterHours = words("o'clock am pm a.m p.m sharp tomorrow tonight today")

    static let ordinals = words(
        """
        first second third fourth fifth sixth seventh eighth ninth tenth eleventh twelfth
        thirteenth fourteenth fifteenth sixteenth seventeenth eighteenth nineteenth twentieth
        thirtieth
        """)

    static let ordinalEndings = words("st nd rd th")

    static let afterFirstThing = words("in on today tomorrow next").union(days)

    static let waiting = words("can could was were had need want feel know like")

    static let times = days.union(spans).union(words("today tomorrow tonight"))

    static let now = words("now here quickly briefly screen")

    static let moments = words("second seconds minute minutes moment sec bit")
}

// ADR 0020 D5
extension SaidLexicon {
    static let deciding = words("decided agreed settled chosen chose opted concluded")

    static let settled = words("agreed deal decided settled")

    static let verdicts = phrases(
        """
        decision made, that is final, that 's final, it is decided, it 's decided, it is settled,
        that is settled, that 's settled, it 's settled, that is decided, that 's decided
        """)

    static let settling = words("have are am all both just finally also then")

    static let settledOn = words("to on that for against upon not with")

    static let statingFacts = past.union(negations).union(words("i is are am 's"))

    static let recapping = words("earlier ago already originally yesterday")

    static let choosing = words("keep drop skip postpone use cut")

    static let joiningVerbs = words(
        "in on at to of with for from up off out into over about through by")
}

// ADR 0020 D6
extension SaidLexicon {
    static let assents = approvals.union(words("yes yeah yep yup okay ok sure right alright"))

    static let approvals = words(
        """
        agreed perfect fine great good absolutely exactly definitely deal cool nice excellent
        brilliant lovely
        """)

    static let approving = phrases(
        """
        sounds good, that works, works for me, i agree, all right, good idea, that is fine,
        that 's fine, of course, let us do, why not, i am fine, i am happy, that 's good,
        i like that, makes sense
        """)

    static let objections = words("no nah but not however wait hmm why")
}

// ADR 0020 D7
extension SaidLexicon {
    static let asking = words("who what when where why how which whose whom")

    static let askingWhat = words("who what which")

    static let inverted = words(
        """
        do does did is are was were can could will would should shall has have had
        """)

    static let tags = words("right yeah yes no okay ok huh correct")

    static let unknown = phrases(
        """
        do not know, not know, not sure, not certain, no idea, no clue, good question,
        can not remember, do not remember, can not recall, can not say, can not tell, hard to say,
        hard to tell, have to check, have to ask, have to find, have to look, have to think,
        have to see, need to check, need to ask, need to find, need to look, need to think,
        need to see, let me check, let me ask, let me look, let me find, let me think, let me see,
        to find out, will find out, will check, will ask, will look, nobody knows, no one knows,
        nobody has told, will see, leave that, leave it, come back to, get back to, wondering,
        nobody told, to be decided, not decided, not clear, unclear, do not have, does not say,
        do not say, talk about that later, wonder
        """)

    static let noise = fillers.union(words("well okay ok right so and but alright"))

    static let settlers = words("yes yeah yep yup no nope nah sure of course actually")

    static let referring = words("it that they he she")

    static let steering = words("next anyway moving")
}

extension SaidLexicon {
    private static func words(_ list: String) -> Set<String> {
        Set(list.split(whereSeparator: \.isWhitespace).map(String.init))
    }

    private static func phrases(_ list: String) -> [[String]] {
        list.split(separator: ",").map {
            $0.split(whereSeparator: \.isWhitespace).map(String.init)
        }
    }
}
