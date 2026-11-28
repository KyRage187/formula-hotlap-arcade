import Foundation
#if canImport(simd) && !HOTLAP_PORTABLE_SIMD
import simd
#endif

struct TrainingLiveDriver: Identifiable {
    let id: Int
    let x, y, heading: Double
    let sector, impacts: Int
    let time: Double?
    let done: Bool
}

struct TrainingLiveFrame {
    let generation: Int
    let elapsed: Double
    let drivers: [TrainingLiveDriver]
}

enum TrainingSpeed: Int, CaseIterable {
    case normal = 1
    case double = 2
    case quadruple = 4
}

enum TrainingGenerationEndReason: String, Codable {
    case allDone
    case timeLimit
    case early
}

final class TrainingRunControl: @unchecked Sendable {
    enum TickPermission { case run, advance, stop }

    private let condition = NSCondition()
    private var paused = false
    private var stopped = false
    private var speed: TrainingSpeed
    private var openGeneration: Int?
    private var advanceRequested = false
    private var generationLimit: Int?

    init(speed: TrainingSpeed = .normal) {
        self.speed = speed
    }

    var isStopped: Bool { condition.withLock { stopped } }

    func setPaused(_ value: Bool) {
        condition.withLock {
            paused = value
            condition.broadcast()
        }
    }

    func stop() {
        condition.withLock {
            stopped = true
            condition.broadcast()
        }
    }

    func setSpeed(_ value: TrainingSpeed) {
        condition.withLock {
            speed = value
            condition.broadcast()
        }
    }

    func beginGeneration(_ index: Int) -> Bool {
        condition.withLock {
            guard !stopped else { return false }
            openGeneration = index
            advanceRequested = false
            return true
        }
    }

    func canAdvance(_ index: Int) -> Bool {
        condition.withLock { !stopped && openGeneration == index && !advanceRequested }
    }

    @discardableResult
    func advance(_ index: Int) -> Bool {
        condition.withLock {
            guard !stopped, openGeneration == index, !advanceRequested else { return false }
            advanceRequested = true
            condition.broadcast()
            return true
        }
    }

    func setGenerationLimit(_ value: Int?, during index: Int) -> Bool {
        condition.withLock {
            guard !stopped, openGeneration == index, !advanceRequested, (value ?? index) >= index else {
                return false
            }
            generationLimit = value
            return true
        }
    }

    func closeGeneration(_ index: Int) -> (advanceRequested: Bool, limitReached: Bool)? {
        condition.withLock {
            guard !stopped, openGeneration == index else { return nil }
            openGeneration = nil
            return (advanceRequested, generationLimit == index)
        }
    }

    func waitForTick(after lastTick: UInt64?) -> TickPermission {
        condition.withLock {
            while !stopped {
                if advanceRequested { return .advance }
                if paused {
                    condition.wait()
                    continue
                }
                guard let lastTick else { return .run }
                let deadline = lastTick + 1_000_000_000 / UInt64(TrainingSimulation.rate * speed.rawValue)
                let now = DispatchTime.now().uptimeNanoseconds
                if now >= deadline { return .run }
                _ = condition.wait(until: Date(timeIntervalSinceNow: Double(deadline - now) / 1e9))
            }
            return .stop
        }
    }

    func wait(until deadline: UInt64, ignoringPause: Bool = false) -> Bool {
        condition.withLock {
            while !stopped {
                if paused && !ignoringPause {
                    condition.wait()
                } else {
                    let now = DispatchTime.now().uptimeNanoseconds
                    if now >= deadline { return true }
                    _ = condition.wait(until: Date(timeIntervalSinceNow: Double(deadline - now) / 1e9))
                }
            }
            return false
        }
    }
}

enum TrainingRunner {
    private static let maxTicks = TrainingSimulation.rate * 60
    private static let frameInterval: UInt64 = 1_000_000_000 / 30

