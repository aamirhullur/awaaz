import AVFAudio
import AVFoundation
import AppKit
import AwaazAudio
import AwaazCore
import AwaazMeetings
import AwaazParakeet
import AwaazSpeakers
import AwaazSpeech
import AwaazStore
import AwaazWriting
import Foundation
import Observation
import os

// ADR 0017 D9
@Observable
final class MeetingCoordinator {
    nonisolated struct Recording: Equatable, Sendable {
        let id: UUID
        // ADR 0017 D50
        let appBundleID: String?
        let appName: String?
        let startedAt: Date

        var callName: String {
            appName.map { "\($0) call" } ?? "meeting"
        }

        var callTitle: String {
            appName.map { "\($0) call" } ?? "Meeting"
        }
    }

    // ADR 0017 D50
    nonisolated enum Source: Equatable, Sendable {
        case found(app: String, name: String)
        case chosen(app: String, name: String)
        case everyApp

        var app: (id: String, name: String)? {
            switch self {
            case .found(let app, let name), .chosen(let app, let name): (app, name)
            case .everyApp: nil
            }
        }
    }

    // ADR 0017 D52
    nonisolated enum StartFailure: Equatable, Sendable {
        case microphone, tracks, store

        var message: String {
            switch self {
            case .microphone: "Awaaz can't use the microphone."
            case .tracks: "Could not record the call."
            case .store: "Could not save the call."
            }
        }
    }

    // ADR 0011 D398
    nonisolated struct Failed: Equatable, Sendable {
        let failure: StartFailure
        let source: Source
    }

    nonisolated enum Phase: Equatable, Sendable {
        case idle
        case starting(appName: String?)
        case recording(Recording)
        case stopping(Recording)
        case sorting(Recording)
    }

    // ADR 0017 D46
    nonisolated enum CallHearing: Equatable, Sendable {
        case waiting, checking, quiet, unheard, heard
    }

    // ADR 0013 D80
    struct Parts {
        // ADR 0017 D50
        var callTrack: (String?) -> any TrackCapturing = { app in
            app.map { CallTap(app: $0) } ?? CallTap.everyApp()
        }
        var youTrack: ([String]) -> any TrackCapturing = { TrackMicrophone(priority: $0) }
        var inputUse: any InputUseWatching = InputUse(isRunning: CallApp.isRunning)
        var route: () -> OutputRoute = { OtherAudioMuter.route() }
        var clock: any Clock<Duration> = ContinuousClock()
        var hostTime: @Sendable (ContinuousClock.Instant) -> UInt64 = { instant in
            let now = mach_absolute_time()
            let ago = AVAudioTime.hostTime(
                forSeconds: max((ContinuousClock.now - instant).seconds, 0))
            return now > ago ? now - ago : 0
        }
        // ADR 0016 D14
        var voices: @Sendable () -> sending (any VoiceSorting)? = {
            SpeakerModels.bundled().map { SpeakerPass(models: $0) }
        }
        // ADR 0017 D25
        var process: (String) -> pid_t? = {
            NSRunningApplication.runningApplications(withBundleIdentifier: $0).first?
                .processIdentifier
        }
        // ADR 0017 D25
        var isBrowser: (String, pid_t?) async -> Bool = { await Browsers.contains($0, pid: $1) }
        // ADR 0017 D29
        var calendar: any MeetingCalendar = NoCalendar()
        // ADR 0017 D46
        var systemAudio: @Sendable () async -> Bool? = { await SystemAudioGrant.check() }
        var open: (URL) -> Void = { NSWorkspace.shared.open($0) }
        // ADR 0017 D52
        var askMicrophone: () async -> Bool = { await AVCaptureDevice.requestAccess(for: .audio) }
    }

    // ADR 0017 D17
    nonisolated enum Feed: Sendable {
        case audio(CapturedBuffer)
        case skip(UInt64)
        case keep(UInt64)
        case ended
    }

    nonisolated struct Cut: Sendable {
        let events: [PhraseCutter.Event]
        let settled: Double
        let spoke: Bool
        let level: Float?
        var hearing: ZeroRun.Change? = nil
    }

    // ADR 0002 D185
    private struct Phrases {
        var take = TrackTake()
        var open: Int?
        var levels: [Int: Float] = [:]

        mutating func forgetLevels() {
            let held = Set(take.phraseNumbers)
            levels = levels.filter { held.contains($0.key) }
        }
    }

    // ADR 0017 D2
    private struct Capture {
        let call: any TrackCapturing
        let you: any TrackCapturing
        let marks: [Track: AsyncStream<Feed>.Continuation]
        let wakes: AsyncStream<Void>.Continuation
        let cutting: [Task<Void, Never>]
        let hearing: Task<Void, Never>
        let speaker: SpeakerWorker?

        func stop() async {
            async let callStop: Void = call.stop()
            async let youStop: Void = you.stop()
            _ = await (callStop, youStop)
            wakes.yield()
        }
    }

    // ADR 0017 D50
    private enum CallAppUse: Equatable {
        case unseen
        case recording
        case left(playing: Bool)
    }

    private struct Live {
        enum Job {
            case watch, minutes, end, tag, grantCheck, windowRead, naming, voicing, keeping
        }

        let id: UUID
        // ADR 0017 D50
        let callApp: String?
        let callIsBrowser: Bool
        let anchor: UInt64
        let locale: Locale
        let capture: Capture
        // ADR 0016 D28
        let keeping: AsyncStream<ShownSpeakers.Kept>.Continuation
        // ADR 0017 D50
        var callAppUse: CallAppUse
        // ADR 0017 D10
        var sinceCallSpeech: @Sendable () -> Duration
        // ADR 0017 D53
        var sinceSpeech: @Sendable () -> Duration
        var dictations: Int
        var jobs: [Job: Task<Void, Never>] = [:]
        var phrases: [Track: Phrases] = [.call: Phrases(), .you: Phrases()]
        var merger = LineMerger()
        // ADR 0016 D25
        var voices: LiveVoices?
        // ADR 0016 D26
        var voiceprints: [Voiceprint] = []
        // ADR 0016 D28
        var shown = ShownSpeakers()
        var shownIDs: [ShownSpeakers.Speaker: UUID] = [:]
        var kept: ShownSpeakers.Kept?
        var offeredThrough = 0.0
        var callSettled = -Double.infinity
        var tracksOpen = 2
        var ending = false
        var endHeld = false
        // ADR 0017 D25
        var words = MeetingWords()
        var readAcrossPause = false
        var dictionary: LineDictionary?
        // ADR 0017 D60
        var event: (context: MeetingEventContext, calendarID: String?)?

