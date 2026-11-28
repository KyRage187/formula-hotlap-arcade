import Dispatch
import Foundation
#if canImport(simd) && !HOTLAP_PORTABLE_SIMD
import simd
#endif
#if os(Windows)
import ucrt
#endif

private let track = Track.northLoop
private let rate = 120
private let step = 1.0 / Double(rate)
private let benchmark = 10.801344931440202

private extension MaxObservation {
    static let choices: [Self] = [
        .init(topSpeed: 117, minimumSpeed: 48, cornerPenalty: 2.7, lookAhead: 0.21, aimGain: 3.8),
        .init(topSpeed: 180, minimumSpeed: 69, cornerPenalty: 1.6, lookAhead: 0.22, aimGain: 4.5),
        .init(topSpeed: 225, minimumSpeed: 83, cornerPenalty: 1.25, lookAhead: 0.23, aimGain: 4.6),
        .init(topSpeed: 255, minimumSpeed: 99, cornerPenalty: 1.0, lookAhead: 0.23, aimGain: 4.8),
        .init(topSpeed: 285, minimumSpeed: 115, cornerPenalty: 0.8, lookAhead: 0.26, aimGain: 4.6),
        .init(topSpeed: 300, minimumSpeed: 142, cornerPenalty: 0.65, lookAhead: 0.26, aimGain: 4.6),
        .init(topSpeed: 315, minimumSpeed: 150, cornerPenalty: 0.53, lookAhead: 0.23, aimGain: 5.1),
        .init(topSpeed: 360, minimumSpeed: 158, cornerPenalty: 0.35, lookAhead: 0.27, aimGain: 5.5),
        .init(topSpeed: 255, minimumSpeed: 88, cornerPenalty: 1.4, lookAhead: 0.30, aimGain: 3.6),
        .init(topSpeed: 285, minimumSpeed: 112, cornerPenalty: 1.2, lookAhead: 0.32, aimGain: 3.8),
        .init(topSpeed: 300, minimumSpeed: 110, cornerPenalty: 1.15, lookAhead: 0.20, aimGain: 5.5),
        .init(topSpeed: 315, minimumSpeed: 135, cornerPenalty: 1.0, lookAhead: 0.33, aimGain: 3.6)
    ]
}

private extension MaxNetwork {
    init(teacherScaffoldWith rng: inout Random) {
        weights = Array(repeating: 0, count: Self.count)
        for index in 0..<Self.headStart { weights[index] = rng.normal() * 0.20 }
        weights[Self.headStart] = 1
        weights[Self.headStart + Self.headStride + 1] = 1
    }

    mutating func imitate(_ examples: [[Double]]) {
        // Train the readout to match the teacher's soft decisions and retain a margin near the key thresholds.
        for _ in 0..<3 {
            for input in examples {
                let values = encoded(input)
                for output in 0..<2 {
                    let prediction = score(values, output: output)
                    let target = maxClamp(input[output], to: -1...1)
                    let error = maxClamp(prediction - target, to: -1...1)
                    let start = Self.headStart + output * Self.headStride
                    for i in values.indices { weights[start + i] -= 0.004 * error * values[i] }
                }
            }
        }
    }
}

private struct Random {
    var state: UInt64

    mutating func uniform() -> Double {
        state &+= 0x9e3779b97f4a7c15
        var bits = state
        bits = (bits ^ (bits >> 30)) &* 0xbf58476d1ce4e5b9
        bits = (bits ^ (bits >> 27)) &* 0x94d049bb133111eb
        bits ^= bits >> 31
        return (Double(bits >> 12) + 0.5) / 4_503_599_627_370_496
    }

    mutating func normal() -> Double {
        sqrt(-2 * log(uniform())) * cos(2 * .pi * uniform())
    }
}

private struct Outcome {
    var lap: LapRecord?
    let progress: Double
    let impacts: Int
    var attempt: AttemptCapture? = nil

    var score: Double {
        if let lap { return lap.time + 0.025 * Double(impacts) }
        return 1000 - progress / track.length
    }
}

private struct AttemptCapture {
    private var trace = LapTrace()
    private var endpoint: ReplaySample?
    private var completed: [ReplaySample]?
    private(set) var sector = 0
    private(set) var impacts = 0

