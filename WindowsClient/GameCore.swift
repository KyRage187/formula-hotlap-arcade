import Foundation

private struct Coordinate: Encodable {
    let x, y: Double
    init(_ point: Point) { x = point.x; y = point.y }
}

private struct Circuit: Encodable {
    let points = Track.northLoop.points.map(Coordinate.init)
    let width = Track.northLoop.roadHalfWidth * 2
    let start = Coordinate(Track.northLoop.marker(at: Track.northLoop.startDistance).position)
    let side = Coordinate(Track.northLoop.marker(at: Track.northLoop.startDistance).side)
}

private struct Race {
    private let track = Track.northLoop
    private var car = Car(marker: Track.northLoop.marker(at: Track.northLoop.outLapStart))
    private var progress: Double
    private var clock = 0.0
    private var trace = LapTrace()
    private var timer = LapTimer(track: .northLoop)

    init() {
        progress = track.projection(of: car.position).progress
    }

    struct Frame: Encodable {
        let position, velocity: Coordinate
        let heading, speed, clock: Double
        let elapsed: Double?
        let lastLap: LapRecord?
    }

    mutating func update(code: Int, ticks: Int) -> Frame {
        var lastLap: LapRecord?
        let step = TrainingSimulation.step
        let input = ThrottleMode.automatic.input(armed: true, gas: false, brake: code >= 3,
                                                steering: Double(code % 3 - 1))
        for _ in 0..<ticks {
            let prior = car
            let hit = car.advance(input, on: track, step: step, tune: .standard, slide: .timeTrial) > 12
            let next = track.projection(of: car.position).progress
            let event = timer.advance(from: progress, to: next, time: clock, step: step)
            let replay = trace.advance(from: prior, to: car, tickStart: clock, step: step,
                                       lapStart: timer.startedAt, impact: hit)
            if var record = event?.completedLap {
                record.replay = replay
                lastLap = record
            }
            progress = next
            clock += step
        }
        return .init(position: Coordinate(car.position), velocity: Coordinate(car.velocity),
                     heading: car.heading, speed: car.speed, clock: clock,
                     elapsed: timer.elapsed(at: clock), lastLap: lastLap)
    }
}

private struct RaceRequest: Decodable {
    let ticks: Int
    let code: Int
    let reset: Bool?
}

private struct TrainingFrame: Encodable {
    struct Driver: Encodable {
        let id: Int
        let x, y, heading: Double
        let done: Bool
    }
    let type = "frame"
    let generation: Int
    let elapsed: Double
    let drivers: [Driver]

    init(_ frame: TrainingLiveFrame) {
        generation = frame.generation
        elapsed = frame.elapsed
        drivers = frame.drivers.map { .init(id: $0.id, x: $0.x, y: $0.y, heading: $0.heading, done: $0.done) }
    }
}

private struct TrainingFinish: Encodable {
    let type = "generation"
    let generation: Int
    let finished: Int
    let fastest: VerifiedTrainingLap?

    init(_ report: TrainingGeneration) {
        generation = report.generation
        finished = report.finished
        fastest = report.candidates.compactMap { candidate -> VerifiedTrainingLap? in
            guard let record = candidate.verifiedRecord, let actions = candidate.actionCodes else { return nil }
            return .init(generation: report.generation, candidateID: candidate.id, record: record, actionCodes: actions)
        }.min { $0.record.time < $1.record.time }
    }
}

@main
private enum GameCore {
    static func main() {
        do {
            let arguments = CommandLine.arguments.dropFirst()
            if arguments.first == "train" {
                try train(Array(arguments.dropFirst()))
            } else {
                try race()
            }
        } catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
        }
    }

    private static func race() throws {
        var session = Race()
        try send(Circuit())
        while let line = readLine(), line != "quit" {
            let request = try JSONDecoder().decode(RaceRequest.self, from: Data(line.utf8))
            guard (0...16).contains(request.ticks), (0...5).contains(request.code) else {
                throw TrainingFailure("Ungültige Fahreingabe.")
            }
            if request.reset == true { session = Race() }
            try send(session.update(code: request.code, ticks: request.ticks))
        }
    }

    private static func train(_ arguments: [String]) throws {
        guard arguments.count == 2, let count = Int(arguments[0]), (4...64).contains(count),
              let mutation = Double(arguments[1]), (0.001...1).contains(mutation) else {
            throw TrainingFailure("Ungültiges Trainingssetup.")
        }
        let control = TrainingRunControl()
        DispatchQueue.global().async {
            while let command = readLine() {
                switch command {
                case "pause": control.setPaused(true)
                case "resume": control.setPaused(false)
                case "stop": control.stop(); return
                default: continue
                }
            }
            control.stop()
        }
        try TrainingRunner.run(algorithm: EvolutionTrainingAlgorithm(), driverCount: count,
                               seed: .random(in: .min ... .max), settings: ["mutation": mutation],
                               control: control, onFrame: { try? send(TrainingFrame($0)) },
                               onGeneration: { try send(TrainingFinish($0)) })
    }

    private static func send(_ value: some Encodable) throws {
        var line = try JSONEncoder().encode(value)
        line.append(0x0a)
        try FileHandle.standardOutput.write(contentsOf: line)
    }
}
