import Foundation
#if canImport(simd) && !HOTLAP_PORTABLE_SIMD
import simd
#endif

typealias Point = SIMD2<Double>

#if !canImport(simd) || HOTLAP_PORTABLE_SIMD
// Match the Double operations used by the Apple simd geometry functions.
func simd_dot(_ a: Point, _ b: Point) -> Double {
    a.x * b.x + a.y * b.y
}

func simd_length_squared(_ point: Point) -> Double {
    simd_dot(point, point)
}

func simd_length(_ point: Point) -> Double {
    simd_length_squared(point).squareRoot()
}

func simd_normalize(_ point: Point) -> Point {
    point * (1 / simd_length(point))
}

func simd_distance_squared(_ a: Point, _ b: Point) -> Double {
    simd_length_squared(a - b)
}

func simd_distance(_ a: Point, _ b: Point) -> Double {
    simd_length(a - b)
}
#endif

struct Track {
    struct Projection {
        let center: Point
        let distance: Double
        let progress: Double
    }

    struct Marker {
        let position: Point
        let forward: Point

        var angle: Double { atan2(forward.y, forward.x) }
        var side: Point { Point(-forward.y, forward.x) }
    }

    static let northLoop = Track()
    let roadHalfWidth = 27.0
    let points: [Point]
    let distances: [Double]
    let length: Double
    let startDistance = 204.0
    var outLapStart: Double { startDistance - 350 }
    // Finish the intermediate sectors on the exits of recognizable bends.
    private let sectorFractions = [0.0, 0.26, 0.385, 0.55, 0.683, 0.806]
    var sectorCount: Int { sectorFractions.count }

    private init() {
        let vertices: [Point] = [
            Point(146, 174), Point(622, 174), Point(722, 222), Point(751, 324),
            Point(690, 411), Point(575, 411), Point(521, 458), Point(563, 537),
            Point(461, 581), Point(280, 553), Point(165, 529), Point(101, 462),
            Point(162, 399), Point(311, 394), Point(366, 339), Point(332, 278),
            Point(234, 264), Point(150, 275), Point(101, 229)
        ]
        let cutbacks: [Double] = [
            48, 43, 39, 44, 44, 33, 38, 43, 49, 46, 32, 43, 38, 29, 39, 32, 33, 29, 38
        ]

        var route: [Point] = []
        for index in vertices.indices {
            let corner = vertices[index]
            let prior = vertices[(index + vertices.count - 1) % vertices.count]
            let next = vertices[(index + 1) % vertices.count]
            let entry = corner + simd_normalize(prior - corner) * cutbacks[index]
            let exit = corner + simd_normalize(next - corner) * cutbacks[index]
            for step in 0...12 {
                let fraction = Double(step) / 12
                let inverse = 1 - fraction
                route.append(entry * (inverse * inverse)
                    + corner * (2 * fraction * inverse) + exit * (fraction * fraction))
            }
        }
        route.append(route[0])

        var cumulative = [0.0]
        for index in 1..<route.count {
            cumulative.append(cumulative[index - 1] + simd_distance(route[index - 1], route[index]))
        }
        points = route
        distances = cumulative
        length = cumulative[route.count - 1]
    }

    func marker(at progress: Double) -> Marker {
        let remainder = progress.truncatingRemainder(dividingBy: length)
        let wrapped = remainder < 0 ? remainder + length : remainder
        let next = distances.firstIndex { $0 > wrapped } ?? distances.count - 1
        let index = next - 1
        let segment = points[next] - points[index]
        let fraction = (wrapped - distances[index]) / (distances[next] - distances[index])
        return Marker(position: points[index] + segment * fraction, forward: simd_normalize(segment))
    }

    func sectorBoundary(_ index: Int) -> Double {
        (startDistance + sectorFractions[index] * length).truncatingRemainder(dividingBy: length)
    }

    func forwardCrossing(of boundary: Double, from old: Double, to new: Double) -> Double? {
        let change = new - old
        let travel = change - (change / length).rounded() * length
        guard travel > 0 else { return nil }
        let difference = boundary - old
        let remaining = difference > 0 ? difference : difference + length
        return remaining <= travel ? remaining / travel : nil
    }

