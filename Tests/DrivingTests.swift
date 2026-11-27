import Foundation
import CoreGraphics
import simd

private func require(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() { fatalError(message) }
}

@main
struct DrivingTests {
    static let track = Track.northLoop
    static let step = 1.0 / 120

    static func cross(_ index: Int, at time: Double, reverse: Bool = false,
                      timer: inout LapTimer) -> LapTimer.Event? {
        let boundary = track.sectorBoundary(index)
        let direction = reverse ? -1.0 : 1.0
        return timer.advance(from: boundary - direction, to: boundary + direction, time: time, step: 0.01)
    }

    static func main() throws {
        try continuousLaps()
        try sharedBestLap()
        try testSetupLapRecords()
        try testPersonalGhostMigration()
        testGhostReplay()
        testPowerComparison()
        testAutomaticThrottle()
        testSlideTuning()
        testArcHandling()
        testPractice()
        try testSlideSetups()
        testTrailCurve()
        testLowSpeedHandling()
        testWallResponse()
        testBarrierAroundCircuit()
        driveClosedCircuit(forceWallContact: false)
        driveClosedCircuit(forceWallContact: true)
        driveClosedCircuit(forceWallContact: false, tune: .exitBoost)
        driveClosedCircuit(forceWallContact: false, slide: .timeTrial)
        print("PASS: standard and boost acceleration, automatic throttle, slide tuning, mode-specific records, hairpin timing, smooth trail and impact corners, race timing, barriers and ghost replays")
    }

    static func continuousLaps() throws {
        var timer = LapTimer(track: track)
        _ = cross(0, at: 1, reverse: true, timer: &timer)
        require(timer.startedAt == nil, "Crossing the line backwards does not start the clock")
        _ = cross(0, at: 4, timer: &timer)
        require(abs((timer.startedAt ?? 0) - 4.005) < 1e-6, "Interpolate the crossing inside its tick")

        _ = cross(0, at: 5, reverse: true, timer: &timer)
        _ = cross(0, at: 6, timer: &timer)
        require(abs((timer.startedAt ?? 0) - 4.005) < 1e-6, "A wrong-way detour does not reset the running clock")
        require(cross(2, at: 7, timer: &timer)?.split == nil, "Minisectors are recorded in order")

        for index in 1..<track.sectorCount {
            guard let split = cross(index, at: 4 + Double(index) * 3, timer: &timer)?.split else {
                fatalError("Expected minisector \(index)")
            }
            require(split.number == index && abs(split.duration - 3) < 1e-6, "Show the individual minisector time")
        }
        guard let event = cross(0, at: 22, timer: &timer), var first = event.completedLap else {
            fatalError("The complete first loop should count")
        }
        require(abs(first.time - 18) < 1e-6 && first.splits.count == 5, "Save all six minisector times")
        require(event.split.number == 6 && abs((first.sectorTime(6) ?? 0) - 3) < 1e-6, "Time the last minisector at the line")
        require(abs((timer.startedAt ?? 0) - 22.005) < 1e-6 && timer.splits.isEmpty, "Begin the next lap immediately")
        require(cross(1, at: 25, timer: &timer)?.split.number == 1, "Timing continues on the next lap")

        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let file = temporary.appendingPathComponent("best.json")
        let earlier = temporary.appendingPathComponent("earlier-best.json")
        defer { try? FileManager.default.removeItem(at: temporary) }
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        let legacy = LapRecord(time: 35.5, splits: [8.5, 18, 27])
        let recentLegacy = LapRecord(time: 32, splits: (1...11).map { Double($0) * 2.5 })
        try JSONEncoder().encode(["kieselring-v1/precise-v1": legacy, "kieselring-v2/precise-v1": recentLegacy]).write(to: earlier)
        let original = try Data(contentsOf: earlier)

        var store = BestLaps(file: file, earlierFile: earlier)
        require(store.best(for: .standard) == nil && store.previousBest?.version == "0.2" && store.previousBest?.record == recentLegacy,
                "The latest compatible display of older times is versioned")
        first.replay = [ReplaySample(time: 0, x: 3, y: 7, heading: 0.2),
                        ReplaySample(time: first.time, x: 3, y: 7, heading: 0.2)]
        try store.save(first, for: .standard)
        let restored = BestLaps(file: file, earlierFile: earlier)
        require(restored.best(for: .standard) == first && restored.previousBest?.record == recentLegacy, "New replay and old records survive reload")
        let savedEarlier = try Data(contentsOf: earlier)
        require(original == savedEarlier, "Saving a new best preserves the file used by older versions")
    }