        mutating func run(_ job: Job, _ task: Task<Void, Never>) {
            jobs.updateValue(task, forKey: job)?.cancel()
        }

        mutating func cancel(_ stopped: Job...) {
            for job in stopped { jobs.removeValue(forKey: job)?.cancel() }
        }
    }

    // ADR 0017 D2
    static let heldLimit: Double = 300
    // ADR 0017 D10
    static let endGrace: Duration = .seconds(15)
    // ADR 0017 D10
    static let playingHeardWithin: Duration = .seconds(120)
    // ADR 0017 D53
    static let quietEnd: Duration = .seconds(15 * 60)
    // ADR 0017 D14
    static let quitDrain: Duration = .seconds(2)
    // ADR 0016 D25
    static let silenceStep = 0.5
    // ADR 0017 D11
    nonisolated static let progressStep = 1.0
    // ADR 0017 D21
    static let tagHold: Duration = .milliseconds(1500)
    // ADR 0017 D26
    static let namingWait: Duration = .seconds(3)
    // ADR 0017 D46
    static let grantCheckSetup = 1.0
    static let grantCheckLimit: Duration = .seconds(
        SystemAudioGrant.giveUp + SystemAudioGrant.listen + grantCheckSetup)
    static let audioSettings = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture")!
    // ADR 0017 D52
    static let microphoneSettings = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!

    private(set) var phase = Phase.idle {
        didSet { HangWatchdog.shared.hears(.meeting, phase != .idle) }
    }
    // ADR 0017 D52
    private(set) var failed: Failed?
    var failure: StartFailure? { failed?.failure }
    private(set) var linesStored = 0
    private(set) var isPaused = false
    private(set) var minute = 0
    private(set) var markedMinute: Int?
    private(set) var excerpt = MeetingExcerpt() {
        didSet { keepShownSpeakers() }
    }
    // ADR 0016 D28
    private(set) var speakersKept = 0
    // ADR 0017 D46
    private(set) var callHearing = CallHearing.waiting
    var callUnheard: Bool { callHearing == .unheard }
    // ADR 0017 D45
    private(set) var people: [String] = []
    // ADR 0011 D423
    private(set) var eventTitle: String?
    var settings: Settings {
        didSet {
            // ADR 0017 D60
            if settings.calendarsOff != oldValue.calendarsOff {
                useEvent()
                matchAgain()
            }
        }
    }
    // ADR 0017 D12
    private(set) var store: TakeStore?
    @ObservationIgnored let meet = MeetCalls()
    @ObservationIgnored var ended: ((UUID) -> Void)?
    // ADR 0011 D386
    @ObservationIgnored var saved: ((SavedMeeting) -> Void)?
    // ADR 0017 D23
    @ObservationIgnored var takeBegins: (() -> Void)?

    @ObservationIgnored private let takes: TakeCoordinator
    @ObservationIgnored private let parts: Parts
    @ObservationIgnored private var live: Live?
    @ObservationIgnored private var speakerWorker: SpeakerWorker?
    @ObservationIgnored private let logger = Logger.app

    init(takes: TakeCoordinator, settings: Settings, parts: Parts = Parts()) {
        self.takes = takes
        self.settings = settings
        self.parts = parts
        meet.changed = { [weak self] in self?.nameLiveLines() }
    }

    var hasRunningSpeakerWorker: Bool { speakerWorker?.isRunning == true }

    var recording: Recording? {
        switch phase {
        case .recording(let recording), .stopping(let recording), .sorting(let recording): recording
        case .idle, .starting: nil
        }
    }

    var canMark: Bool {
        guard case .recording = phase else { return false }
        return !isPaused
    }

    // ADR 0007 D107
    func open(_ store: TakeStore) async {
        do {
            // ADR 0012 D75
            let marked = try await store.onQueue { store in try store.interruptUnfinishedMeetings()
            }
            if marked > 0 {
                logger.notice(
                    "\(marked, privacy: .public) meetings the app stopped in are interrupted")
            }
        } catch {
            logger.error("unfinished meetings not marked interrupted: \(error)")
        }
        self.store = store
    }

    @discardableResult
    func start(app bundleID: String, name: String) async -> Bool {
        await start(.found(app: bundleID, name: name))
    }