    static func run(algorithm: TrainingAlgorithm, driverCount: Int, seed: UInt64, settings: [String: Double],
                    control: TrainingRunControl, paced: Bool = true, onFrame: (TrainingLiveFrame) -> Void,
                    onGeneration: (TrainingGeneration) throws -> Void) throws {
        defer { algorithm.close() }
        guard (4...64).contains(driverCount) else { throw TrainingFailure("Ungültige Fahrerzahl.") }
        guard !control.isStopped else { return }
        try algorithm.start(driverCount: driverCount, seed: seed, settings: settings)
        var index = 1
        var bestTime: Double?
        while control.beginGeneration(index) {
            var drivers = (1...driverCount).map(Driver.init(id:))
            onFrame(.init(generation: index, elapsed: 0, drivers: drivers.map(\.live)))
            var lastTick = DispatchTime.now().uptimeNanoseconds
            var lastFrame = lastTick
            var elapsed: Double = 0
            var reason: TrainingGenerationEndReason = .timeLimit
            attempt: for tick in 0..<maxTicks {
                switch control.waitForTick(after: paced ? lastTick : nil) {
                case .stop: return
                case .advance: break attempt
                case .run: break
                }
                lastTick = DispatchTime.now().uptimeNanoseconds
                let active = drivers.indices.filter { !drivers[$0].done }
                let observations = active.map { drivers[$0].observation }
                let actions = try algorithm.actions(generation: index, tick: tick, observations: observations)
                switch control.waitForTick(after: nil) {
                case .stop: return
                case .advance: break attempt
                case .run: break
                }
                let codes = try validated(actions, observed: observations)
                for slot in active {
                    guard let code = codes[drivers[slot].id] else { throw TrainingFailure("Eine Fahreraktion fehlt.") }
                    drivers[slot].advance(code, tick: tick)
                }
                elapsed = Double(tick + 1) * TrainingSimulation.step
                let finished = drivers.allSatisfy(\.done)
                if finished {
                    reason = drivers.contains(where: \.hitAttemptLimit) ? .timeLimit : .allDone
                    break
                }
                let now = DispatchTime.now().uptimeNanoseconds
                if paced ? now - lastFrame >= frameInterval : tick % 4 == 3 {
                    onFrame(.init(generation: index, elapsed: elapsed, drivers: drivers.map(\.live)))
                    lastFrame = now
                }
            }
            guard let end = control.closeGeneration(index) else { return }
            if end.advanceRequested && elapsed < 60 && reason != .allDone { reason = .early }
            if elapsed > 0 {
                onFrame(.init(generation: index, elapsed: elapsed, drivers: drivers.map(\.live)))
            }
            let candidates = drivers.map { $0.candidate() }
            let confirmed = candidates.compactMap { $0.verifiedRecord?.time }
            if let fastest = confirmed.min(), fastest < bestTime ?? .infinity { bestTime = fastest }
            let generation = TrainingGeneration(generation: index, population: driverCount,
                                                finished: confirmed.count, bestTime: bestTime, candidates: candidates,
                                                endReason: reason)
            try onGeneration(generation)
            if end.limitReached {
                if !control.isStopped { try algorithm.nextGeneration(index, results: drivers.map(\.result)) }
                return
            }
            let transition = DispatchTime.now().uptimeNanoseconds + (paced ? 400_000_000 : 0)
            guard control.wait(until: transition, ignoringPause: reason == .early) else { return }
            try algorithm.nextGeneration(index, results: drivers.map(\.result))
            index += 1
        }
    }

    private static func validated(_ actions: [TrainingAction], observed: [TrainingObservation]) throws -> [Int: Int] {
        let expected = Set(observed.map(\.id))
        guard actions.count == expected.count else {
            throw TrainingFailure("Das Modul muss für jeden aktiven Fahrer genau eine Aktion liefern.")
        }
        var codes: [Int: Int] = [:]
        for action in actions {
            guard expected.contains(action.id), codes[action.id] == nil, (-1...1).contains(action.steering)
            else { throw TrainingFailure("Das Modul hat eine ungültige Fahreraktion geliefert.") }
            codes[action.id] = action.code
        }
        return codes
    }

    private struct Driver {
        let id: Int
        private var simulation = TrainingSimulation(captureLap: true)
        private var samples: [ReplaySample] = []
        private var codes: [Int] = []
        private var contacts = 0

        init(id: Int) {
            self.id = id
            samples = [sample(impact: false)]
        }

        var done: Bool { simulation.done || codes.count >= maxTicks }
        var hitAttemptLimit: Bool { !simulation.done && codes.count >= maxTicks }
        private var sector: Int { simulation.lap == nil ? simulation.timer.splits.count : TrainingSimulation.track.sectorCount }

        var live: TrainingLiveDriver {
            let car = simulation.car
            return .init(id: id, x: car.position.x, y: car.position.y, heading: car.heading,
                         sector: sector, impacts: contacts, time: simulation.lap?.time, done: done)
        }

        var observation: TrainingObservation {
            let track = TrainingSimulation.track
            let car = simulation.car
            let projection = simulation.projection
            let here = track.marker(at: projection.progress)
            let near = track.marker(at: projection.progress + max(40, car.speed * 0.42))
            let far = track.marker(at: projection.progress + max(70, car.speed * 0.67))
            return .init(id: id, x: car.position.x, y: car.position.y, heading: car.heading,
                         speed: car.speed, progress: simulation.highWater,
                         trackOffset: simd_dot(car.position - projection.center, here.side),
                         headingError: delta(from: car.heading, to: here.angle),
                         lookAheadAngle: delta(from: here.angle, to: near.angle),
                         farLookAheadAngle: delta(from: here.angle, to: far.angle), sector: sector)
        }

        var result: TrainingResult {
            .init(id: id, sector: sector, impacts: contacts, time: simulation.lap?.time,
                  splits: simulation.lap?.splits ?? simulation.timer.splits, progress: simulation.highWater)
        }

        func candidate() -> TrainingCandidate {
            let recorded = simulation.lap
            let verified = recorded.flatMap { TrainingSimulation.verifiedLap(codes: codes) == $0 ? $0 : nil }
            var finalSamples = samples
            if let last = finalSamples.last, last.time < simulation.clock {
                finalSamples.append(sample(impact: false))
            }
            return .init(id: id, time: verified?.time, impacts: contacts, sector: sector,
                         samples: finalSamples, record: verified, actionCodes: codes,
                         progress: simulation.highWater)
        }

        mutating func advance(_ code: Int, tick: Int) {
            codes.append(code)
            let update = simulation.advance(code)
            if update.impact { contacts += 1 }
            if tick % 4 == 3 || done || update.impact { samples.append(sample(impact: update.impact)) }
        }

        private func sample(impact: Bool) -> ReplaySample {
            let car = simulation.car
            return .init(time: simulation.clock, x: car.position.x, y: car.position.y,
                         heading: car.heading, impact: impact ? true : nil)
        }

        private func delta(from: Double, to: Double) -> Double {
            (to - from).remainder(dividingBy: 2 * .pi)
        }
    }
}