    mutating func append(from prior: Car, to current: Car, at tickStart: Double, impact: Bool,
                         event: LapTimer.Event?, finishAt: Double?) {
        if impact { impacts += 1 }
        if let event { sector = event.split.number }
        completed = trace.advance(from: prior, to: current, tickStart: tickStart, step: step,
                                  lapStart: finishAt ?? 0, impact: impact)
        endpoint = ReplaySample(time: tickStart + step, x: current.position.x, y: current.position.y,
                                heading: current.heading.remainder(dividingBy: 2 * .pi), impact: impact ? true : nil)
    }

    var samples: [ReplaySample] {
        if let completed { return completed }
        guard let endpoint, endpoint.time - (trace.samples.last?.time ?? 0) > 1e-9 else { return trace.samples }
        return trace.samples + [endpoint]
    }
}

private func drive(maxTicks: Int, traceEnabled: Bool = false,
                   captureAttempt: Bool = false,
                   action: (Int, Car, Track.Projection) -> MaxAction?) -> Outcome {
    var simulation = TrainingSimulation(captureLap: traceEnabled)
    var attempt = captureAttempt ? AttemptCapture() : nil
    for tick in 0..<maxTicks {
        guard let input = action(tick, simulation.car, simulation.projection) else { break }
        let step = simulation.advance(input.code)
        let finishAt = simulation.lap == nil ? nil : simulation.timer.startedAt
        attempt?.append(from: step.prior, to: simulation.car, at: step.time, impact: step.impact,
                        event: step.event, finishAt: finishAt)
        if simulation.done { break }
    }
    return Outcome(lap: simulation.lap, progress: simulation.lap == nil ? simulation.highWater : track.length,
                   impacts: simulation.lapImpacts, attempt: attempt)
}

private final class Results<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [Value?]

    init(count: Int) { entries = Array(repeating: nil, count: count) }

    func put(_ value: Value, at index: Int) {
        lock.lock()
        entries[index] = value
        lock.unlock()
    }

    func ordered() -> [Value] { entries.map { $0! } }
}

private func parallel<Value: Sendable>(count: Int, evaluate: @escaping @Sendable (Int) -> Value) -> [Value] {
    let results = Results<Value>(count: count)
    DispatchQueue.concurrentPerform(iterations: count) { index in
        results.put(evaluate(index), at: index)
    }
    return results.ordered()
}

private struct Candidate {
    let generation: Int
    let model: MaxNetwork
    let outcome: Outcome
}

private struct VerifiedLap: Encodable {
    let generation: Int
    let time: Double
    let record: LapRecord
}

private struct Coordinate: Encodable {
    let x: Double
    let y: Double
    init(_ point: Point) { x = point.x; y = point.y }
}

private struct Geometry: Encodable {
    struct Start: Encodable {
        let x: Double
        let y: Double
        let heading: Double

        init(_ marker: Track.Marker) {
            x = marker.position.x
            y = marker.position.y
            heading = marker.angle
        }
    }

    let points = track.points.map(Coordinate.init)
    let width = track.roadHalfWidth * 2
    let start = Start(track.marker(at: track.startDistance))
}

private struct Snapshot: Encodable {
    let schemaVersion = 1
    let track = "kieselring-v3"
    let tune = "standard"
    let throttleMode = "automatic"
    let rearPlay = 250
    let gripReturn = 50
    let ticksPerSecond = rate
    let referenceTime = benchmark
    let trackGeometry = Geometry()
    let seed: UInt64
    let winner: VerifiedLap
    let candidates: [VerifiedLap]
    let winnerActionCodes: [Int]
}

private struct LiveCandidate: Encodable {
    let id: Int
    let time: Double?
    let impacts: Int
    let sector: Int
    let samples: [ReplaySample]
    let record: LapRecord?
    let actionCodes: [Int]?
}

private struct GenerationSnapshot: Encodable {
    let generation: Int
    let population: Int
    let finished: Int
    let bestTime: Double?
    let candidates: [LiveCandidate]

    func write(to directory: URL) throws {
        let file = directory.appendingPathComponent("generation-\(generation).json")
        try JSONEncoder().encode(self).write(to: file, options: .atomic)
    }
}

private func representativeIndices(ranked: [Int], outcomes: [Outcome]) -> [Int] {
    let fastest = ranked.filter { outcomes[$0].lap != nil }.min {
        let a = outcomes[$0].lap?.time ?? .infinity
        let b = outcomes[$1].lap?.time ?? .infinity
        return a == b ? $0 < $1 : a < b
    }
    let dnf = ranked.first { outcomes[$0].lap == nil }
    let priority = [ranked.first, fastest, dnf].compactMap { $0 }
    var seen: Set<Int> = []
    var selected: [Int] = []
    for index in priority + ranked where seen.insert(index).inserted {
        selected.append(index)
        if selected.count == 6 { break }
    }
    return selected
}