    // ADR 0017 D50
    @discardableResult
    func start(_ source: Source, asking: Bool = true) async -> Bool {
        guard case .idle = phase, let store else { return false }
        let app = source.app
        phase = .starting(appName: app?.name)
        failed = nil
        // ADR 0017 D25
        var callIsBrowser = false
        if let app { callIsBrowser = await parts.isBrowser(app.id, parts.process(app.id)) }
        let call = parts.callTrack(app?.id)
        let you = parts.youTrack(settings.microphonePriority)
        let anchor = parts.hostTime(.now)
        let startedAt = AppClock.now
        let audio: (call: AsyncStream<CapturedBuffer>, you: AsyncStream<CapturedBuffer>)
        do {
            let callAudio = try await call.start()
            do {
                audio = (callAudio, try await you.start())
            } catch {
                await call.stop()
                throw error
            }
        } catch {
            // ADR 0017 D52
            guard case .microphoneNotAuthorized(let status)? = error as? CaptureError else {
                return fail("the tracks did not start: \(error)", .tracks, of: source)
            }
            guard status == .notDetermined, asking else {
                return fail("the tracks did not start: \(error)", .microphone, of: source)
            }
            logger.notice("meeting not started yet: asking for the microphone")
            guard await parts.askMicrophone() else {
                return fail("the microphone was refused when asked", .microphone, of: source)
            }
            phase = .idle
            return await start(source, asking: false)
        }
        let locale = settings.locale ?? .current
        let meeting = MeetingRecord(
            startedAt: startedAt, appBundleID: app?.id, appName: app?.name,
            locale: locale.identifier)
        do {
            // ADR 0012 D75
            try await store.onQueue { store in try store.createMeeting(meeting) }
        } catch {
            await call.stop()
            await you.stop()
            return fail("the meeting was not stored: \(error)", .store, of: source)
        }
        let recording = Recording(
            id: meeting.id, appBundleID: app?.id, appName: app?.name, startedAt: startedAt)
        // ADR 0017 D51
        let dictating = takes.takesHeard
        let callFeed = AsyncStream<Feed>.makeStream()
        let youFeed = AsyncStream<Feed>.makeStream()
        if dictating > 0 { youFeed.continuation.yield(.skip(anchor)) }
        // ADR 0017 D50
        let seen: Bool = if case .found = source { true } else { false }
        let worker = hasRunningSpeakerWorker ? nil : SpeakerWorker(voices: parts.voices)
        // ADR 0016 D28
        let (kept, keeping) = AsyncStream<ShownSpeakers.Kept>.makeStream(
            bufferingPolicy: .bufferingNewest(1))
        let (wakes, waking) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let capture = Capture(
            call: call, you: you,
            marks: [.call: callFeed.continuation, .you: youFeed.continuation], wakes: waking,
            cutting: [
                startCutting(audio.call, track: .call, feed: callFeed, anchor: anchor),
                startCutting(audio.you, track: .you, feed: youFeed, anchor: anchor),
            ],
            hearing: Task { [weak self] in await self?.hearPhrases(wakes) }, speaker: worker)
        var live = Live(
            id: meeting.id, callApp: app?.id, callIsBrowser: callIsBrowser, anchor: anchor,
            locale: locale, capture: capture, keeping: keeping,
            callAppUse: seen ? .recording : .unseen,
            sinceCallSpeech: parts.clock.stopwatch(), sinceSpeech: parts.clock.stopwatch(),
            dictations: dictating)
        if let app { live.run(.watch, watch(callApp: app.id)) }
        if let worker {
            speakerWorker = worker
            live.run(.voicing, hearVoices(worker.heard, of: meeting.id, in: store))
        }
        live.run(.keeping, keepSpeakers(kept, of: meeting.id, in: store))
        live.run(.minutes, countMinutes())
        self.live = live
        isPaused = false
        minute = 0
        excerpt = MeetingExcerpt()
        people = []
        eventTitle = nil
        // ADR 0017 D51
        if dictating > 0 { excerpt.add(dictationAt: 0) }
        takes.dictating = { [weak self] in self?.dictation($0) }
        takes.meetingApp = live.callApp
        phase = .recording(recording)
        logger.notice("meeting \(meeting.id, privacy: .public) recording")
        matchAgain()
        // ADR 0017 D53
        if !seen { startQuietEnd(recording) }
        readCallWindow()
        nameLiveLines()
        return true
    }

    // ADR 0017 D25
    func know(_ words: [String]) {
        live?.words.know(words)
    }

    // ADR 0017 D25
    private func readCallWindow() {
        guard let live, !live.ending, live.jobs[.windowRead] == nil, !isPaused,
            settings.usesScreenWords, DictionaryMatcher.applies(to: live.locale),
            !live.callIsBrowser, let pid = live.callApp.flatMap(parts.process)
        else { return }
        self.live?.run(
            .windowRead,
            Task { [weak self, takes, id = live.id, started = ContinuousClock.now] in
                let words = await takes.windowWords(pid: pid)
                guard let self, useWindow(words, readFor: id) else { return }
                logger.notice(
                    "meeting \(id, privacy: .public) read \(words.names.count, privacy: .public) call window words in \((ContinuousClock.now - started).milliseconds, privacy: .public) ms"
                )
            })
    }

    // ADR 0017 D25
    @discardableResult
    func useWindow(_ words: ScreenWords, readFor meeting: UUID) -> Bool {
        guard let live, live.id == meeting else { return false }
        self.live?.jobs[.windowRead] = nil
        self.live?.readAcrossPause = false
        guard !live.readAcrossPause else {
            readCallWindow()
            return false
        }
        self.live?.words.read(words)
        return true
    }

    // ADR 0017 D19
    func pause() {
        guard case .recording(let recording) = phase, let live, !isPaused else { return }
        isPaused = true
        self.live?.readAcrossPause = live.jobs[.windowRead] != nil
        tell(.skip(parts.hostTime(.now)))
        // ADR 0017 D53
        self.live?.cancel(.end)
        logger.notice("meeting \(recording.id, privacy: .public) paused")
    }

    // ADR 0017 D19
    func resume() {
        guard case .recording(let recording) = phase, isPaused else { return }
        isPaused = false
        tell(.keep(parts.hostTime(.now)))
        logger.notice("meeting \(recording.id, privacy: .public) resumed")
        switch live?.callAppUse {
        case .left?: startGrace(ending: recording)
        // ADR 0017 D53
        case .unseen?:
            live?.sinceSpeech = parts.clock.stopwatch()
            startQuietEnd(recording)
        case .recording?, nil: break
        }
        readCallWindow()
    }

    private func tell(_ mark: Feed) {
        live?.capture.marks[.call]?.yield(mark)
        if live?.dictations == 0 { live?.capture.marks[.you]?.yield(mark) }
    }

    // ADR 0017 D21
    func mark() async {
        guard canMark, case .recording(let recording) = phase, let live, let store else { return }
        let at = Self.seconds(parts.hostTime(.now), since: live.anchor)
        let shown = minute
        do {
            // ADR 0012 D75
            try await store.onQueue { store in
                try store.addBookmark(at: max(at, 0), to: recording.id)
            }
        } catch {
            logger.error("meeting \(recording.id, privacy: .public) mark not stored: \(error)")
            return
        }
        guard self.live?.id == recording.id else { return }
        excerpt.mark(at: at)
        markedMinute = shown
        self.live?.run(
            .tag,
            Task { [weak self, clock = parts.clock] in
                try? await clock.sleep(for: Self.tagHold)
                guard !Task.isCancelled else { return }
                self?.markedMinute = nil
            })
    }