    func projection(of position: Point) -> Projection {
        var bestDistanceSquared = Double.infinity
        var bestProgress = 0.0
        var bestCenter = Point.zero
        for index in 0..<(points.count - 1) {
            let start = points[index]
            let segment = points[index + 1] - start
            let fraction = min(1, max(0, simd_dot(position - start, segment) / simd_length_squared(segment)))
            let center = start + segment * fraction
            let distanceSquared = simd_distance_squared(center, position)
            if distanceSquared < bestDistanceSquared {
                bestDistanceSquared = distanceSquared
                bestProgress = distances[index] + fraction * (distances[index + 1] - distances[index])
                bestCenter = center
            }
        }
        return Projection(center: bestCenter, distance: sqrt(bestDistanceSquared), progress: bestProgress)
    }
}

struct DriveInput {
    var throttle = false
    var brake = false
    var steering = 0.0
    var allowsReverse = true
}

enum ThrottleMode: String, Codable, CaseIterable {
    case manual
    case automatic

    var title: String { self == .manual ? "Manuell" : "Auto-Gas" }
    var next: Self { self == .manual ? .automatic : .manual }

    func input(armed: Bool, gas: Bool, brake: Bool, reverse: Bool = false, steering: Double) -> DriveInput {
        if self == .manual { return DriveInput(throttle: gas, brake: brake, steering: steering) }
        guard armed else { return DriveInput(allowsReverse: false) }
        return DriveInput(throttle: !brake && !reverse, brake: brake || reverse, steering: steering,
                          allowsReverse: reverse && !brake)
    }

    func recordKey(for tune: DriveTune) -> String {
        self == .manual ? tune.recordKey : tune.recordKey + "/auto-gas-v1"
    }
}

enum DriveTune: String, Codable, CaseIterable {
    case standard
    case exitBoost

    var title: String { self == .standard ? "A · Standard" : "B · Mehr Antritt" }

    var recordKey: String {
        switch self {
        case .standard: "kieselring-v3/precise-v2"
        case .exitBoost: "kieselring-v3/exit-boost-v1"
        }
    }

    func engineMultiplier(at longitudinalSpeed: Double) -> Double {
        guard self == .exitBoost else { return 1 }
        let speed = max(0, longitudinalSpeed) * 0.96
        return 1 + 0.20 * min(1, max(0, (190 - speed) / 75))
    }
}

struct SlideTuning: Codable, Equatable {
    var rearPlay: Double
    var gripReturn: Double

    static let baseline = Self(rearPlay: 0.5, gripReturn: 0.5)
    static let maximumRearPlay = 4.0
    static let rotationTrial = Self(rearPlay: maximumRearPlay, gripReturn: baseline.gripReturn)
    static let timeTrial = Self(rearPlay: 2.5, gripReturn: baseline.gripReturn)

    fileprivate var rotationStrength: Double {
        max(0, min(Self.maximumRearPlay, rearPlay) - 1) / (Self.maximumRearPlay - 1)
    }

    fileprivate func lateralGripRate(steeringInput: Double, steering: Double) -> Double {
        let held = min(1, abs(steeringInput))
        let turned = min(1, abs(steering))
        let rear = min(1, max(0, rearPlay)) - 0.5
        let recovery = min(1, max(0, gripReturn)) - 0.5

        // Held steering builds slip. Opening the steering lets the tires catch it.
        return 10.5 - 13.5 * rear * held * turned + 15 * recovery * (1 - held)
    }
}

struct Car {
    // Sample a capsule along the car's centerline to contain the nose and rear wing as it turns.
    private static let collisionOffsets = [-6.0, 0, 6.0]
    private static let collisionRadius = 7.0

    var position: Point
    var heading: Double
    var velocity = Point.zero
    private var steering = 0.0
    private var brakeHold = 0.0
    private var slideLoad = 0.0

    init(marker: Track.Marker) {
        position = marker.position
        heading = marker.angle
    }

    var speed: Double { simd_length(velocity) }
    var forward: Point { Point(cos(heading), sin(heading)) }

