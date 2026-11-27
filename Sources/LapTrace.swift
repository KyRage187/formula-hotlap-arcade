import Foundation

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