    // ADR 0017 D20
    private func countMinutes() -> Task<Void, Never> {
        Task { [weak self, clock = parts.clock] in
            while (try? await clock.sleep(for: .seconds(60))) != nil, let self {
                minute += 1
                readCallWindow()
            }
        }
    }

    // ADR 0017 D13
    func stop(ending: MeetingRecord.Ending? = nil) async {
        guard case .recording(let recording) = phase, let capture = live?.capture else { return }
        phase = .stopping(recording)
        let sinceStop = parts.clock.stopwatch()
        live?.cancel(.minutes, .tag, .end, .watch, .grantCheck, .voicing)
        live?.ending = true
        markedMinute = nil
        // ADR 0001 D75
        await takes.line.endingMeeting {
            await capture.stop()
            await capture.hearing.value
        }
        for task in capture.cutting { await task.value }
        // ADR 0017 D26
        if let naming = live?.jobs[.naming] {
            _ = await Deadline.first(
                of: { await naming.value }, within: max(.zero, Self.namingWait - sinceStop()),
                on: parts.clock)
            naming.cancel()
        }
        // ADR 0016 D28
        live?.keeping.finish()
        await live?.jobs[.keeping]?.value
        guard live?.id == recording.id else { return }
        let callIsBrowser = live?.callIsBrowser == true
        let event = eventContext
        live = nil
        takes.dictating = nil
        takes.meetingApp = nil
        callHearing = .waiting
        people = []
        // ADR 0017 D22
        excerpt = MeetingExcerpt()
        var saved: SavedMeeting?
        if let store {
            do {
                // ADR 0017 D44
                let call =
                    callIsBrowser
                    ? meet.record(from: recording.startedAt, to: AppClock.now) : nil
                logMeet(call, of: recording)
                let marks = call.map {
                    MeetMarks($0, since: recording.startedAt, now: AppClock.now)
                }
                if let call, let marks { await Self.keep(call, marks, of: recording.id, in: store) }
                try await sort(
                    recording, with: capture.speaker, marks: marks,
                    // ADR 0017 D55
                    invited: SpeakerNameOrder.invited(event?.invited, meet: call),
                    // ADR 0017 D72
                    invites: event?.invites, ending: ending, in: store)
            } catch {
                capture.speaker?.cancel()
                logger.error("meeting \(recording.id, privacy: .public) end not stored: \(error)")
            }
            saved = await Self.saved(recording.id, in: store)
        }
        guard self.recording?.id == recording.id else { return }
        isPaused = false
        eventTitle = nil
        phase = .idle
        logger.notice("meeting \(recording.id, privacy: .public) ended")
        ended?(recording.id)
        if let saved { self.saved?(saved) }
    }

    // ADR 0016 D16
    private func sort(
        _ recording: Recording, with worker: SpeakerWorker?, marks: MeetMarks?,
        invited: String?, invites: InviteList?, ending: MeetingRecord.Ending?, in store: TakeStore
    ) async throws {
        let speaker = worker?.canFinish == true ? worker : nil
        if speaker == nil {
            // ADR 0016 D29
            unsorted(recording.id, worker.map { $0.unsorted ?? .failed } ?? .busy)
        }
        // ADR 0016 D16
        let sorts =
            speaker != nil || Self.canName(from: marks, invited: invited, invites: invites)
        let deadline = parts.clock.deadline(after: SpeakerWorker.finishBudget)
        let endedAt = AppClock.now
        do {
            // ADR 0012 D75
            try await store.onQueue { store in
                try store.endMeeting(
                    id: recording.id, at: endedAt, state: sorts ? .sorting : .ready, ending: ending)
            }
        } catch {
            guard sorts else { throw error }
            speaker?.cancel()
            guard phase == .stopping(recording) else { return }
            logger.error("meeting \(recording.id, privacy: .public) sorting not stored: \(error)")
            // ADR 0012 D75
            try await store.onQueue { store in
                try store.finishUnsortedRecording(recording.id, at: endedAt)
            }
            return
        }
        guard sorts, phase == .stopping(recording) else { return }
        phase = .sorting(recording)
        let sorting = await speaker?.awaitSorting(until: deadline)
        guard phase == .sorting(recording) else { return }
        if let speaker, sorting == nil {
            // ADR 0016 D29
            unsorted(recording.id, speaker.unsorted ?? .failed)
        }
        await Self.completeSorting(
            of: recording.id, with: sorting, marks: marks, invited: invited, invites: invites,
            in: store)
    }

    // ADR 0016 D29
    private func unsorted(_ meeting: UUID, _ why: SpeakerWorker.Unsorted) {
        logger.error(
            "meeting \(meeting, privacy: .public) call lines not sorted into speakers: \(why.rawValue, privacy: .public)"
        )
    }

    private func edit(_ change: (inout MeetingExcerpt) -> Bool) {
        var edited = excerpt
        if change(&edited) { excerpt = edited }
    }

    // ADR 0017 D55
    private func offerCalendar(of recording: Recording) {
        guard let live, live.id == recording.id else { return }
        let call =
            live.callIsBrowser ? meet.record(from: recording.startedAt, to: AppClock.now) : nil
        edit { $0.invite(SpeakerNameOrder.invited(eventContext?.invited, meet: call)) }
    }

    // ADR 0017 D45
    private func nameLiveLines() {
        let now = AppClock.now
        guard case .recording(let recording) = phase, live?.callIsBrowser == true,
            let call = meet.record(from: recording.startedAt, to: now)
        else { return }
        let roster = call.roster.filter { $0 != MeetingConversation.you }
        if roster != people { people = roster }
        offerCalendar(of: recording)
        guard !call.turns.isEmpty else { return }
        edit { $0.name(by: MeetMarks(call, since: recording.startedAt, now: now)) }
    }

    // ADR 0016 D25
    private func hearVoices(
        _ heard: AsyncStream<LiveVoices>, of meeting: UUID, in store: TakeStore
    ) -> Task<Void, Never> {
        Task { [weak self] in
            // ADR 0016 D26
            // ADR 0012 D75
            let voiceprints = try? await store.onQueue { store in Self.voiceprints(in: store) }
            if let self, live?.id == meeting { live?.voiceprints = voiceprints ?? [] }
            for await voices in heard {
                guard let self, live?.id == meeting else { return }
                live?.voices = voices
                labelLiveLines()
            }
        }
    }