    @discardableResult
    mutating func advance(_ input: DriveInput, on track: Track, step: Double, tune: DriveTune = .standard,
                          slide: SlideTuning = .baseline) -> Double {
        let previousPosition = position
        let previousHeading = heading
        let forwardSpeed = simd_dot(velocity, forward)
        steering += (input.steering - steering) * (1 - exp(-14 * step))
        let arcHandling = min(1, slide.rotationStrength * 3)
        let steeringDemand = steering * input.steering
        let cornerLoad = min(1, max(0, (steeringDemand - 0.55) / 0.45))
            * min(1, max(0, (forwardSpeed - 28) / 60))
        if steeringDemand < 0 || arcHandling == 0 {
            slideLoad = 0
        } else {
            let response = cornerLoad > slideLoad ? 7.0 : 15.0
            slideLoad += (cornerLoad - slideLoad) * (1 - exp(-response * step))
        }
        let speedFade = min(1, max(0, (225 - forwardSpeed) / 100))
        let turn = steering * Self.turnRate(forwardSpeed: forwardSpeed)
        let extraTurn = 1.35 * slide.rotationStrength * slideLoad * cornerLoad * speedFade
        heading += turn * (1 + extraTurn) * step

        let newForward = forward
        let side = Point(-newForward.y, newForward.x)
        var longitudinal = simd_dot(velocity, newForward)
        var lateral = simd_dot(velocity, side)

        if input.brake {
            if longitudinal > 0.6 {
                brakeHold = 0
                longitudinal = max(0, longitudinal - 305 * step)
            } else {
                brakeHold += step
                if input.allowsReverse && brakeHold >= 0.24 {
                    longitudinal = max(-55, longitudinal - 80 * step)
                } else {
                    longitudinal = min(0, longitudinal + 135 * step)
                }
            }
        } else {
            brakeHold = 0
            if input.throttle {
                let engine = 188 * max(0.16, 1 - max(0, longitudinal) / 380)
                longitudinal += engine * tune.engineMultiplier(at: longitudinal) * step
            }
        }

        longitudinal *= exp(-0.23 * step)
        longitudinal = min(285, longitudinal)
        let baseGrip = slide.lateralGripRate(steeringInput: input.steering, steering: steering)
        let frontGrip = 16 - 10.5 * slideLoad
        let gripRate = baseGrip + (frontGrip - baseGrip) * arcHandling * min(1, abs(input.steering))
        let requestedCorrection = abs(lateral) * (1 - exp(-gripRate * step))
        let correction = min(requestedCorrection, 630 * step)
        let sidewaysBeforeGrip = lateral
        lateral += lateral > 0 ? -correction : correction

        velocity = newForward * longitudinal + side * lateral
        if arcHandling > 0, !input.brake, longitudinal > 0, correction > 0 {
            // Recovering grip redirects travel. A smaller scrub loss remains at higher slip angles.
            let speedBeforeGrip = hypot(longitudinal, sidewaysBeforeGrip)
            let slipRatio = abs(sidewaysBeforeGrip) / speedBeforeGrip
            let targetSpeed = speedBeforeGrip * exp(-1.35 * slipRatio * step)
            let correctedSpeed = speed
            velocity *= 1 + arcHandling * (targetSpeed / correctedSpeed - 1)
        }
        position += velocity * step

        var impact = 0.0
        for _ in 0..<6 {
            guard let wall = penetration(on: track) else { return impact }
            position -= wall.normal * (wall.depth + 0.015)
            let outwardSpeed = simd_dot(velocity, wall.normal)
            guard outwardSpeed > 0 else { continue }
            let tangent = velocity - wall.normal * outwardSpeed
            let hardHit = outwardSpeed > 45 && outwardSpeed > speed * 0.33
            if impact == 0 && hardHit && simd_dot(forward, wall.normal) > 0.22 {
                steerAway(from: wall.normal, along: tangent, trackDirection: track.marker(at: wall.progress).forward)
            }
            impact = max(impact, outwardSpeed)
            let scrapeLoss = min(0.22, outwardSpeed * 0.0025)
            let kick = hardHit ? min(68, outwardSpeed * 0.32) : outwardSpeed * 0.13
            velocity = tangent * (1 - scrapeLoss) - wall.normal * kick
        }
        if let wall = penetration(on: track) {
            // If the correction is pinched between two edges, the last completed pose is safe.
            position = previousPosition
            heading = previousHeading
            let outwardSpeed = max(0, simd_dot(velocity, wall.normal))
            velocity -= wall.normal * outwardSpeed
        }
        return impact
    }

    static func turnRate(forwardSpeed: Double) -> Double {
        let speed = abs(forwardSpeed)
        let assist = max(0, 1 - speed / 84)
        let radius = 26 + speed * 0.25 - 18 * assist
        return forwardSpeed / radius
    }