    static func testLowSpeedHandling() {
        let creep = 15.0 / 0.96
        let speed = 120.0 / 0.96
        require(Car.turnRate(forwardSpeed: 0) == 0, "Steering at a standstill leaves the heading alone")
        require(Car.turnRate(forwardSpeed: creep) > 1.8 * creep / (26 + creep * 0.25),
                "Roll-speed steering is materially stronger")
        require(Car.turnRate(forwardSpeed: speed) == speed / (26 + speed * 0.25),
                "Fast-corner steering keeps the profile 1 response")

        let marker = track.marker(at: track.startDistance + 100)
        var car = Car(marker: marker)
        car.velocity = marker.forward * 12
        for _ in 0..<25 { car.advance(DriveInput(brake: true), on: track, step: step) }
        require(car.speed < 0.6, "A brief hold after braking stays stopped")
        for _ in 0..<24 { car.advance(DriveInput(brake: true), on: track, step: step) }
        require(simd_dot(car.velocity, marker.forward) < -5, "Sustained brake at a stop engages reverse")
    }

    static func sharedBestLap() throws {
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temporary) }
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        let current = temporary.appendingPathComponent("v4.json")
        let prior = temporary.appendingPathComponent("v3.json")
        let splits = [2.2, 4.1, 6.0, 7.7, 9.8]
        let recorded = LapRecord(time: 12, splits: splits,
                                 replay: [ReplaySample(time: 0, x: 4, y: 5, heading: 0),
                                          ReplaySample(time: 12, x: 4, y: 5, heading: 0)])
        let data = try JSONEncoder().encode(["kieselring-v3/precise-v2": recorded])
        try data.write(to: prior)
        var best = BestLaps(file: current, comparableFiles: [prior])
        require(best.best(for: .standard) == recorded, "The 0.3 record and ghost are imported into standard mode")
        require(best.best(for: .exitBoost) == nil, "Boost starts with its own records")
        require(best.best(for: .standard, mode: .automatic) == nil, "The manual lap is not imported into Auto-Gas")
        try best.save(LapRecord(time: 13, splits: splits), for: .standard)
        require(best.best(for: .standard) == recorded, "The faster comparable time remains active")
        let faster = LapRecord(time: 11, splits: splits)
        try best.save(faster, for: .exitBoost)
        try best.save(faster, for: .standard, mode: .automatic)
        let restored = BestLaps(file: current, comparableFiles: [prior])
        require(restored.best(for: .exitBoost) == faster && restored.best(for: .standard) == recorded,
                "Saving a boosted lap cannot overwrite the standard record")
        require(restored.best(for: .standard, mode: .automatic) == faster
            && restored.best(for: .exitBoost, mode: .automatic) == nil,
                "Auto-Gas restores the record only for its matching power profile")
        let earlierBytes = try Data(contentsOf: prior)
        require(earlierBytes == data, "The 0.3 save is read only")
    }

    static func testGhostReplay() {
        let samples = [ReplaySample(time: 0, x: 10, y: 5, heading: 3.10),
                       ReplaySample(time: 1, x: 90, y: 15, heading: -3.10),
                       ReplaySample(time: 2, x: 170, y: 25, heading: -2.80)]
        guard let ghost = GhostReplay(record: LapRecord(time: 2, splits: [], replay: samples)) else {
            fatalError("Ghost loads a valid recorded lap")
        }
        require(ghost.pose(at: -0.01) == nil, "The ghost does not appear during the outlap")
        require(ghost.pose(at: 0)?.position == samples[0].position, "Time zero starts at the recorded line crossing")
        guard let halfway = ghost.pose(at: 0.5) else { fatalError("Expected an interpolated pose") }
        require(halfway.position == Point(50, 10), "Interpolate motion on the recorded wall clock")
        require(abs(halfway.heading - .pi) < 1e-8, "A heading crossing ±π follows the short arc")
        require(ghost.pose(at: 1)?.sampleIndex == 1, "Dash accumulation progresses at completed replay samples")
        require(ghost.pose(at: 2)?.position == samples[2].position, "The ghost reaches its finish at the recorded time")
        require(ghost.pose(at: 2.1) == nil, "The ghost has completed its lap")
        require(GhostReplay(record: LapRecord(time: 4, splits: [], replay: samples)) == nil,
                "A mismatched recording does not load")
    }

    static func testPowerComparison() {
        let marker = track.marker(at: track.startDistance + 5)
        func measure(tune: DriveTune, from start: Double, until end: Double, gas: Bool) -> (Int, Point) {
            var car = Car(marker: marker)
            car.velocity = marker.forward * (start / 0.96)
            for tick in 1...300 {
                car.advance(DriveInput(throttle: gas, brake: !gas), on: track, step: step, tune: tune)
                if gas ? car.speed * 0.96 >= end : car.speed * 0.96 <= end { return (tick, car.position) }
            }
            fatalError("Test did not reach its speed")
        }
        let baseline = measure(tune: .standard, from: 55, until: 145, gas: true)
        let boosted = measure(tune: .exitBoost, from: 55, until: 145, gas: true)
        require(baseline.0 == 104 && boosted.0 == 85, "The two profiles reproduce the measured test")
        require(measure(tune: .standard, from: 190, until: 85, gas: false).1
            == measure(tune: .exitBoost, from: 190, until: 85, gas: false).1, "Braking remains identical")
        require(DriveTune.exitBoost.engineMultiplier(at: 200 / 0.96) == 1, "No boost at high speed")
    }

    static func testAutomaticThrottle() {
        let mode = ThrottleMode.automatic
        let waiting = mode.input(armed: false, gas: true, brake: false, steering: 0)
        require(!waiting.throttle && !waiting.brake, "Auto-Gas needs a deliberate start")

        let drive = mode.input(armed: true, gas: false, brake: false, steering: 1)
        require(drive.throttle && drive.steering == 1, "Once started, the car accelerates while the player steers")
        let brake = mode.input(armed: true, gas: true, brake: true, reverse: true, steering: 0)
        require(brake.brake && !brake.throttle && !brake.allowsReverse, "Brake overrides the throttle and reverse")

        let marker = track.marker(at: track.startDistance + 5)
        var car = Car(marker: marker)
        car.velocity = marker.forward * 12
        for _ in 0..<60 { car.advance(brake, on: track, step: step) }
        require(car.speed < 0.6, "Holding the brake after stopping does not engage reverse in Auto-Gas")
        let reverse = mode.input(armed: true, gas: false, brake: false, reverse: true, steering: 0)
        for _ in 0..<50 { car.advance(reverse, on: track, step: step) }
        require(simd_dot(car.velocity, marker.forward) < -5, "The explicit reverse control still moves the car backward")

        car = Car(marker: marker)
        let release = mode.input(armed: true, gas: false, brake: false, steering: 0)
        for _ in 0..<30 { car.advance(release, on: track, step: step) }
        require(simd_dot(car.velocity, marker.forward) > 10, "Releasing the brake restores automatic throttle")
    }

    static func testPractice() {
        var drill = HairpinSession(track: track)
        let first = drill.startingCar(on: track)
        let restarted = HairpinSession(track: track).startingCar(on: track)
        require(first.position == restarted.position && first.heading == restarted.heading
            && first.velocity == restarted.velocity && abs(first.speed - 100) < 1e-9,
                "Every practice run starts with the same rolling pose and velocity")
        require(first.penetration(on: track) == nil, "The rolling start clears both walls")
        _ = drill.advance(from: drill.start + 1, to: drill.start - 1, time: 0, step: 1, on: track)
        require(drill.startedAt == nil, "A backwards crossing cannot start practice")
        _ = drill.advance(from: drill.start - 1, to: drill.start + 1, time: 1, step: 1, on: track)
        require(drill.startedAt == 1.5, "The drill starts at the marked gate")
        let result = drill.advance(from: drill.finish - 1, to: drill.finish + 1, time: 4, step: 1, on: track)
        require(result == 3 && drill.elapsed(at: 20) == 3, "Practice freezes at its own finish line")
        require(HairpinSession(track: track).result == nil, "Restart clears only the current attempt")
    }

    static func testSlideSetups() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("setups.json")
        var setups = SlideSetups(file: file)
        let tuning = SlideTuning(rearPlay: 0.73, gripReturn: 0.29)
        try setups.save(SlideSetup(name: "Haarnadel", tuning: tuning))
        try setups.save(SlideSetup(name: "Basis", tuning: .baseline))
        let loaded = SlideSetups(file: file)
        require(loaded.entries.map(\.name) == ["Basis", "Haarnadel"]
            && loaded.entries.last?.tuning == tuning, "Named setups round-trip independently")
        try setups.save(SlideSetup(name: "haarnadel", tuning: .baseline))
        require(SlideSetups(file: file).entries.map(\.tuning) == [.baseline, .baseline],
                "Replacing a named setup does not duplicate it")
        let newFile = directory.appendingPathComponent("rotation.json")
        var imported = SlideSetups(file: newFile, earlierFile: file)
        require(imported.entries.count == 2, "Existing setups carry forward")
        try imported.save(SlideSetup(name: "Rotation", tuning: .rotationTrial))
        require(SlideSetups(file: newFile).entries.last?.tuning == .rotationTrial
            && SlideSetups(file: file).entries.count == 2,
                "The expanded range round-trips without changing the previous build's setups")
    }

    static func testSlideTuning() {
        let marker = track.marker(at: track.startDistance + 5)
        var entry = Car(marker: marker)
        entry.velocity = marker.forward * 100

        var straight = entry
        var tunedStraight = entry
        for _ in 0..<18 {
            straight.advance(DriveInput(throttle: true), on: track, step: step)
            tunedStraight.advance(DriveInput(throttle: true), on: track, step: step, slide: .rotationTrial)
        }
        require(straight.position == tunedStraight.position && straight.velocity == tunedStraight.velocity,
                "Slide sliders preserve acceleration on a straight from an aligned car")

        func sidewaysSpeed(of car: Car) -> Double {
            abs(simd_dot(car.velocity, Point(-car.forward.y, car.forward.x)))
        }

        for direction in [-1.0, 1.0] {
            let turn = DriveInput(throttle: true, steering: direction)
            var grip = entry
            var loose = entry
            var looseFastReturn = entry
            var rotation = entry
            for _ in 0..<30 {
                grip.advance(turn, on: track, step: step, slide: SlideTuning(rearPlay: 0, gripReturn: 0.5))
                loose.advance(turn, on: track, step: step, slide: SlideTuning(rearPlay: 1, gripReturn: 0.5))
                looseFastReturn.advance(turn, on: track, step: step, slide: SlideTuning(rearPlay: 1, gripReturn: 1))
                rotation.advance(turn, on: track, step: step, slide: .rotationTrial)
            }
            require(sidewaysSpeed(of: loose) > sidewaysSpeed(of: grip) + 1,
                    "More rear play creates measurable slip in either direction")
            require(loose.position == looseFastReturn.position && loose.velocity == looseFastReturn.velocity,
                    "Grip return does not affect the car while steering is fully held")
            require((rotation.heading - loose.heading) * direction > 0.10
                    && simd_dot(rotation.velocity - loose.velocity, marker.side) * direction > 10,
                    "The rotation trial points the nose and the actual path further into either turn")

            var releasedAt100 = rotation
            var releasedAt400 = rotation
            let release = DriveInput(throttle: true)
            releasedAt100.advance(release, on: track, step: step, slide: SlideTuning(rearPlay: 1, gripReturn: 0.5))
            releasedAt400.advance(release, on: track, step: step, slide: .rotationTrial)
            require(releasedAt100.heading == releasedAt400.heading && releasedAt400.speed >= releasedAt100.speed,
                    "Opening immediately stops extra rotation and retains more speed while grip redirects travel")

            var slowReturn = loose
            var baselineReturn = loose
            var fastReturn = loose
            var fastReturnWithRearGrip = loose
            for _ in 0..<18 {
                let release = DriveInput(throttle: true)
                slowReturn.advance(release, on: track, step: step, slide: SlideTuning(rearPlay: 1, gripReturn: 0))
                baselineReturn.advance(release, on: track, step: step)
                fastReturn.advance(release, on: track, step: step, slide: SlideTuning(rearPlay: 1, gripReturn: 1))
                fastReturnWithRearGrip.advance(release, on: track, step: step,
                                              slide: SlideTuning(rearPlay: 0, gripReturn: 1))
            }
            require(sidewaysSpeed(of: slowReturn) > sidewaysSpeed(of: baselineReturn) + 1
                    && sidewaysSpeed(of: baselineReturn) > sidewaysSpeed(of: fastReturn) + 1,
                    "Grip return controls how quickly the rear settles after letting go")
            require(fastReturn.position == fastReturnWithRearGrip.position
                    && fastReturn.velocity == fastReturnWithRearGrip.velocity,
                    "Rear play does not affect the car once the steering is released")
        }
    }

    static func testArcHandling() {
        func angle(from start: Point, to end: Point) -> Double {
            atan2(start.x * end.y - start.y * end.x, simd_dot(start, end))
        }

        let straight = track.marker(at: track.startDistance + 40)
        var car = Car(marker: straight)
        car.velocity = straight.forward * 145
        let turn = ThrottleMode.automatic.input(armed: true, gas: false, brake: false, steering: 1)
        for _ in 0..<10 { car.advance(turn, on: track, step: step, slide: .timeTrial) }
        let tapSlip = angle(from: car.velocity, to: car.forward)
        require(angle(from: straight.forward, to: car.velocity) > 0.025 && tapSlip < 0.065,
                "A short keyboard tap starts a small arc with little slip")
        for _ in 10..<35 { car.advance(turn, on: track, step: step, slide: .timeTrial) }
        let heldSlip = angle(from: car.velocity, to: car.forward)
        require(heldSlip > tapSlip + 0.10 && angle(from: straight.forward, to: car.velocity) > 0.32,
                "An extended input builds slip while the path continues into the turn")

        let cases = [(curve: 1, approach: 10.0, speed: 180.0, heldTicks: 26),
                     (curve: 11, approach: 12.0, speed: 115.0, heldTicks: 54),
                     (curve: 18, approach: 12.0, speed: 100.0, heldTicks: 54)]
        for test in cases {
            let entry = track.marker(at: track.distances[13 * test.curve] - test.approach)
            var corner = Car(marker: entry)
            corner.velocity = entry.forward * test.speed
            for _ in 0..<test.heldTicks {
                require(corner.advance(turn, on: track, step: step, slide: .timeTrial) == 0, "The turn-in stays off the wall")
            }
            let peakSlip = abs(angle(from: corner.velocity, to: corner.forward))
            let speedAtRelease = corner.speed
            for _ in 0..<18 {
                require(corner.advance(DriveInput(throttle: true), on: track, step: step, slide: .timeTrial) == 0,
                        "The recovery stays off the wall")
            }
            require(abs(angle(from: corner.velocity, to: corner.forward)) < peakSlip * 0.65,
                    "Opening tightens the alignment through fast, right-angle and hairpin curves")
            require(corner.speed >= speedAtRelease * 0.97, "Grip recovery carries speed under Auto-Gas")
        }
    }

    static func testTrailCurve() {
        func directions(impact: Bool) -> (CGPoint, CGPoint) {
            var curve = TrailCurve(spacing: 1)
            curve.append(Point(0, 0))
            curve.append(Point(12, 0), impact: impact)
            curve.append(Point(21, 8))
            curve.append(Point(22, 20))
            var controls: [[CGPoint]] = []
            curve.visible()?.applyWithBlock { element in
                guard element.pointee.type == .addCurveToPoint else { return }
                let points = element.pointee.points
                controls.append([points[0], points[1], points[2]])
            }
            require(controls.count == 3, "The trail interpolates the sample points with cubic curves")
            return (controls[0][1], controls[1][0])
        }
        let smooth = directions(impact: false)
        require(smooth.0.y < 0 && smooth.1.y > 0, "An ordinary bend shares one tangent")
        let hit = directions(impact: true)
        require(hit.0.y == 0 && hit.1.y > 0, "A wall hit keeps a visible break in direction")
    }

    static func testWallResponse() {
        let marker = track.marker(at: track.startDistance + 100)
        for side in [-1.0, 1.0] {
            var glancing = Car(marker: marker)
            glancing.position += marker.side * (side * 19.8)
            glancing.velocity = marker.forward * 155 + marker.side * (side * 82)
            let priorSpeed = glancing.speed
            require(glancing.advance(DriveInput(), on: track, step: step) > 50, "The wall registers glancing impact")
            require(glancing.penetration(on: track) == nil, "The whole car remains inside the road")
            require(glancing.speed < priorSpeed && simd_dot(glancing.velocity, marker.forward) > 80,
                    "A scrape costs speed and preserves forward movement")
            require(simd_dot(glancing.velocity, marker.side * side) < 0, "Impact sends the car back toward the track")

            var headOn = Car(marker: marker)
            headOn.heading += side * .pi / 2
            headOn.position += marker.side * (side * 13.8)
            headOn.velocity = marker.side * (side * 285)
            require(headOn.advance(DriveInput(), on: track, step: step) > 240, "A full-speed head-on impact cannot tunnel")
            require(headOn.penetration(on: track) == nil && headOn.speed < 80, "Head-on contact is contained and slows the car")
            require(simd_dot(headOn.velocity, marker.side * side) < -55, "A strong hit gives a larger kick toward the road")
            require(simd_dot(headOn.forward, marker.forward) > 0.12, "A head-on hit angles the nose down the track")
        }
    }

    static func testBarrierAroundCircuit() {
        for progress in stride(from: 0.0, to: track.length, by: 14) {
            let marker = track.marker(at: progress)
            for side in [-1.0, 1.0] {
                var car = Car(marker: marker)
                car.heading += side * .pi / 2
                car.velocity = marker.side * (side * 285)
                var hitBarrier = false
                for _ in 0..<60 {
                    if car.advance(DriveInput(throttle: true), on: track, step: step) > 12 {
                        hitBarrier = true
                    }
                    require(car.penetration(on: track) == nil, "No gap in the wall at distance \(progress), side \(side)")
                }
                require(hitBarrier, "A perpendicular drive meets the barrier at distance \(progress), side \(side)")
            }
        }
    }

    static func testSetupLapRecords() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let olderFile = directory.appendingPathComponent("legacy.json")
        let currentFile = directory.appendingPathComponent("current.json")
        var older = BestLaps(file: olderFile)
        let baseline = LapRecord(time: 42, splits: [])
        try older.save(baseline, for: .standard, mode: .automatic)
        let baseKey = ThrottleMode.automatic.recordKey(for: .standard)
        try JSONEncoder().encode([baseKey: baseline, baseKey + "/slide-v1/250/50": LapRecord(time: 30, splits: [])])
            .write(to: olderFile)
        var records = BestLaps(file: currentFile, comparableFiles: [olderFile])
        let draft = LapSetup(draft: .timeTrial)
        let alternate = LapSetup(draft: .rotationTrial)
        require(records.best(for: .standard, mode: .automatic, setup: draft) == nil,
                "Draft never inherits baseline or older handling records")
        let lap = LapRecord(time: 41, splits: [])
        try records.save(lap, for: .standard, mode: .automatic, setup: draft)
        try records.save(LapRecord(time: 39, splits: []), for: .standard, mode: .automatic, setup: alternate)
        let restored = BestLaps(file: currentFile, comparableFiles: [olderFile])
        require(restored.best(for: .standard, mode: .automatic) == baseline
                && restored.best(for: .standard, mode: .automatic, setup: draft) == lap
                && restored.best(for: .standard, mode: .automatic, setup: alternate)?.time == 39,
                "A and each exact B setup retain independent records after relaunch")
        require(restored.best(for: .standard, mode: .automatic, setup: LapSetup(draft: .baseline)) == nil,
                "B never shares A's record even if their setups have identical values")

        var timer = LapTimer(track: track)
        var run = LapSetupRun()
        _ = cross(0, at: 10, timer: &timer)
        run.begin(with: draft)
        run.use(draft)
        require(run.eligibleSetup == draft, "Resuming with the same setup preserves eligibility")
        run.use(alternate)
        run.use(draft)
        for sector in 1..<track.sectorCount {
            _ = cross(sector, at: 10 + Double(sector) * 5, timer: &timer)
        }
        let mixed = cross(0, at: 40, timer: &timer)
        require(abs((mixed?.completedLap?.time ?? 0) - 30) < 1e-9 && run.eligibleSetup == nil,
                "A mixed setup still produces a full lap time and cannot enter the record store")
        run.begin(with: draft)
        require(run.eligibleSetup == draft && timer.startedAt == mixed?.split.completedAt,
                "The next timed lap is immediately eligible for the active setup")
    }

    static func testPersonalGhostMigration() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let olderFile = directory.appendingPathComponent("old.json")
        let currentFile = directory.appendingPathComponent("current.json")
        let setup = LapSetup(draft: .timeTrial)
        var older = BestLaps(file: olderFile)
        let oldBest = LapRecord(time: 10.8013449314, splits: [2, 4, 6, 8, 9])
        try older.save(oldBest, for: .standard, mode: .automatic, setup: setup)
        var records = BestLaps(file: currentFile, comparableFiles: [olderFile])
        func recordedLap(_ time: Double) -> LapRecord {
            LapRecord(time: time, splits: [2, 4, 6, 8, 9], replay: [
                ReplaySample(time: 0, x: 200, y: 174, heading: 0),
                ReplaySample(time: time, x: 200, y: 174, heading: 0)
            ])
        }
        require(records.bestReplay(for: .standard, mode: .automatic, setup: setup) == nil,
                "A time-only best does not become a ghost")
        try records.recordPersonalLap(recordedLap(12), for: .standard, mode: .automatic, setup: setup)
        records = BestLaps(file: currentFile, comparableFiles: [olderFile])
        require(records.best(for: .standard, mode: .automatic, setup: setup) == oldBest
                && records.bestReplay(for: .standard, mode: .automatic, setup: setup)?.time == 12,
                "A slower first ghost and the legacy PB both survive relaunch")
        try records.recordPersonalLap(recordedLap(11), for: .standard, mode: .automatic, setup: setup)
        try records.recordPersonalLap(recordedLap(13), for: .standard, mode: .automatic, setup: setup)
        require(records.bestReplay(for: .standard, mode: .automatic, setup: setup)?.time == 11,
                "Only a faster replay replaces the personal ghost")
        try records.recordPersonalLap(recordedLap(10), for: .standard, mode: .automatic, setup: setup)
        let reopened = BestLaps(file: currentFile, comparableFiles: [olderFile])
        require(reopened.best(for: .standard, mode: .automatic, setup: setup)?.time == 10
                && reopened.bestReplay(for: .standard, mode: .automatic, setup: setup)?.time == 10,
                "A new replay-backed PB updates both records")

        let canonicalFile = directory.appendingPathComponent("kieselring-arcade.json")
        var canonical = BestLaps(file: canonicalFile, comparableFiles: [olderFile, currentFile])
        try canonical.migratePersonalRecords(for: .standard, mode: .automatic, setup: setup)
        let migrated = BestLaps(file: canonicalFile)
        require(migrated.best(for: .standard, mode: .automatic, setup: setup)?.time == 10
                && migrated.bestReplay(for: .standard, mode: .automatic, setup: setup)?.time == 10,
                "Migrated PB and ghost load without the version-specific source files")
    }

    static func driveClosedCircuit(forceWallContact: Bool, tune: DriveTune = .standard, slide: SlideTuning = .baseline) {
        var car = Car(marker: track.marker(at: track.outLapStart))
        var previousProgress = track.projection(of: car.position).progress
        var timer = LapTimer(track: track)
        var practice = HairpinSession(track: track)
        var trace = LapTrace()
        var laps = 0
        var impactCount = 0
        var approachTime: Double?

        for tick in 0..<14_000 {
            let projection = track.projection(of: car.position)
            let lookAhead = max(18, car.speed * 0.21)
            let target = track.marker(at: projection.progress + lookAhead)
            let direction = simd_normalize(target.position - car.position)
            let error = atan2(car.forward.x * direction.y - car.forward.y * direction.x,
                              simd_dot(car.forward, direction))
            let present = track.marker(at: projection.progress)
            let ahead = track.marker(at: projection.progress + 65)
            let bend = acos(min(1, max(-1, simd_dot(present.forward, ahead.forward))))
            let targetSpeed = max(48, 117 / (1 + 2.7 * bend))
            let deliberatelySteerIntoWall = forceWallContact && timer.startedAt != nil && impactCount == 0
            let steering = min(1, max(-1, error * 3.8))
            let input = deliberatelySteerIntoWall
                ? DriveInput(throttle: true, steering: 1)
                : slide == .timeTrial
                    ? ThrottleMode.automatic.input(armed: true, gas: false, brake: car.speed > targetSpeed + 8, steering: steering)
                    : DriveInput(throttle: car.speed < targetSpeed, brake: car.speed > targetSpeed + 8, steering: steering)

            let previousCar = car
            let impact = car.advance(input, on: track, step: step, tune: tune, slide: slide) > 12
            if impact { impactCount += 1 }
            require(car.penetration(on: track) == nil, "The car stays inside the track for the entire drive")
            let progress = track.projection(of: car.position).progress
            let time = Double(tick) * step
            _ = practice.advance(from: previousProgress, to: progress, time: time, step: step, on: track)
            let event = timer.advance(from: previousProgress, to: progress, time: time, step: step)
            let replay = trace.advance(from: previousCar, to: car, tickStart: time, step: step,
                                       lapStart: timer.startedAt, impact: impact)
            if approachTime == nil, let crossing = timer.startedAt {
                approachTime = crossing
                require(event == nil && trace.samples.first?.time == 0, "Start the clock and recording together after the untimed approach")
                require(practice.result.map { $0 > 0 && $0 < crossing } == true, "The marked training section can be driven in full")
            }
            previousProgress = progress

            if let record = event?.completedLap {
                laps += 1
                require(record.splits.count == 5, "Racing records include all minisectors")
                guard let replay, let first = replay.first, let last = replay.last, let newLap = trace.samples.first else {
                    fatalError("Completed laps include a replay and immediately open another")
                }
                require(first.time == 0 && abs(last.time - record.time) < 1e-9, "Replay matches both timing crossings")
                require(last.position == newLap.position && newLap.time == 0, "Consecutive traces share only the crossing")
                require(replay.count > 30 && zip(replay, replay.dropFirst()).allSatisfy { $0.time < $1.time },
                        "Replay timestamps stay strictly ordered")
                print("\(tune.rawValue) lap \(laps): \(String(format: "%.3f", record.time)) s (\(impactCount) wall impacts so far)")
                if laps == 2 { break }
            }
        }

        require(laps == 2, "Two consecutive physical laps finish, including the run with contacts")
        require(approachTime.map { (1...12).contains($0) } == true, "The warm-up is only the closing part of the circuit")
        if forceWallContact { require(impactCount > 0, "The deliberate wall contact took place") }
    }
}