    // ADR 0016 D28
    private func keepShownSpeakers() {
        guard let live else { return }
        let shown = excerpt.shown
        guard shown != live.shown else { return }
        var ids = live.shownIDs
        let kept = shown.kept(&ids, reading: (live.kept?.reading ?? 0) + 1)
        self.live?.shown = shown
        self.live?.shownIDs = ids
        self.live?.kept = kept
        live.keeping.yield(kept)
    }

    // ADR 0016 D28
    private func keepSpeakers(
        _ kept: AsyncStream<ShownSpeakers.Kept>, of meeting: UUID, in store: TakeStore
    ) -> Task<Void, Never> {
        Task { [weak self] in
            for await speakers in kept {
                do {
                    // ADR 0012 D75
                    try await store.onQueue { store in
                        try Self.keepLive(speakers, of: meeting, in: store)
                    }
                    self?.speakersKept += 1
                } catch {
                    Logger.app.error(
                        "meeting \(meeting, privacy: .public) live speakers not stored: \(error)")
                }
            }
        }
    }

    // ADR 0016 D25
    private func labelLiveLines() {
        guard let live, let voices = live.voices else { return }
        edit { $0.label(by: voices, voiceprints: live.voiceprints) }
    }

    // ADR 0016 D25
    private func offerSettledSilence() {
        guard let live, let speaker = live.capture.speaker else { return }
        let through = min(live.phrases[.call]?.take.unsettled ?? .infinity, live.callSettled)
        guard through.isFinite, through >= live.offeredThrough + Self.silenceStep else { return }
        speaker.offer(
            PieceQueue.Piece(track: .call, start: through, samples: [], duration: 0, level: 0))
        self.live?.offeredThrough = through
    }

    // ADR 0017 D44
    private func logMeet(_ meet: MeetSignals?, of recording: Recording) {
        guard let meet else {
            logger.notice("meeting \(recording.id, privacy: .public) has no Meet record")
            return
        }
        logger.notice(
            "meeting \(recording.id, privacy: .public) has a Meet record with \(meet.everyone.count, privacy: .public) names and \(meet.turns.count, privacy: .public) speaking marks"
        )
    }

    // ADR 0017 D14
    func drainAtQuit() -> Task<Void, Never>? {
        guard let capture = live?.capture, let stopping = live?.ending else { return nil }
        live?.ending = true
        live?.cancel(.watch, .end, .grantCheck)
        let drained = Task {
            // ADR 0001 D75
            await takes.line.endingMeeting {
                if !stopping { await capture.stop() }
                await capture.hearing.value
            }
        }
        return Task { [clock = parts.clock] in
            _ = await Deadline.first(
                of: { await drained.value }, within: Self.quitDrain, on: clock)
        }
    }

    // ADR 0017 D14
    func endAtQuit() {
        speakerWorker?.cancel()
        guard let recording else { return }
        guard var live else {
            phase = .idle
            return
        }
        live.keeping.finish()
        for task in live.capture.cutting + [live.capture.hearing] + live.jobs.values {
            task.cancel()
        }
        let held = live.merger.finish()
        let left = unheard
        self.live = nil
        takes.dictating = nil
        takes.meetingApp = nil
        isPaused = false
        callHearing = .waiting
        markedMinute = nil
        phase = .idle
        Task { [call = live.capture.call, you = live.capture.you] in
            await call.stop()
            await you.stop()
        }
        guard let store else { return }
        // ADR 0016 D28
        if let kept = live.kept {
            do {
                try Self.keepLive(kept, of: recording.id, in: store)
            } catch {
                logger.error(
                    "meeting \(recording.id, privacy: .public) live speakers not stored at quit: \(error)"
                )
            }
        }
        do {
            try Self.append(held, to: recording.id, in: store)
            try store.endMeeting(id: recording.id, at: AppClock.now, state: .interrupted)
            logger.notice(
                "meeting \(recording.id, privacy: .public) ended at quit, \(left, format: .fixed(precision: 1), privacy: .public) s unheard"
            )
        } catch {
            logger.error("meeting \(recording.id, privacy: .public) not ended at quit: \(error)")
        }
    }

    // ADR 0017 D60
    var eventContext: MeetingEventContext? {
        guard let event = live?.event else { return nil }
        if let id = event.calendarID, settings.calendarsOff.contains(id) { return nil }
        return event.context
    }

    // ADR 0017 D60
    private func useEvent() {
        guard let recording, live?.event != nil else { return }
        know(eventContext?.knownNames ?? [])
        offerCalendar(of: recording)
    }

    // ADR 0017 D29
    func calendarAccess() async -> CalendarAccess {
        await parts.calendar.access()
    }

    // ADR 0017 D30
    func askForCalendar() async -> CalendarAccess {
        let access = await parts.calendar.requestAccess()
        if access == .granted { matchAgain() }
        return access
    }

    // ADR 0017 D30
    // ADR 0017 D60
    func matchAgain() {
        guard case .recording(let recording) = phase, live?.event == nil else { return }
        live?.run(.naming, Task { [weak self] in await self?.nameFromCalendar(recording) })
    }

    // ADR 0017 D26
    private func nameFromCalendar(_ recording: Recording) async {
        guard await parts.calendar.access() == .granted, !Task.isCancelled else { return }
        let events = await parts.calendar.events(
            from: recording.startedAt,
            to: recording.startedAt.addingTimeInterval(EventMatch.lead + 60),
            off: settings.calendarsOff)
        // ADR 0017 D60
        guard !Task.isCancelled, live?.id == recording.id else { return }
        // ADR 0017 D50
        let inBrowser = live?.callIsBrowser == true
        // ADR 0017 D60
        let off = settings.calendarsOff
        guard
            let event = EventMatch.event(
                recordingAt: recording.startedAt, in: recording.appBundleID,
                isBrowser: inBrowser, among: events.filter { !$0.isOff(off) })
        else {
            logger.notice("meeting \(recording.id, privacy: .public) is no calendar event")
            return
        }
        let context = MeetingEventContext(
            event, callApp: recording.appBundleID, isBrowser: inBrowser)
        // ADR 0017 D28
        live?.event = (context: context, calendarID: event.calendarID)
        useEvent()
        // ADR 0017 D31
        logger.notice(
            "meeting \(recording.id, privacy: .public) is a calendar event with \(context.people.count, privacy: .public) people and \(context.companies.count, privacy: .public) companies"
        )
        guard let title = context.title, let store else { return }
        do {
            // ADR 0012 D75
            let titled = try await store.onQueue { store in
                try store.titleUntitledMeeting(id: recording.id, title)
            }
            guard titled else {
                logger.notice("meeting \(recording.id, privacy: .public) keeps its own title")
                return
            }
            if self.recording?.id == recording.id { eventTitle = title }
        } catch {
            logger.error("meeting \(recording.id, privacy: .public) title not stored: \(error)")
        }
    }