    private mutating func steerAway(from normal: Point, along tangent: Point, trackDirection: Point) {
        let wallDirection = Point(-normal.y, normal.x)
        let preference = simd_length_squared(tangent) > 14 * 14 ? tangent : trackDirection
        let direction = simd_dot(preference, wallDirection) >= 0 ? wallDirection : -wallDirection
        let carDirection = forward
        let cross = carDirection.x * direction.y - carDirection.y * direction.x
        let angle = atan2(cross, simd_dot(carDirection, direction))
        heading += min(0.18, max(-0.18, angle))
    }

    func penetration(on track: Track) -> (depth: Double, normal: Point, progress: Double)? {
        let direction = forward
        let clearance = track.roadHalfWidth - Self.collisionRadius
        var deepest: (depth: Double, normal: Point, progress: Double)?
        for offset in Self.collisionOffsets {
            let sample = position + direction * offset
            let projection = track.projection(of: sample)
            let depth = projection.distance - clearance
            if depth > (deepest?.depth ?? 0) {
                deepest = (depth, (sample - projection.center) / projection.distance, projection.progress)
            }
        }
        return deepest
    }
}

struct LapRecord: Codable, Equatable {
    let time: Double
    let splits: [Double]
    var replay: [ReplaySample]? = nil

    func sectorTime(_ number: Int) -> Double? {
        guard number > 0 && number <= splits.count + 1 else { return nil }
        let end = number <= splits.count ? splits[number - 1] : time
        let start = number == 1 ? 0 : splits[number - 2]
        return end - start
    }
}

enum LapSetup: Equatable {
    case baseline
    case draft(rearPlay: Int, gripReturn: Int)

    init(draft: SlideTuning) {
        self = .draft(rearPlay: Int((draft.rearPlay * 100).rounded()),
                      gripReturn: Int((draft.gripReturn * 100).rounded()))
    }

    var tuning: SlideTuning {
        switch self {
        case .baseline: return .baseline
        case let .draft(rearPlay, gripReturn):
            return SlideTuning(rearPlay: Double(rearPlay) / 100, gripReturn: Double(gripReturn) / 100)
        }
    }

    func recordKey(base: String) -> String {
        switch self {
        case .baseline: return base
        case let .draft(rearPlay, gripReturn):
            let version = rearPlay > 100 ? "slide-v2" : "slide-v1"
            return "\(base)/\(version)/\(rearPlay)/\(gripReturn)"
        }
    }
}

struct LapSetupRun {
    private(set) var eligibleSetup: LapSetup?

    mutating func begin(with setup: LapSetup) { eligibleSetup = setup }

    mutating func use(_ setup: LapSetup) {
        if eligibleSetup != setup { eligibleSetup = nil }
    }
}

struct BestLaps {
    private let file: URL
    private var records: [String: LapRecord]
    private let earlierRecords: [String: LapRecord]
    private let comparableRecords: [[String: LapRecord]]
    private var hasPendingWrite = false

    init(file: URL, earlierFile: URL? = nil, comparableFiles: [URL] = []) {
        self.file = file
        records = Self.load(file)
        earlierRecords = earlierFile.map(Self.load) ?? [:]
        comparableRecords = comparableFiles.map(Self.load)
    }

    private static func load(_ file: URL) -> [String: LapRecord] {
        (try? JSONDecoder().decode([String: LapRecord].self, from: Data(contentsOf: file))) ?? [:]
    }

    func best(for tune: DriveTune, mode: ThrottleMode = .manual, setup: LapSetup = .baseline) -> LapRecord? {
        let key = setup.recordKey(base: mode.recordKey(for: tune))
        return ([records, earlierRecords] + comparableRecords).compactMap { $0[key] }.min { $0.time < $1.time }
    }

    func bestReplay(for tune: DriveTune, mode: ThrottleMode, setup: LapSetup) -> LapRecord? {
        let key = setup.recordKey(base: mode.recordKey(for: tune))
        return ([records, earlierRecords] + comparableRecords)
            .flatMap { [$0[key], $0[key + "/replay"]].compactMap { $0 } }
            .filter { GhostReplay(record: $0) != nil }
            .min { $0.time < $1.time }
    }

