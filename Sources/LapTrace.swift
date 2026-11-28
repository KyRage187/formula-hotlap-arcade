import Foundation

struct TrainingSimulation {
    static let track = Track.northLoop
    static let rate = 120
    static let step = 1.0 / Double(rate)

    struct Tick {
        let prior: Car
        let time: Double
        let impact: Bool
        let event: LapTimer.Event?
    }

    private(set) var car: Car
    private(set) var projection: Track.Projection
    private(set) var timer = LapTimer(track: track)
    private(set) var clock = 0.0
    private(set) var highWater = 0.0
    private(set) var lapImpacts = 0
    private(set) var lap: LapRecord?
    private(set) var done = false
    private let captureLap: Bool
    private var trace = LapTrace()
    private var progress = 0.0
    private var lastProgressTick = 0
    private var tick = 0

    init(captureLap: Bool) {
        self.captureLap = captureLap
        let start = Car(marker: Self.track.marker(at: Self.track.outLapStart))
        car = start
        projection = Self.track.projection(of: start.position)
    }

    mutating func advance(_ code: Int) -> Tick {
        let prior = car
        let time = clock
        let oldProgress = projection.progress
        let input = ThrottleMode.automatic.input(armed: true, gas: false, brake: code >= 3,
                                                 steering: Double(code % 3 - 1))
        let impact = car.advance(input, on: Self.track, step: Self.step, tune: .standard, slide: .timeTrial) > 12
        if impact && timer.startedAt != nil { lapImpacts += 1 }
        projection = Self.track.projection(of: car.position)
        let event = timer.advance(from: oldProgress, to: projection.progress, time: time, step: Self.step)
        let replay = captureLap ? trace.advance(from: prior, to: car, tickStart: time, step: Self.step,
                                                lapStart: timer.startedAt, impact: impact) : nil
        if var completed = event?.completedLap {
            completed.replay = replay
            lap = completed
            done = true
        } else {
            let change = projection.progress - oldProgress
            progress += change - (change / Self.track.length).rounded() * Self.track.length
            if progress > highWater + 1 {
                highWater = progress
                lastProgressTick = tick
            }
            done = tick - lastProgressTick > Self.rate * 5
        }
        clock += Self.step
        tick += 1
        return Tick(prior: prior, time: time, impact: impact, event: event)
    }

    static func verifiedLap(codes: [Int]) -> LapRecord? {
        guard !codes.isEmpty, codes.count <= rate * 60, codes.allSatisfy({ (0...5).contains($0) }) else { return nil }
        var simulation = Self(captureLap: true)
        for code in codes {
            _ = simulation.advance(code)
            if simulation.done { return simulation.lap }
        }
        return nil
    }
}

struct VerifiedTrainingLap: Codable {
    let generation: Int
    let candidateID: Int
    let record: LapRecord
    let actionCodes: [Int]
}

struct ReplaySample: Codable, Equatable {
    let time: Double
    let x: Double
    let y: Double
    let heading: Double
    var impact: Bool? = nil

    var position: Point { Point(x, y) }
}

struct GhostReplay {
    struct Pose {
        let position: Point
        let heading: Double
        let sampleIndex: Int
    }

    let samples: [ReplaySample]
    let duration: Double

    init?(record: LapRecord) {
        guard let samples = record.replay, samples.count >= 2,
              let first = samples.first, let last = samples.last,
              first.time == 0, record.time.isFinite, record.time > 0,
              abs(last.time - record.time) < 0.001,
              samples.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.heading.isFinite && $0.time.isFinite }),
              zip(samples, samples.dropFirst()).allSatisfy({ $0.time < $1.time }) else { return nil }
        self.samples = samples
        duration = record.time
    }

    func pose(at elapsed: Double) -> Pose? {
        guard elapsed.isFinite, elapsed >= 0, elapsed <= duration else { return nil }
        var lower = 0
        var upper = samples.count - 1
        while lower + 1 < upper {
            let middle = lower + (upper - lower) / 2
            if samples[middle].time <= elapsed {
                lower = middle
            } else {
                upper = middle
            }
        }
        let a = samples[lower]
        let b = samples[upper]
        let fraction = min(1, (elapsed - a.time) / (b.time - a.time))
        let rotation = (b.heading - a.heading).remainder(dividingBy: 2 * .pi)
        return Pose(position: a.position + (b.position - a.position) * fraction,
                    heading: a.heading + rotation * fraction,
                    sampleIndex: fraction == 1 ? upper : lower)
    }
}

struct LapTrace {
    private(set) var samples: [ReplaySample] = []
    private var start: Double?
    private var sampleIndex = 1
    private static let samplesPerSecond = 30.0

    mutating func advance(from prior: Car, to current: Car, tickStart: Double, step: Double,
                          lapStart: Double?, impact: Bool = false) -> [ReplaySample]? {
        guard let lapStart else { return nil }
        var completed: [ReplaySample]?
        if lapStart != start {
            if let start {
                recordSamples(until: lapStart, start: start, from: prior, to: current,
                              tickStart: tickStart, step: step)
                appendExact(Self.sample(at: lapStart, start: start, from: prior, to: current,
                                        tickStart: tickStart, step: step))
                completed = samples
            }
            start = lapStart
            sampleIndex = 1
            samples = [Self.sample(at: lapStart, start: lapStart, from: prior, to: current,
                                   tickStart: tickStart, step: step)]
        }
        recordSamples(until: tickStart + step, start: lapStart, from: prior, to: current,
                      tickStart: tickStart, step: step)
        if impact {
            var hit = Self.sample(at: tickStart + step, start: lapStart, from: prior, to: current,
                                  tickStart: tickStart, step: step)
            hit.impact = true
            appendExact(hit)
        }
        return completed
    }

    private mutating func appendExact(_ sample: ReplaySample) {
        if let last = samples.last, abs(last.time - sample.time) < 1e-9 {
            var replacement = sample
            if last.impact == true { replacement.impact = true }
            samples[samples.count - 1] = replacement
        } else {
            samples.append(sample)
        }
    }

    private mutating func recordSamples(until end: Double, start: Double,
                                        from prior: Car, to current: Car, tickStart: Double, step: Double) {
        var time = start + Double(sampleIndex) / Self.samplesPerSecond
        while time < end - 1e-9 {
            if time - start > (samples.last?.time ?? -.infinity) + 1e-9 {
                samples.append(Self.sample(at: time, start: start, from: prior, to: current,
                                           tickStart: tickStart, step: step))
            }
            sampleIndex += 1
            time = start + Double(sampleIndex) / Self.samplesPerSecond
        }
    }

    private static func sample(at time: Double, start: Double, from prior: Car, to current: Car,
                               tickStart: Double, step: Double) -> ReplaySample {
        let fraction = min(1, max(0, (time - tickStart) / step))
        let position = prior.position + (current.position - prior.position) * fraction
        let heading = prior.heading + (current.heading - prior.heading) * fraction
        return ReplaySample(time: time - start, x: position.x, y: position.y,
                            heading: heading.remainder(dividingBy: 2 * .pi))
    }
}