    private func fail(_ reason: String, _ failure: StartFailure, of source: Source) -> Bool {
        logger.error("meeting not started: \(reason)")
        failed = Failed(failure: failure, source: source)
        phase = .idle
        return false
    }

    // ADR 0017 D15
    private func dictation(_ edge: TakeCoordinator.Dictation) {
        guard let live else { return }
        switch edge {
        case .began(let pressed):
            // ADR 0017 D23
            takeBegins?()
            self.live?.dictations = live.dictations + 1
            guard live.dictations == 0, !isPaused else { return }
            let start = parts.hostTime(pressed)
            live.capture.marks[.you]?.yield(.skip(start))
            excerpt.add(dictationAt: Self.seconds(start, since: live.anchor))
        case .ended(let stopped):
            guard live.dictations > 0 else { return }
            let open = live.dictations - 1
            self.live?.dictations = open
            // ADR 0017 D19
            if open == 0, !isPaused {
                live.capture.marks[.you]?.yield(.keep(parts.hostTime(stopped)))
            }
        }
    }

    private func startCutting(
        _ audio: AsyncStream<CapturedBuffer>, track: Track,
        feed: (stream: AsyncStream<Feed>, continuation: AsyncStream<Feed>.Continuation),
        anchor: UInt64
    ) -> Task<Void, Never> {
        Task { [weak self] in
            let (cuts, sink) = AsyncStream<Cut>.makeStream()
            async let cutting: Void = Self.cut(
                audio, feed: feed, track: track, anchor: anchor, into: sink)
            for await cut in cuts {
                self?.received(cut, from: track)
            }
            await cutting
            self?.trackEnded(track)
        }
    }

    private func received(_ cut: Cut, from track: Track) {
        guard let anchor = live?.anchor, let wakes = live?.capture.wakes,
            var phrases = live?.phrases.removeValue(forKey: track)
        else { return }
        // ADR 0017 D53
        if cut.spoke { live?.sinceSpeech = parts.clock.stopwatch() }
        if track == .call {
            live?.callSettled = cut.settled
            if let change = cut.hearing { hearing(change) }
            // ADR 0017 D10
            if cut.spoke {
                live?.sinceCallSpeech = parts.clock.stopwatch()
                if case .left? = live?.callAppUse, live?.jobs[.end] != nil,
                    case .recording(let recording) = phase
                {
                    startGrace(ending: recording)
                }
            }
        }
        for event in cut.events {
            switch event {
            case .audio(let start, let samples):
                phrases.take.add(samples, at: Self.seconds(start, since: anchor))
            case .opened(let start):
                phrases.open = phrases.take.open(at: Self.seconds(start, since: anchor))
            case .ended(let end, let level):
                phrases.take.end(at: Self.seconds(end, since: anchor))
                if let open = phrases.open { phrases.levels[open] = level }
                phrases.open = nil
            case .cut(let start):
                phrases.take.cut(at: Self.seconds(start, since: anchor))
                phrases.open = nil
            }
        }
        if let open = phrases.open, let level = cut.level { phrases.levels[open] = level }
        // ADR 0017 D2
        let dropped = phrases.take.hold(atMost: Self.heldLimit)
        phrases.forgetLevels()
        live?.phrases[track] = phrases
        if dropped > 0 {
            logger.error(
                "meeting audio over \(Self.heldLimit, privacy: .public) s, dropped \(dropped, format: .fixed(precision: 1), privacy: .public) s unheard"
            )
        }
        wakes.yield()
    }

    func openAudioSettings() {
        parts.open(Self.audioSettings)
    }

    // ADR 0017 D52
    func openMicrophoneSettings() {
        parts.open(Self.microphoneSettings)
    }

    // ADR 0017 D46
    private func hearing(_ change: ZeroRun.Change) {
        guard let live else { return }
        switch change {
        case .sounding:
            if callHearing == .unheard {
                logger.notice("meeting \(live.id, privacy: .public) hears the call again")
            }
            self.live?.cancel(.grantCheck)
            callHearing = .heard
        case .silent:
            guard !live.ending, case .recording = phase, callHearing == .waiting else { return }
            callHearing = .checking
            self.live?.run(
                .grantCheck,
                Task { [weak self, parts, limit = Self.grantCheckLimit, id = live.id] in
                    let allowed = await Deadline.first(
                        of: parts.systemAudio, within: limit, on: parts.clock)
                    self?.checked(allowed ?? nil, for: id)
                })
        }
    }

    private func checked(_ allowed: Bool?, for meeting: UUID) {
        guard live?.id == meeting, callHearing == .checking else { return }
        logger.notice(
            "meeting \(meeting, privacy: .public) call silent, system audio allowed: \(allowed.map(String.init) ?? "unknown", privacy: .public)"
        )
        callHearing = allowed == false ? .unheard : .quiet
    }

    private func trackEnded(_ track: Track) {
        guard let live else { return }
        let open = live.tracksOpen - 1
        self.live?.tracksOpen = open
        // ADR 0002 D185
        self.live?.phrases[track]?.take.finish()
        if track == .call { self.live?.callSettled = .infinity }
        live.capture.wakes.yield()
        guard !live.ending else { return }
        logger.error(
            "meeting \(live.id, privacy: .public) \(track.rawValue, privacy: .public) track ended early"
        )
        if open == 0 {
            Task { await stop() }
        }
    }

