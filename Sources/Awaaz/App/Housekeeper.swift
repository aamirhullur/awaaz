import AwaazStore
import Observation

// ADR 0007 D124
@Observable
final class Housekeeper {
    static let quiet: Duration = .seconds(30)
    static let patience: Duration = .seconds(1800)

    @ObservationIgnored var takesHold: () -> Bool = { false }
    @ObservationIgnored var appInUse: () -> Bool = { false }
    @ObservationIgnored var removed: () -> Void = {}
    @ObservationIgnored private(set) var work: Task<Void, Never>?
    @ObservationIgnored private let gate = HousekeepingGate()
    @ObservationIgnored private let clock: any Clock<Duration>
    @ObservationIgnored private var following: Task<Void, Never>?
    @ObservationIgnored private var settling: Task<Void, Never>?
    @ObservationIgnored private var waiting: Task<Void, Never>?
    private var isPatient = true

    init(clock: any Clock<Duration> = ContinuousClock()) {
        self.clock = clock
    }

    isolated deinit { stop() }

    private var isFree: Bool {
        !takesHold() && !(isPatient && appInUse())
    }

    func keep(_ store: TakeStore) {
        waiting = Task { [weak self, clock] in
            try? await clock.sleep(for: Self.patience)
            guard !Task.isCancelled else { return }
            self?.isPatient = false
        }
        let free = Observations { [weak self] in self?.isFree ?? false }
        following = Task { [weak self] in
            for await isFree in free {
                self?.settle(store, isFree: isFree)
            }
        }
    }

    func stop() {
        gate.stop()
        for task in [following, settling, waiting] { task?.cancel() }
    }

    private func settle(_ store: TakeStore, isFree: Bool) {
        settling?.cancel()
        guard isFree else {
            gate.hold()
            return
        }
        let wait = isPatient ? Self.quiet : .zero
        settling = Task { [weak self, clock] in
            try? await clock.sleep(for: wait)
            guard !Task.isCancelled else { return }
            self?.goOn(store)
        }
    }

    private func goOn(_ store: TakeStore) {
        gate.open()
        guard work == nil else { return }
        let housekeeping = store.startHousekeeping(through: gate)
        work = Task { [weak self] in
            let count = await housekeeping.value
            guard let self else { return }
            stop()
            if count > 0 { removed() }
        }
    }
}