    mutating func migratePersonalRecords(for tune: DriveTune, mode: ThrottleMode, setup: LapSetup) throws {
        let key = setup.recordKey(base: mode.recordKey(for: tune))
        let replayKey = key + "/replay"
        let bestLap = best(for: tune, mode: mode, setup: setup)
        let replayLap = bestReplay(for: tune, mode: mode, setup: setup)
        if let bestLap, bestLap.time < (records[key]?.time ?? .infinity) {
            records[key] = bestLap
            hasPendingWrite = true
        }
        let existingGhostTime = records[replayKey].flatMap(GhostReplay.init(record:))?.duration
        if let replayLap, replayLap.time < (existingGhostTime ?? .infinity) {
            records[replayKey] = replayLap
            hasPendingWrite = true
        }
        try flushPersonalRecords()
    }
    var previousBest: (version: String, record: LapRecord)? {
        if let record = earlierRecords["kieselring-v2/precise-v1"] { return ("0.2", record) }
        if let record = earlierRecords["kieselring-v1/precise-v1"] { return ("0.1", record) }
        return nil
    }

    mutating func save(_ record: LapRecord, for tune: DriveTune, mode: ThrottleMode = .manual,
                       setup: LapSetup = .baseline) throws {
        records[setup.recordKey(base: mode.recordKey(for: tune))] = record
        try write()
    }

    mutating func recordPersonalLap(_ lap: LapRecord, for tune: DriveTune, mode: ThrottleMode, setup: LapSetup) throws {
        let key = setup.recordKey(base: mode.recordKey(for: tune))
        let improvesReplay = GhostReplay(record: lap) != nil
            && lap.time < (bestReplay(for: tune, mode: mode, setup: setup)?.time ?? .infinity)
        if lap.time < (best(for: tune, mode: mode, setup: setup)?.time ?? .infinity) {
            records[key] = lap
            hasPendingWrite = true
        }
        if improvesReplay {
            records[key + "/replay"] = lap
            hasPendingWrite = true
        }
        try flushPersonalRecords()
    }

    private mutating func flushPersonalRecords() throws {
        guard hasPendingWrite else { return }
        try write()
        hasPendingWrite = false
    }

    private func write() throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(records).write(to: file, options: .atomic)
    }
}

struct LapTimer {
    struct Split: Equatable {
        let number: Int
        let duration: Double
        let completedAt: Double
    }

    struct Event {
        let split: Split
        var completedLap: LapRecord?
    }

    private(set) var startedAt: Double?
    private(set) var splits: [Double] = []
    private(set) var lastLap: LapRecord?
    private let track: Track

    init(track: Track) { self.track = track }

    func elapsed(at time: Double) -> Double? { startedAt.map { max(0, time - $0) } }

    mutating func advance(from oldProgress: Double, to newProgress: Double,
                          time: Double, step: Double) -> Event? {
        let nextSector = startedAt == nil ? 0 : splits.count + 1
        let boundary = track.sectorBoundary(nextSector % track.sectorCount)
        guard let fraction = track.forwardCrossing(of: boundary, from: oldProgress, to: newProgress) else { return nil }
        let crossingTime = time + step * fraction
        guard let start = startedAt else {
            startedAt = crossingTime
            return nil
        }

        let elapsed = crossingTime - start
        let split = Split(number: nextSector, duration: elapsed - (splits.last ?? 0), completedAt: crossingTime)
        if nextSector == track.sectorCount {
            let record = LapRecord(time: elapsed, splits: splits)
            lastLap = record
            startedAt = crossingTime
            splits.removeAll(keepingCapacity: true)
            return Event(split: split, completedLap: record)
        }
        splits.append(elapsed)
        return Event(split: split)
    }
}

struct HairpinSession {
    let start: Double
    let finish: Double
    private(set) var startedAt: Double?
    private(set) var result: Double?

    init(track: Track) {
        start = track.projection(of: track.marker(at: track.outLapStart + 35).position).progress
        finish = track.startDistance - 65
    }

    func startingCar(on track: Track) -> Car {
        let marker = track.marker(at: track.outLapStart - 69)
        var car = Car(marker: marker)
        car.velocity = marker.forward * 100
        return car
    }

    func elapsed(at time: Double) -> Double? { result ?? startedAt.map { max(0, time - $0) } }

    mutating func advance(from old: Double, to new: Double, time: Double, step: Double, on track: Track) -> Double? {
        guard result == nil else { return nil }
        let boundary = startedAt == nil ? start : finish
        guard let fraction = track.forwardCrossing(of: boundary, from: old, to: new) else { return nil }
        let crossing = time + step * fraction
        if let startedAt {
            let duration = crossing - startedAt
            result = duration
            return duration
        }
        startedAt = crossing
        return nil
    }
}
