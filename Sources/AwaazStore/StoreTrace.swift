import Darwin
import Synchronization

package enum StoreTrace {
    package enum Trial: Int, Sendable {
        case plain, pausing, bulk, bulkPausing
    }

    package struct Span: Sendable {
        package let isMain: Bool
        package let qos: UInt32
        package let asked: ContinuousClock.Instant
        package let got: ContinuousClock.Instant
        package let ended: ContinuousClock.Instant
    }

    package struct Save: Sendable {
        package let asked: ContinuousClock.Instant
        package let began: ContinuousClock.Instant
        package let inserted: ContinuousClock.Instant
        package let wrote: ContinuousClock.Instant
        package let ended: ContinuousClock.Instant
    }

    private static let trialValue = Atomic(Trial.bulk.rawValue)
    private static let isOn = Atomic(false)
    private static let spans = Mutex<[Span]>([])
    private static let saves = Mutex<[Save]>([])

    package static var trial: Trial {
        get { Trial(rawValue: trialValue.load(ordering: .relaxed)) ?? .bulk }
        set { trialValue.store(newValue.rawValue, ordering: .relaxed) }
    }

    package static func start() {
        spans.withLock { $0 = [] }
        walkEnd.withLock { $0 = nil }
        saves.withLock { $0 = [] }
        isOn.store(true, ordering: .relaxed)
    }

    private static let walkEnd = Mutex<ContinuousClock.Instant?>(nil)

    static func walked() {
        walkEnd.withLock { $0 = .now }
    }

    package static func pause() {
        isOn.store(false, ordering: .relaxed)
    }

    package static func stop() -> (
        spans: [Span], saves: [Save], walked: ContinuousClock.Instant?
    ) {
        isOn.store(false, ordering: .relaxed)
        return (spans.withLock { $0 }, saves.withLock { $0 }, walkEnd.withLock { $0 })
    }

    static func note(asked: ContinuousClock.Instant, got: ContinuousClock.Instant) {
        guard isOn.load(ordering: .relaxed) else { return }
        let span = Span(
            isMain: pthread_main_np() == 1, qos: qos_class_self().rawValue, asked: asked, got: got,
            ended: ContinuousClock.now)
        spans.withLock { $0.append(span) }
    }

    static func note(_ save: Save) {
        guard isOn.load(ordering: .relaxed) else { return }
        saves.withLock { $0.append(save) }
    }
}