    private func watch(callApp bundleID: String) -> Task<Void, Never> {
        let changes = parts.inputUse.changes()
        return Task { [weak self] in
            for await use in changes {
                self?.callApp(
                    isRecording: use.recording.contains(bundleID),
                    isPlaying: use.playing.contains(bundleID))
            }
        }
    }

    // ADR 0017 D10
    private func callApp(isRecording: Bool, isPlaying: Bool) {
        // ADR 0017 D50
        guard case .recording(let recording) = phase, let was = live?.callAppUse,
            was != .unseen || isRecording
        else { return }
        guard !isRecording else {
            if was == .unseen {
                logger.notice(
                    "meeting \(recording.id, privacy: .public) call app took the microphone")
            } else if live?.jobs[.end] != nil {
                logger.notice(
                    "meeting \(recording.id, privacy: .public) call app uses the microphone again")
            }
            live?.callAppUse = .recording
            live?.cancel(.end)
            return
        }
        if was == .recording {
            logger.notice("meeting \(recording.id, privacy: .public) call app left the microphone")
        }
        live?.callAppUse = .left(playing: isPlaying)
        // ADR 0017 D19
        guard !isPaused else { return }
        let playingChanged = was == .left(playing: !isPlaying)
        if live?.jobs[.end] == nil
            || playingChanged && (live?.endHeld == true || playingHold() > .zero)
        {
            startGrace(ending: recording)
        }
    }

    // ADR 0017 D10
    private func playingHold() -> Duration {
        guard let live, live.callAppUse == .left(playing: true) else { return .zero }
        return max(.zero, Self.playingHeardWithin - live.sinceCallSpeech())
    }

    private func startGrace(ending recording: Recording) {
        let hold = playingHold()
        live?.endHeld = hold > .zero
        live?.run(
            .end,
            Task { [weak self, clock = parts.clock] in
                try? await clock.sleep(for: hold + Self.endGrace)
                guard !Task.isCancelled, let self else { return }
                live?.jobs[.end] = nil
                logger.notice(
                    "meeting \(recording.id, privacy: .public) ends: the call app left the microphone and the call went quiet"
                )
                await stop()
            })
    }

    // ADR 0017 D53
    private func startQuietEnd(_ recording: Recording) {
        live?.run(
            .end,
            Task { [weak self, clock = parts.clock] in
                while let left = self?.quietLeft, left > .zero {
                    guard (try? await clock.sleep(for: left)) != nil else { return }
                }
                guard !Task.isCancelled, let self else { return }
                live?.jobs[.end] = nil
                logger.notice(
                    "meeting \(recording.id, privacy: .public) ends: no one spoke for 15 minutes")
                await stop(ending: .quiet)
            })
    }

    private var quietLeft: Duration? {
        guard let live, !Task.isCancelled else { return nil }
        return Self.quietEnd - live.sinceSpeech()
    }

    // ADR 0017 D16
    private func hearPhrases(_ wakes: AsyncStream<Void>) async {
        var wakes = wakes.makeAsyncIterator()
        var engineWaits = false
        while let id = live?.id {
            await store(settled(), in: id)
            offerSettledSilence()
            if !engineWaits, let (track, window) = nextWindow() {
                let outcome =
                    window.samples.isEmpty && window.kind == .last
                    ? .heard(HeardPiece(words: [])) : await takes.line.hear(piece: window.samples)
                guard live?.id == id else { return }
                switch outcome {
                case .heard(let heard):
                    guard let segment = live?.phrases[track]?.take.heard(heard, in: window)
                    else { break }
                    let made = line(from: segment, of: track)
                    let level = live?.phrases[track]?.levels[segment.phrase] ?? 0
                    live?.phrases[track]?.forgetLevels()
                    await store(made, in: id)
                    // ADR 0016 D14
                    if track == .call, live?.id == id {
                        let piece = Self.voice(of: segment, in: window, level: level)
                        live?.capture.speaker?.offer(piece)
                        let through = max(live?.offeredThrough ?? 0, piece.end)
                        live?.offeredThrough = through
                    }
                // ADR 0017 D3
                case .busy:
                    await recognizerFree()
                case .preparing:
                    engineWaits = !(await takes.line.piecesReady())
                // ADR 0001 D74
                case .stuck:
                    engineWaits = true
                case .failed(let reason):
                    let lost = live?.phrases[track]?.take.drop(window) ?? 0
                    live?.phrases[track]?.forgetLevels()
                    logger.error(
                        "meeting \(id, privacy: .public) phrase not heard, \(lost, format: .fixed(precision: 1), privacy: .public) s lost: \(reason)"
                    )
                }
                continue
            }
            if live?.ending == true, live?.tracksOpen == 0 {
                lose(of: id)
                await store(live?.merger.finish() ?? [], in: id)
                return
            }
            guard await wakes.next() != nil else { return }
            engineWaits = false
        }
    }

    // ADR 0017 D1
    private func nextWindow() -> (Track, TrackTake.Window)? {
        let due = live?.phrases.filter(\.value.take.isDue).min {
            ($0.value.take.unsettled ?? .infinity) < ($1.value.take.unsettled ?? .infinity)
        }
        guard let (track, phrases) = due, let window = phrases.take.next else { return nil }
        return (track, window)
    }

    nonisolated static func voice(
        of segment: TrackTake.Segment, in window: TrackTake.Window, level: Float
    ) -> PieceQueue.Piece {
        let rate = TrackTake.sampleRate
        let first = max(Int(((segment.start - window.start) * rate).rounded()), 0)
        let last = min(Int(((segment.end - window.start) * rate).rounded()), window.samples.count)
        let samples = first < last ? Array(window.samples[first..<last]) : []
        return PieceQueue.Piece(
            track: .call, start: segment.start, samples: samples,
            duration: Double(samples.count) / rate, level: level)
    }

    var unheard: Double {
        live?.phrases.values.reduce(0) { $0 + $1.take.unheard } ?? 0
    }

    var levelsHeld: Int {
        live?.phrases.values.reduce(0) { $0 + $1.levels.count } ?? 0
    }

    var hasWindowDue: Bool {
        live?.phrases.values.contains { $0.take.isDue } == true
    }

    var readsCallWindow: Bool {
        live?.jobs[.windowRead] != nil
    }