private struct Configuration {
    var generations = 18
    var seed: UInt64 = 187
    var output = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    var population = 32
    var live = false
    var fromModel: URL?
    var targetTime: Double?
    var liveDelay = 0.40
    var initialSigma = 0.065
    let maxTicks = rate * 60

    init(arguments: [String]) throws {
        var options = arguments.makeIterator()
        while let option = options.next() {
            switch option {
            case "--quick": generations = 2; population = 8
            case "--live": live = true
            case "--from-model":
                guard let path = options.next(), !path.isEmpty else { throw Failure("--from-model requires a checkpoint") }
                fromModel = URL(fileURLWithPath: path)
            case "--target":
                guard let value = options.next(), let seconds = Double(value), seconds.isFinite, seconds > 0 else {
                    throw Failure("--target requires a positive time in seconds")
                }
                targetTime = seconds
            case "--live-delay-ms":
                guard let value = options.next(), let milliseconds = Int(value), (0...5000).contains(milliseconds) else {
                    throw Failure("--live-delay-ms requires a value from 0 to 5000")
                }
                liveDelay = Double(milliseconds) / 1000
            case "--sigma":
                guard let value = options.next(), let sigma = Double(value), (0.001...0.11).contains(sigma) else {
                    throw Failure("--sigma requires a value from 0.001 to 0.11")
                }
                initialSigma = sigma
            case "--generations":
                guard let argument = options.next(), let count = Int(argument), (0...500).contains(count) else {
                    throw Failure("--generations requires a value from 0 to 500")
                }
                generations = count
            case "--seed":
                guard let argument = options.next(), let number = UInt64(argument) else {
                    throw Failure("--seed requires a nonnegative integer")
                }
                seed = number
            case "--output":
                guard let path = options.next(), !path.isEmpty else { throw Failure("--output requires a directory") }
                output = URL(fileURLWithPath: path, isDirectory: true)
            default: throw Failure("Unknown option: \(option)")
            }
        }
    }

    func waitWhilePaused() {
        guard live else { return }
        let file = output.appendingPathComponent("paused").path
        while FileManager.default.fileExists(atPath: file) { Thread.sleep(forTimeInterval: 0.10) }
    }
}

private struct Failure: LocalizedError {
    let errorDescription: String?
    init(_ description: String) { errorDescription = description }
}

