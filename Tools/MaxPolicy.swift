import Foundation
#if canImport(simd) && !HOTLAP_PORTABLE_SIMD
import simd
#endif

struct MaxAction {
    let code: Int

    init(code: Int) { self.code = code }

    init(steer: Double, brake: Double) {
        let direction = steer < -0.20 ? -1 : steer > 0.20 ? 1 : 0
        code = direction + 1 + (brake > 0 ? 3 : 0)
    }

    var drive: DriveInput {
        ThrottleMode.automatic.input(armed: true, gas: false, brake: code >= 3,
                                     steering: Double(code % 3 - 1))
    }
}

struct MaxObservation: Codable {
    var topSpeed: Double
    var minimumSpeed: Double
    var cornerPenalty: Double
    var lookAhead: Double
    var aimGain: Double

    func features(car: Car, projection: Track.Projection) -> [Double] {
        let track = Track.northLoop
        let speed = car.speed
        let current = track.marker(at: projection.progress)
        let aim = track.marker(at: projection.progress + max(18, speed * lookAhead))
        let near = track.marker(at: projection.progress + max(40, speed * 0.42))
        let far = track.marker(at: projection.progress + max(70, speed * 0.67))
        let direction = simd_normalize(aim.position - car.position)
        let forward = car.forward
        let error = atan2(cross(forward, direction), simd_dot(forward, direction))
        let bend = atan2(cross(current.forward, near.forward), simd_dot(current.forward, near.forward))
        let laterBend = atan2(cross(near.forward, far.forward), simd_dot(near.forward, far.forward))
        let target = max(minimumSpeed, topSpeed / (1 + cornerPenalty * max(abs(bend), 0.46 * abs(laterBend))))
        return [
            maxClamp(error * aimGain, to: -2...2),
            maxClamp((speed - target - 8) / 70, to: -3...3),
            (speed - 125) / 125,
            simd_dot(car.position - projection.center, current.side) / track.roadHalfWidth,
            simd_dot(car.velocity, Point(-forward.y, forward.x)) / 80,
            bend / .pi,
            laterBend / .pi,
            cross(forward, current.forward)
        ]
    }

    private func cross(_ lhs: Point, _ rhs: Point) -> Double {
        lhs.x * rhs.y - lhs.y * rhs.x
    }
}

func maxClamp(_ value: Double, to range: ClosedRange<Double>) -> Double {
    min(range.upperBound, max(range.lowerBound, value))
}

struct MaxNetwork: Codable {
    static let inputs = 8
    static let hidden = 6
    static let hiddenStride = inputs + 1
    static let headStart = hidden * hiddenStride
    static let headStride = inputs + hidden + 1
    static let count = headStart + 2 * headStride

    var weights: [Double]

    func encoded(_ input: [Double]) -> [Double] {
        var values = input
        for unit in 0..<Self.hidden {
            let base = unit * Self.hiddenStride
            var activation = weights[base + Self.inputs]
            for i in input.indices { activation += input[i] * weights[base + i] }
            values.append(activation / (1 + abs(activation)))
        }
        values.append(1)
        return values
    }

    func score(_ values: [Double], output: Int) -> Double {
        let start = Self.headStart + output * Self.headStride
        var result = 0.0
        for i in values.indices { result += values[i] * weights[start + i] }
        return result
    }

    func action(for features: [Double]) -> MaxAction {
        let values = encoded(features)
        return MaxAction(steer: score(values, output: 0), brake: score(values, output: 1))
    }
}

struct MaxCheckpoint: Codable {
    enum Origin: String, Codable {
        case teacherScaffold, imitation, evolution
    }

    let schemaVersion: Int
    let track: String
    let tune: DriveTune
    let throttleMode: ThrottleMode
    let rearPlay: Int
    let gripReturn: Int
    let ticksPerSecond: Int
    let seed: UInt64
    let generation: Int
    let time: Double
    let origin: Origin
    let observation: MaxObservation
    let model: MaxNetwork

    init(seed: UInt64, generation: Int, time: Double, origin: Origin,
         observation: MaxObservation, model: MaxNetwork) {
        schemaVersion = 1
        track = "kieselring-v3"
        tune = .standard
        throttleMode = .automatic
        rearPlay = 250
        gripReturn = 50
        ticksPerSecond = 120
        self.seed = seed
        self.generation = generation
        self.time = time
        self.origin = origin
        self.observation = observation
        self.model = model
    }

    func action(for car: Car, projection: Track.Projection) -> MaxAction {
        model.action(for: observation.features(car: car, projection: projection))
    }

    static func load(from url: URL) throws -> Self { try decode(Data(contentsOf: url)) }

    static func decode(_ data: Data) throws -> Self {
        let checkpoint = try JSONDecoder().decode(Self.self, from: data)
        let observation = checkpoint.observation
        guard checkpoint.schemaVersion == 1, checkpoint.track == "kieselring-v3",
              checkpoint.tune == .standard, checkpoint.throttleMode == .automatic,
              checkpoint.rearPlay == 250, checkpoint.gripReturn == 50, checkpoint.ticksPerSecond == 120,
              checkpoint.generation >= 0, checkpoint.time.isFinite, checkpoint.time > 0,
              checkpoint.model.weights.count == MaxNetwork.count, checkpoint.model.weights.allSatisfy(\.isFinite),
              [observation.topSpeed, observation.minimumSpeed, observation.cornerPenalty, observation.lookAhead,
               observation.aimGain].allSatisfy({ $0.isFinite && $0 > 0 }) else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Invalid Max checkpoint"))
        }
        return checkpoint
    }
}