    // ADR 0017 D13
    private func lose(of meeting: UUID) {
        let left = unheard
        guard left > 0 else { return }
        logger.error(
            "meeting \(meeting, privacy: .public) ended with \(left, format: .fixed(precision: 1), privacy: .public) s unheard; no engine can hear them"
        )
    }

    private func recognizerFree() async {
        let takes = takes
        for await holder in Observations({ takes.line.recognizerHolder }) where holder == .nobody {
            return
        }
    }

    private func settled() -> [HeardLine] {
        guard let live else { return [] }
        let unsettled = live.phrases[.call]?.take.unsettled ?? .infinity
        return self.live?.merger.callHeard(through: min(unsettled, live.callSettled)) ?? []
    }

    private func line(from segment: TrackTake.Segment, of track: Track) -> [HeardLine] {
        guard let live, !segment.words.isEmpty else { return [] }
        let rules = takes.textRules
        let dictionary = rules.lineDictionary(
            locale: live.locale, screen: live.words.screen(usingWindow: settings.usesScreenWords),
            reusing: live.dictionary)
        self.live?.dictionary = dictionary
        let text = rules.line(segment.text, dictionary: dictionary, meeting: live.id)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return []
        }
        let line = HeardLine(
            track: track, start: segment.start, end: segment.end,
            words: segment.words.map {
                HeardLine.Word(text: $0.text, start: $0.start, end: $0.end)
            },
            text: text, level: live.phrases[track]?.levels[segment.phrase] ?? 0,
            phrase: segment.phrase)
        let onSpeakers = track == .you && parts.route() == .speakers
        return self.live?.merger.add(line, onSpeakers: onSpeakers) ?? []
    }

    private func store(_ lines: [HeardLine], in meeting: UUID) async {
        guard let store, !lines.isEmpty else { return }
        do {
            // ADR 0012 D75
            let stored = try await store.onQueue { store in
                try Self.append(lines, to: meeting, in: store)
            }
            linesStored += lines.count
            if live?.id == meeting {
                excerpt.add(lines, stored: stored)
                nameLiveLines()
                labelLiveLines()
            }
        } catch {
            logger.error("meeting \(meeting, privacy: .public) lines not stored: \(error)")
        }
    }
}

extension MeetingCoordinator {
    // ADR 0017 D17
    @concurrent
    nonisolated static func cut(
        _ audio: AsyncStream<CapturedBuffer>,
        feed: (stream: AsyncStream<Feed>, continuation: AsyncStream<Feed>.Continuation),
        track: Track, anchor: UInt64, into sink: AsyncStream<Cut>.Continuation
    ) async {
        await withDiscardingTaskGroup { group in
            group.addTask {
                for await buffer in audio {
                    feed.continuation.yield(.audio(buffer))
                }
                feed.continuation.yield(.ended)
            }
            var cutter = PhraseCutter()
            var run = ZeroRun()
            var pending: [PhraseCutter.Event] = []
            var held = 0
            var told = -Double.infinity
            var toldSpeech = -Double.infinity
            for await event in feed.stream {
                var hearing: ZeroRun.Change?
                switch event {
                case .audio(let buffer):
                    // ADR 0017 D46
                    if track == .call { hearing = run.add(buffer.buffer) }
                    for found in cutter.add(buffer) {
                        if case .audio(_, let samples) = found { held += samples.count }
                        pending.append(found)
                    }
                case .skip(let time):
                    pending += cutter.skip(from: time)
                case .keep(let time):
                    cutter.keep(from: time)
                    continue
                case .ended:
                    pending += cutter.finish()
                    sink.yield(Cut(events: pending, settled: .infinity, spoke: false, level: nil))
                    feed.continuation.finish()
                    continue
                }
                let settled = cutter.settled.map { seconds($0, since: anchor) } ?? told
                let speech = cutter.lastSpeech.map { seconds($0, since: anchor) }
                let spoke = speech.map { $0 - toldSpeech >= progressStep } ?? false
                // ADR 0017 D17
                let marks = pending.contains { if case .audio = $0 { false } else { true } }
                if marks || Double(held) / PhraseCutter.sampleRate >= progressStep
                    || settled - told >= progressStep || spoke || hearing != nil
                {
                    sink.yield(
                        Cut(
                            events: pending, settled: settled, spoke: spoke,
                            level: cutter.openLevel, hearing: hearing))
                    pending = []
                    held = 0
                    told = settled
                }
                if spoke, let speech {
                    toldSpeech = speech
                }
            }
            group.cancelAll()
        }
        sink.finish()
    }

    nonisolated static func seconds(_ hostTime: UInt64, since anchor: UInt64) -> Double {
        AVAudioTime.seconds(forHostTime: hostTime) - AVAudioTime.seconds(forHostTime: anchor)
    }

    // ADR 0011 D386
    private nonisolated static func saved(
        _ meeting: UUID, in store: TakeStore
    ) async -> SavedMeeting? {
        do {
            // ADR 0012 D75
            return try await store.onQueue { store -> SavedMeeting? in
                guard let record = try store.meetingRecord(id: meeting), record.state == .ready,
                    let endedAt = record.endedAt
                else { return nil }
                return SavedMeeting(
                    id: meeting, duration: endedAt.timeIntervalSince(record.startedAt),
                    marks: try store.bookmarks(of: meeting).count, ending: record.ending)
            }
        } catch {
            Logger.app.error("meeting \(meeting, privacy: .public) not read back: \(error)")
            return nil
        }
    }

    // ADR 0016 D28
    private nonisolated static func keepLive(
        _ kept: ShownSpeakers.Kept, of meeting: UUID, in store: TakeStore
    ) throws {
        try store.keepLiveSpeakers(
            of: meeting, reading: kept.reading, speakers: kept.speakers, lines: kept.lines)
    }

    @discardableResult
    private nonisolated static func append(
        _ lines: [HeardLine], to meeting: UUID, in store: TakeStore
    ) throws -> [Int64] {
        try lines.map { line in
            try store.appendLine(
                to: meeting, track: line.track == .you ? .you : .call, start: line.start,
                end: line.end, heard: line.heard, text: line.text,
                words: line.words.map {
                    MeetingWord(text: $0.text, start: $0.start, end: $0.end)
                })
        }
    }
}