@main
private struct MaxTrainer {
    static func main() {
        let arguments = Array(CommandLine.arguments.dropFirst())
        if arguments.first == "--verify-replay", (arguments.count == 2
            || (arguments.count == 3 && arguments[2] == "--json")) {
            do {
                let input = URL(fileURLWithPath: arguments[1])
                let challenge = try JSONDecoder().decode(VerifiedTrainingLap.self, from: Data(contentsOf: input))
                let codes = challenge.actionCodes
                guard let actual = TrainingSimulation.verifiedLap(codes: codes) else {
                    throw Failure("The input trace did not produce a complete lap.")
                }
                guard actual == challenge.record || matchesReplay(actual, expected: challenge.record) else {
                    throw Failure(replayDifference(actual, expected: challenge.record))
                }
                if arguments.count == 3 {
                    FileHandle.standardOutput.write(try JSONEncoder().encode(actual))
                } else {
                    print(String(format: "Verified separately: %.9f s, %d actions", actual.time, codes.count))
                }
                return
            } catch {
                FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
                exit(EXIT_FAILURE)
            }
        }
        if arguments.contains("--help") {
            print("max-trainer [--quick] [--live] [--from-model FILE] [--target SEC] [--live-delay-ms MS] [--sigma N] [--generations 0...500] [--seed N] [--output DIR]")
            print("max-trainer --verify-replay FILE [--json]")
            return
        }
        do {
            let configuration = try Configuration(arguments: arguments)
            try train(configuration)
        } catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
            exit(EXIT_FAILURE)
        }
    }

    private static func matchesReplay(_ actual: LapRecord, expected: LapRecord) -> Bool {
        // Platform math can differ by a few ulps. Require the complete frame and contact sequence.
        let timeTolerance = 1e-8
        let positionTolerance = 1e-6
        let headingTolerance = 1e-8
        guard abs(actual.time - expected.time) <= timeTolerance,
              actual.splits.count == expected.splits.count,
              zip(actual.splits, expected.splits).allSatisfy({ abs($0 - $1) <= timeTolerance }),
              let actualSamples = actual.replay, let expectedSamples = expected.replay,
              actualSamples.count == expectedSamples.count else { return false }
        return zip(actualSamples, expectedSamples).allSatisfy { lhs, rhs in
            abs(lhs.time - rhs.time) <= timeTolerance
                && hypot(lhs.x - rhs.x, lhs.y - rhs.y) <= positionTolerance
                && abs(lhs.heading - rhs.heading) <= headingTolerance
                && lhs.impact == rhs.impact
        }
    }

    private static func replayDifference(_ actual: LapRecord, expected: LapRecord) -> String {
        let actualSamples = actual.replay ?? []
        let expectedSamples = expected.replay ?? []
        let samples = zip(actualSamples, expectedSamples)
        let splitDelta = zip(actual.splits, expected.splits).map { abs($0 - $1) }.max() ?? 0
        let sampleTimeDelta = samples.map { abs($0.time - $1.time) }.max() ?? 0
        let positionDelta = samples.map { hypot($0.x - $1.x, $0.y - $1.y) }.max() ?? 0
        let headingDelta = samples.map { abs($0.heading - $1.heading) }.max() ?? 0
        let impactDifferences = samples.filter { ($0.impact ?? false) != ($1.impact ?? false) }.count
        return """
        The input trace differs from the archived lap.
        Actual time: \(actual.time), expected: \(expected.time), delta: \(abs(actual.time - expected.time)).
        Splits: \(actual.splits.count)/\(expected.splits.count), maximum delta: \(splitDelta).
        Samples: \(actualSamples.count)/\(expectedSamples.count), maximum deltas (time/position/heading): \(sampleTimeDelta)/\(positionDelta)/\(headingDelta), differing impacts: \(impactDifferences).
        """
    }

    private static func train(_ settings: Configuration) throws {
        if settings.live {
            try FileManager.default.createDirectory(at: settings.output, withIntermediateDirectories: true)
            settings.waitWhilePaused()
        }
        var rng = Random(state: settings.seed)
        let teacher: MaxObservation
        let origin: MaxNetwork
        let originOutcome: Outcome
        let initialOrigin: MaxCheckpoint.Origin
        if let file = settings.fromModel {
            let checkpoint = try MaxCheckpoint.load(from: file)
            teacher = checkpoint.observation
            origin = checkpoint.model
            originOutcome = evaluate(origin, teacher: teacher, settings: settings)
            initialOrigin = checkpoint.origin
            guard let time = originOutcome.lap?.time, abs(time - checkpoint.time) < 1e-6 else {
                throw Failure("The supplied model did not reproduce its checkpoint time.")
            }
            print(String(format: "Checkpoint: %.3f s from generation %d.", time, checkpoint.generation))
        } else {
            let teachers = MaxObservation.choices
            let teacherOutcomes = parallel(count: teachers.count) { index in
                drive(maxTicks: settings.maxTicks) { _, car, projection in
                    let signals = teachers[index].features(car: car, projection: projection)
                    return MaxAction(steer: signals[0], brake: signals[1])
                }
            }
            let teacherIndex = teachers.indices.min {
                teacherOutcomes[$0].score == teacherOutcomes[$1].score
                    ? $0 < $1 : teacherOutcomes[$0].score < teacherOutcomes[$1].score
            }!
            teacher = teachers[teacherIndex]
            let teacherOutcome = teacherOutcomes[teacherIndex]
            guard let warmLap = teacherOutcome.lap else { throw Failure("The warm-up teacher did not finish a lap.") }
            print(String(format: "Teacher %d: %.3f s (%d impacts)", teacherIndex, warmLap.time, teacherOutcome.impacts))

            var examples: [[Double]] = []
            _ = drive(maxTicks: settings.maxTicks) { tick, car, projection in
                let input = teacher.features(car: car, projection: projection)
                if tick.isMultiple(of: 2) { examples.append(input) }
                return MaxAction(steer: input[0], brake: input[1])
            }

            let scaffold = MaxNetwork(teacherScaffoldWith: &rng)
            var clone = scaffold
            clone.imitate(examples)
            let imitation = evaluate(clone, teacher: teacher, settings: settings)
            let useImitation = imitation.score <= teacherOutcome.score
            origin = useImitation ? clone : scaffold
            originOutcome = useImitation ? imitation : teacherOutcome
            initialOrigin = useImitation ? .imitation : .teacherScaffold
            print(String(format: "Imitation: %@. Seed lap %.3f s.",
                         imitation.lap.map { String(format: "%.3f s", $0.time) } ?? "did not finish",
                         originOutcome.lap!.time))
        }
        var winner = Candidate(generation: 0, model: origin, outcome: originOutcome)
        var improvements = [winner]
        var peers: [Candidate] = []
        var liveBest: Double?
        var center = origin.weights
        var diagonal = Array(repeating: 1.0, count: MaxNetwork.count)
        var sigma = settings.initialSigma
        let minimumSigma = min(0.018, sigma * 0.28)
        for generation in 0..<settings.generations {
            settings.waitWhilePaused()
            var batch = [origin, winner.model]
            for _ in 2..<settings.population {
                var variant = origin
                for i in center.indices { variant.weights[i] = center[i] + sigma * diagonal[i] * rng.normal() }
                batch.append(variant)
            }
            let population = batch
            let outcomes = parallel(count: population.count) { index in
                evaluate(population[index], teacher: teacher, settings: settings)
            }
            let ranked = population.indices.sorted { lhs, rhs in
                outcomes[lhs].score == outcomes[rhs].score ? lhs < rhs : outcomes[lhs].score < outcomes[rhs].score
            }
            let best = ranked[0]
            if let time = outcomes[best].lap?.time,
               outcomes[best].score < winner.outcome.score {
                winner = Candidate(generation: generation + 1, model: population[best], outcome: outcomes[best])
                improvements.append(winner)
                var includedTimes: Set<Double> = [time]
                peers = Array(ranked.dropFirst().compactMap { index in
                    guard let time = outcomes[index].lap?.time, includedTimes.insert(time).inserted else { return nil }
                    return Candidate(generation: generation + 1, model: population[index], outcome: outcomes[index])
                }.prefix(2))
                sigma = min(0.11, sigma * 1.06)
                print(String(format: "Generation %2d: %.3f s (%d impacts)", generation + 1, time, winner.outcome.impacts))
            } else {
                sigma = max(minimumSigma, sigma * 0.96)
            }
            let elites = ranked.prefix(max(2, settings.population / 5))
            for i in center.indices {
                let old = center[i]
                let variance = elites.reduce(0.0) { value, index in
                    let difference = population[index].weights[i] - old
                    return value + difference * difference
                } / Double(elites.count)
                let relocated = elites.reduce(0.0) { $0 + population[$1].weights[i] } / Double(elites.count)
                center[i] = 0.35 * relocated + 0.65 * winner.model.weights[i]
                diagonal[i] = maxClamp(0.90 * diagonal[i] + 0.10 * sqrt(variance) / sigma, to: 0.40...2.0)
            }
            if settings.live {
                let indices = representativeIndices(ranked: ranked, outcomes: outcomes)
                let reviewed = indices.map { index in
                    liveCandidate(id: index + 1, model: population[index], outcome: outcomes[index], teacher: teacher,
                                  settings: settings)
                }
                if let quickest = reviewed.filter({ $0.candidate.record != nil }).min(by: {
                    ($0.candidate.time ?? .infinity) < ($1.candidate.time ?? .infinity)
                }), let record = quickest.candidate.record, record.time < (liveBest ?? .infinity) {
                    liveBest = record.time
                    let verified = VerifiedTrainingLap(generation: generation + 1, candidateID: quickest.candidate.id,
                                                        record: record, actionCodes: quickest.codes)
                    try JSONEncoder().encode(verified).write(
                        to: settings.output.appendingPathComponent("fastest-verified-v1.json"), options: .atomic)
                    print(String(format: "Fastest verified · gen %d / #%d: %.6f s", verified.generation,
                                 verified.candidateID, record.time))
                }
                let snapshot = GenerationSnapshot(generation: generation + 1, population: population.count,
                                                  finished: outcomes.filter { $0.lap != nil }.count,
                                                  bestTime: liveBest, candidates: reviewed.map(\.candidate))
                try snapshot.write(to: settings.output)
                if let target = settings.targetTime, let liveBest, liveBest < target { break }
                if generation + 1 < settings.generations { Thread.sleep(forTimeInterval: settings.liveDelay) }
            }
        }

        let (verifiedWinner, winnerActions) = try verify(winner, teacher: teacher, settings: settings)
        let checkpoints = improvements.dropLast()
        let historyCount = min(checkpoints.count, 4 - peers.count)
        let history = (0..<historyCount).map { checkpoints[$0 * (checkpoints.count - 1) / max(1, historyCount - 1)] }
        let cards = try (history + peers).map { try verify($0, teacher: teacher, settings: settings).0 }
        let snapshot = Snapshot(seed: settings.seed, winner: verifiedWinner, candidates: cards,
                                winnerActionCodes: winnerActions)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let modelOrigin: MaxCheckpoint.Origin = winner.generation > 0 ? .evolution
            : initialOrigin
        let checkpoint = MaxCheckpoint(seed: settings.seed, generation: winner.generation, time: verifiedWinner.time,
                                       origin: modelOrigin, observation: teacher, model: winner.model)
        let checkpointData = try encoder.encode(checkpoint)
        let loaded = try MaxCheckpoint.decode(checkpointData)
        let modelReplay = drive(maxTicks: winnerActions.count, traceEnabled: true) { tick, car, projection in
            let action = loaded.action(for: car, projection: projection)
            return action.code == winnerActions[tick] ? action : nil
        }
        guard modelReplay.lap == verifiedWinner.record else {
            throw Failure("The exported model did not reproduce the winner's exact inputs and replay.")
        }
        try FileManager.default.createDirectory(at: settings.output, withIntermediateDirectories: true)
        try encoder.encode(verifiedWinner.record).write(to: settings.output.appendingPathComponent("max-ghost-v1.json"),
                                                        options: .atomic)
        try encoder.encode(snapshot).write(to: settings.output.appendingPathComponent("max-training-v1.json"),
                                           options: .atomic)
        try checkpointData.write(to: settings.output.appendingPathComponent("max-model-v1.json"), options: .atomic)
        print(String(format: "Verified %.3f s (benchmark %.3f s), %d actions and %d checkpoints.",
                     verifiedWinner.time, benchmark, winnerActions.count, cards.count))
    }

    private static func evaluate(_ model: MaxNetwork, teacher: MaxObservation, settings: Configuration) -> Outcome {
        drive(maxTicks: settings.maxTicks) { _, car, projection in
            model.action(for: teacher.features(car: car, projection: projection))
        }
    }

    private static func verify(_ candidate: Candidate, teacher: MaxObservation,
                               settings: Configuration) throws -> (VerifiedLap, [Int]) {
        let (captured, replayed, codes) = replay(candidate.model, teacher: teacher, settings: settings)
        guard let record = verifiedRecord(candidate.outcome, captured: captured, replayed: replayed) else {
            throw Failure("Generation \(candidate.generation) could not be reproduced from its inputs.")
        }
        return (VerifiedLap(generation: candidate.generation, time: record.time, record: record), codes)
    }

    private static func replay(_ model: MaxNetwork, teacher: MaxObservation, settings: Configuration,
                               captureAttempt: Bool = false) -> (Outcome, Outcome, [Int]) {
        var codes: [Int] = []
        let captured = drive(maxTicks: settings.maxTicks, traceEnabled: true) { _, car, projection in
            let action = model.action(for: teacher.features(car: car, projection: projection))
            codes.append(action.code)
            return action
        }
        let replayed = drive(maxTicks: codes.count, traceEnabled: true, captureAttempt: captureAttempt) { tick, _, _ in
            MaxAction(code: codes[tick])
        }
        return (captured, replayed, codes)
    }

    private static func verifiedRecord(_ outcome: Outcome, captured: Outcome, replayed: Outcome) -> LapRecord? {
        guard let record = replayed.lap, outcome.lap?.time == record.time,
              outcome.lap?.splits == record.splits, captured.lap == record, replayed.impacts == outcome.impacts,
              record.splits.count == track.sectorCount - 1, GhostReplay(record: record) != nil else { return nil }
        return record
    }

    private static func liveCandidate(id: Int, model: MaxNetwork, outcome: Outcome, teacher: MaxObservation,
                                      settings: Configuration) -> (candidate: LiveCandidate, codes: [Int]) {
        let (captured, replayed, codes) = replay(model, teacher: teacher, settings: settings, captureAttempt: true)
        let record = verifiedRecord(outcome, captured: captured, replayed: replayed)
        let attempt = replayed.attempt
        return (LiveCandidate(id: id, time: record?.time, impacts: attempt?.impacts ?? 0, sector: attempt?.sector ?? 0,
                              samples: attempt?.samples ?? [], record: record, actionCodes: record == nil ? nil : codes), codes)
    }
}
