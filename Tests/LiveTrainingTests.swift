import Dispatch
import Foundation

private func require(_ condition: @autoclosure () -> Bool, _ description: String) {
    guard condition() else { fatalError(description) }
}

private final class FixtureAlgorithm: TrainingAlgorithm {
    enum Response: CaseIterable {
        case brake, missing, duplicate, unknownID, invalidSteering
    }

    let response: Response
    private let replay: [Int]?
    private(set) var startCount = 0
    private(set) var closeCount = 0
    private(set) var driverCount = 0
    private(set) var seed: UInt64?
    private(set) var settings: [String: Double] = [:]
    private(set) var completions: [(generation: Int, results: [TrainingResult])] = []
    private(set) var firstTickByGeneration: [Int: Int] = [:]
    private(set) var actionCalls = 0

    init(_ response: Response = .brake, replay: [Int]? = nil) {
        self.response = response
        self.replay = replay
    }

    func start(driverCount: Int, seed: UInt64, settings: [String: Double]) throws {
        startCount += 1
        self.driverCount = driverCount
        self.seed = seed
        self.settings = settings
    }

    func actions(generation: Int, tick: Int, observations: [TrainingObservation]) throws -> [TrainingAction] {
        actionCalls += 1
        if firstTickByGeneration[generation] == nil { firstTickByGeneration[generation] = tick }

        let ids = observations.map(\.id)
        require(!ids.isEmpty && Set(ids).count == ids.count, "Each live observation must have a unique driver ID")
        require(ids.allSatisfy { (1...driverCount).contains($0) }, "Observations contain only the generation's driver IDs")
        let code = replay.flatMap { $0.indices.contains(tick) ? $0[tick] : nil } ?? 4
        let actions = ids.map { TrainingAction(id: $0, steering: code % 3 - 1, brake: code >= 3) }
        switch response {
        case .brake: return actions
        case .missing: return Array(actions.dropLast())
        case .duplicate: return Array(actions.dropLast()) + [actions[0]]
        case .unknownID:
            return Array(actions.dropLast()) + [TrainingAction(id: driverCount + 1, steering: 0, brake: true)]
        case .invalidSteering:
            return Array(actions.dropLast()) + [TrainingAction(id: ids[ids.count - 1], steering: 2, brake: true)]
        }
    }

    func nextGeneration(_ generation: Int, results: [TrainingResult]) throws {
        completions.append((generation, results))
    }

    func close() { closeCount += 1 }
}

@main
private enum LiveTrainingTests {
    @MainActor
    static func main() async throws {
        try testModuleSetup()
        try testFiveColdStartGenerations()
        try testMalformedActions()
        try testStopAtOutlap()
        testPauseAndStop()
        try testAdvanceAndLimit(paused: false)
        try testAdvanceAndLimit(paused: true)
        try await testSessionReplacement()
        try testPythonProcess()
        if let path = CommandLine.arguments.dropFirst().first { try testLegacyLap(at: path) }
        print("PASS: module setup, fixture-only live training, DNF archives, Python failures, pause and stop")
    }

    @MainActor
    private static func testSessionReplacement() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "FormulaHotlap.SessionFixture.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let session = TrainingSession(bundledExample: nil, runRoot: root.appendingPathComponent("runs"),
                                      defaults: defaults)
        defer {
            session.stop()
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        func loadFixture(_ id: String) throws {
            let directory = root.appendingPathComponent(id)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let manifest = TrainingModuleDescriptor(version: 1, id: id, name: id,
                                                    modelDescription: "Fixed input fixture", parameters: [])
            try JSONEncoder().encode(manifest).write(to: directory.appendingPathComponent("module.json"))
            try """
            import json, sys
            for line in sys.stdin:
                msg = json.loads(line)
                kind = msg["type"]
                if kind == "start":
                    reply = {"type": "ready", "version": 1}
                elif kind == "nextGeneration":
                    reply = {"type": "ack"}
                else:
                    reply = {"type": "actions", "actions": [
                        {"id": row["id"], "steering": 0, "brake": True} for row in msg["observations"]]}
                print(json.dumps(reply), flush=True)
            """.write(to: directory.appendingPathComponent("train.py"), atomically: true, encoding: .utf8)
            session.importModule(from: directory)
        }
        func waitFor(_ check: () -> Bool) async throws {
            let deadline = Date(timeIntervalSinceNow: 5)
            while !check(), Date() < deadline { try await Task.sleep(nanoseconds: 10_000_000) }
            require(check(), "The expected fixture session state should arrive: \(session.message)")
        }
        try loadFixture("original-fixture")
        session.driverCount = 20
        session.start()
        try await waitFor { session.canControlGeneration }
        session.setTrainingSpeed(.quadruple)
        session.advanceGeneration()
        try await waitFor { session.live?.generation == 2 }
        let originalID = session.currentRun?.id
        session.pauseForDeparture()

        try loadFixture("draft-fixture")
        session.driverCount = 12
        require(session.phase == .paused && session.currentModuleName == "original-fixture"
            && session.configurationModule.id == "draft-fixture", "Editing the setup preserves the paused run")
        session.togglePause()
        try await waitFor { (session.live?.elapsed ?? 0) > 0 }
        require(session.live?.drivers.count == 20 && session.currentRun?.id == originalID
                && session.currentRun?.driverCount == 20,
                "The original driver count and run survive a resume")
        session.pauseForDeparture()
        session.start()
        try await waitFor { session.currentRun?.id != originalID && session.canControlGeneration }
        require(session.live?.generation == 1 && session.live?.drivers.count == 12
            && session.trainingSpeed == .normal && session.generationLimit == nil
            && session.currentModuleName == "draft-fixture", "An explicit replacement starts fresh with the draft")
        require(session.archives.contains { $0.id == originalID && $0.generations == [1] },
                "Replacing a paused run preserves its completed generations")
        session.stop()
        try await waitFor { !session.isActive }
        let currentID = session.currentRun?.id
        if let originalID {
            session.openArchive(originalID)
            require(session.currentRun?.id == currentID && session.displayedRun?.id == originalID
                && session.displayedModuleName == "original-fixture" && session.displayedRun?.driverCount == 20,
                    "An archive preserves the launch configuration and does not replace the session run")
            session.closeArchive()
            require(session.displayedRun?.id == currentID && session.live?.drivers.count == 12,
                    "Closing the archive restores the current run")
        }
    }

    @MainActor
    private static func testModuleSetup() throws {
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let suite = "FormulaHotlap.Tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let moduleID = "setup-test"
        defaults.set([moduleID: ["mutation": 0.3, "gain": 7]], forKey: "TrainingModuleValues")
        let mutation = TrainingParameter(id: "mutation", name: "Mutation", kind: .decimal,
                                         defaultValue: 0.1, minimum: 0.1, maximum: 0.5, step: 0.1)
        let gain = TrainingParameter(id: "gain", name: "Gain", kind: .integer,
                                     defaultValue: 3, minimum: 1, maximum: 10, step: 1)
        let manifest = temporary.appendingPathComponent("module.json")
        try Data("from pathlib import Path\nPath('launched').touch()\n".utf8)
            .write(to: temporary.appendingPathComponent("train.py"))
        let session = TrainingSession(bundledExample: nil, runRoot: temporary.appendingPathComponent("runs"),
                                      defaults: defaults)

        try JSONEncoder().encode(TrainingModuleDescriptor(version: 1, id: moduleID, name: "Setup Test",
                                                          modelDescription: "Fixture", parameters: [mutation, gain]))
            .write(to: manifest)
        session.importModule(from: temporary)
        require(session.configurationModule.descriptor.mutationParameter == mutation, "Declared mutation is editable")
        require(abs((session.parameterValues["mutation"] ?? 0) - 0.3) < 1e-9, "Saved mutation is restored")
        require(session.parameterValues["gain"] == 3, "Hidden values come from the manifest, even with old saved settings")
        session.setMutation(1)
        require(session.parameterValues == ["gain": 3, "mutation": 0.5], "Mutation clamps without changing module defaults")

        try JSONEncoder().encode(TrainingModuleDescriptor(version: 1, id: moduleID, name: "Setup Test",
                                                          modelDescription: "Fixture", parameters: [gain]))
            .write(to: manifest)
        session.importModule(from: temporary)
        session.setMutation(0.2)
        require(session.configurationModule.descriptor.mutationParameter == nil && session.parameterValues == ["gain": 3],
                "A module without mutation retains only its declared defaults")
        require(!session.isActive && !FileManager.default.fileExists(atPath: temporary.appendingPathComponent("launched").path),
                "Importing a module leaves its script unexecuted")
    }

    @MainActor
    private static func testFiveColdStartGenerations() throws {
        let algorithm = FixtureAlgorithm()
        let control = TrainingRunControl()
        let count = 20
        let driverIDs = Set(1...count)
        let settings = ["mutation": 0.075]
        let track = Track.northLoop
        let marker = track.marker(at: track.outLapStart)
        var generationStarts: [Int] = []
        var completed: [Int] = []
        var lastFrameGeneration = 0
        var lastFrameTime = 0.0
        var reports: [TrainingGeneration] = []

        do {
            try TrainingRunner.run(algorithm: algorithm, driverCount: count, seed: 187, settings: settings,
                                   control: control, paced: false, onFrame: { frame in
                require(frame.drivers.count == count && Set(frame.drivers.map(\.id)) == driverIDs,
                        "Every live frame keeps all 20 drivers addressable, including completed drivers")
                if frame.generation != lastFrameGeneration {
                    require(frame.generation == lastFrameGeneration + 1 && completed.count == frame.generation - 1,
                            "A generation starts only after the preceding generation report")
                    require(frame.elapsed == 0, "The first frame of every generation starts at simulation time zero")
                    require(frame.drivers.allSatisfy { driver in
                        abs(driver.x - marker.position.x) < 1e-9 && abs(driver.y - marker.position.y) < 1e-9
                            && abs(driver.heading - marker.angle) < 1e-9 && driver.time == nil
                            && !driver.done && driver.sector == 0 && driver.impacts == 0
                    }, "Every driver resets to the same fresh outlap pose and timing state")
                    generationStarts.append(frame.generation)
                } else {
                    require(frame.elapsed >= lastFrameTime, "Live simulation time never runs backward within a generation")
                }
                lastFrameGeneration = frame.generation
                lastFrameTime = frame.elapsed
            }, onGeneration: { generation in
                require(generation.generation == completed.count + 1 && generation.generation == lastFrameGeneration,
                        "Each generation produces one report after its live frames")
                require(generation.population == count && generation.finished == 0 && generation.bestTime == nil,
                        "An all-brake generation is a valid report with no completed laps")
                require(generation.candidates.count == count && Set(generation.candidates.map(\.id)) == driverIDs,
                        "All 20 DNF drivers appear in the archived generation")
                for candidate in generation.candidates {
                    require(candidate.time == nil && candidate.verifiedRecord == nil && candidate.sector == 0,
                            "An outlap-only DNF never becomes a verified lap")
                    guard let first = candidate.samples.first, let last = candidate.samples.last else {
                        fatalError("A DNF still has an archived attempt")
                    }
                    require(first.time == 0 && first.position == marker.position && last.time > 0,
                            "A DNF replay starts at the outlap and records its terminal state")
                    require(zip(candidate.samples, candidate.samples.dropFirst()).allSatisfy { $0.time < $1.time },
                            "All pose timestamps in the attempt are strictly ordered")
                    require(candidate.actionCodes.map { !$0.isEmpty && $0.allSatisfy { $0 == 4 } } == true,
                            "The full action trace is preserved for DNF drivers without making them shareable")
                }
                reports.append(generation)
                completed.append(generation.generation)
                if completed.count == 5 { control.stop() }
            })
        } catch is CancellationError {
            require(control.isStopped, "The fixture runner stops only on request")
        }

        require(generationStarts == Array(1...5) && completed == generationStarts,
                "Stopping after generation five prevents a sixth generation")
        require(algorithm.startCount == 1 && algorithm.closeCount == 1,
                "The algorithm opens and closes exactly once per run")
        require(algorithm.driverCount == count && algorithm.seed == 187 && algorithm.settings == settings,
                "The algorithm receives the selected population, seed and numeric settings")
        require(algorithm.firstTickByGeneration.count == 5
                && Set(algorithm.firstTickByGeneration.values).count == 1,
                "The algorithm tick index resets on every new generation")
        require(algorithm.completions.count >= 4 && algorithm.completions.count <= 5,
                "Every generation that breeds a successor reports its outcomes")
        for (index, completion) in algorithm.completions.enumerated() {
            require(completion.generation == index + 1 && Set(completion.results.map(\.id)) == driverIDs,
                    "Learning receives one outcome for each driver, with stable IDs")
            require(completion.results.allSatisfy {
                $0.time == nil && $0.splits.isEmpty && $0.sector == 0 && $0.impacts == 0 && $0.progress.isFinite
            }, "Learning can use finite DNF progress with no fabricated lap or sector times")
        }
        try checkArchive(reports)
    }

    @MainActor
    private static func checkArchive(_ reports: [TrainingGeneration]) throws {
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let id = UUID().uuidString
        let directory = temporary.appendingPathComponent(id)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporary) }
        for report in reports {
            try JSONEncoder().encode(report).write(to: directory.appendingPathComponent("generation-\(report.id).json"))
        }
        let session = TrainingSession(bundledExample: nil, runRoot: temporary)
        require(session.archives.first?.generations == [1, 2, 3, 4, 5], "The complete history is indexed on a fresh open")
        session.openArchive(id)
        require(session.currentRun == nil && session.displayedRun?.id == id,
                "Opening a saved run on fresh launch cannot create a current run")
        session.showGeneration(1)
        require(session.selectedGeneration?.id == 1, "The monitor can move to an earlier generation")
        session.showGeneration(5)
        let candidate = session.selectedGeneration?.candidates.first { $0.id == 10 }
        require(candidate?.pose(at: 0) != nil && candidate?.shareInputs(generation: 5, legacyWinner: nil) == nil,
                "Generation 5, driver 10 has an individual replay and a DNF cannot be shared")
        session.closeArchive()
        require(session.displayedRun == nil && session.selectedGeneration == nil && session.selection == nil,
                "Closing an archive clears the historical replay selection")
    }

    private static func testMalformedActions() throws {
        for response in FixtureAlgorithm.Response.allCases where response != .brake {
            let algorithm = FixtureAlgorithm(response)
            let control = TrainingRunControl()
            var acceptedReport = false
            do {
                try TrainingRunner.run(algorithm: algorithm, driverCount: 4, seed: 1, settings: [:],
                                       control: control, paced: false, onFrame: { _ in }, onGeneration: { _ in
                    acceptedReport = true
                    control.stop()
                })
                fatalError("Malformed actions should throw: \(response)")
            } catch {
                require(!acceptedReport && algorithm.actionCalls == 1,
                        "Reject malformed actions on the first affected tick without advancing the generation")
                require(algorithm.closeCount == 1, "Close the algorithm after rejecting malformed actions")
            }
        }
    }

    private static func testStopAtOutlap() throws {
        let algorithm = FixtureAlgorithm()
        let control = TrainingRunControl()
        var reports = 0
        do {
            try TrainingRunner.run(algorithm: algorithm, driverCount: 4, seed: 1, settings: [:],
                                   control: control, paced: false, onFrame: { frame in
                require(frame.generation == 1 && frame.elapsed == 0, "Only the initial outlap frame should be reported")
                control.stop()
            }, onGeneration: { _ in reports += 1 })
        } catch is CancellationError {
            require(control.isStopped, "The outlap cancellation comes from the stop request")
        }
        require(algorithm.actionCalls == 0 && reports == 0 && algorithm.closeCount == 1,
                "Stopping at the initial frame neither advances a tick nor saves an incomplete report")
    }

    private static func testPauseAndStop() {
        let control = TrainingRunControl()
        let entered = DispatchSemaphore(value: 0)
        let released = DispatchSemaphore(value: 0)
        control.setPaused(true)
        DispatchQueue.global().async {
            entered.signal()
            require(control.wait(until: DispatchTime.now().uptimeNanoseconds), "Resume should release a paused wait")
            released.signal()
        }
        require(entered.wait(timeout: .now() + .seconds(2)) == .success, "Pause fixture started")
        require(released.wait(timeout: .now() + .milliseconds(30)) == .timedOut, "Pause blocks an already due tick")
        control.setPaused(false)
        require(released.wait(timeout: .now() + .seconds(2)) == .success, "Resume wakes the paused worker")

        let stopped = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            let deadline = DispatchTime.now().uptimeNanoseconds + 30_000_000_000
            require(!control.wait(until: deadline), "Stop should wake a worker waiting for a future tick")
            stopped.signal()
        }
        control.stop()
        control.stop()
        require(control.isStopped && stopped.wait(timeout: .now() + .seconds(2)) == .success,
                "Stop is idempotent and interrupts waiting without reaching the deadline")
    }

    private static func testAdvanceAndLimit(paused: Bool) throws {
        let algorithm = FixtureAlgorithm()
        let control = TrainingRunControl()
        var starts: [Int] = []
        var reports: [TrainingGeneration] = []
        var requestedAdvance = false
        try TrainingRunner.run(algorithm: algorithm, driverCount: 20, seed: 187, settings: [:],
                               control: control, paced: false) { frame in
            if frame.elapsed == 0 {
                starts.append(frame.generation)
                if frame.generation == 1 {
                    require(control.setGenerationLimit(2, during: 1), "Can set limit from the first generation")
                    require(control.setGenerationLimit(nil, during: 1), "Can clear the limit")
                    require(control.setGenerationLimit(2, during: 1), "Can restore the limit")
                } else {
                    require(!control.advance(1), "A late duplicate cannot skip the next field")
                    require(!control.setGenerationLimit(1, during: 2), "Cannot stop after a past generation")
                    require(control.advance(2), "Boundary frame is available even while the runner is paused")
                    require(control.waitForTick(after: nil) == .advance,
                            "The final generation can be evaluated and stopped at the limit")
                }
            } else if frame.generation == 1 && !requestedAdvance {
                requestedAdvance = true
                control.setPaused(paused)
                require(control.advance(1), "An early request is accepted while running or paused")
                require(!control.advance(1), "A duplicate request for the same generation is rejected")
            }
        } onGeneration: { report in
            reports.append(report)
        }
        require(starts == [1, 2] && reports.map(\.id) == [1, 2], "The limit stops without starting a third field")
        require(reports.allSatisfy { $0.endReason == .early && $0.summary.finished == 0
            && $0.summary.bestTime == nil && $0.summary.farthestProgress == 0 },
            "Early unfinished fields are archived with progress and no invented lap time")
        require(reports[0].candidates.allSatisfy { $0.samples.count >= 2 && $0.actionCodes?.count == 4 },
                "A truncated attempt preserves its recorded inputs and last pose")
        require(algorithm.completions.map(\.generation) == [1, 2] && algorithm.actionCalls == 4
            && algorithm.completions.allSatisfy { $0.results.count == 20 },
            "Every early report reaches the module once, with all drivers and no extra paused steps")
    }

    private static func testPythonProcess() throws {
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let script = temporary.appendingPathComponent("fixture.py")
        let manifest = """
        {"version":1,"id":"fixture","name":"Fixture","modelDescription":"Protocol tests","entryPoint":"fixture.py",
         "parameters":[{"id":"fixture-value","name":"Fixture value","kind":"integer","defaultValue":7,
                        "minimum":1,"maximum":9,"step":1}]}
        """
        try manifest.write(to: temporary.appendingPathComponent("module.json"), atomically: true, encoding: .utf8)
        let prelude = """
        import json, sys, time
        from pathlib import Path
        Path("started").touch()
        for line in sys.stdin:
            m = json.loads(line)
            if m["type"] == "start":
                assert m["version"] == 1 and m["driverCount"] == 20
                assert m["seed"] == "18446744073709551615" and m["settings"] == {"fixture-value": 8}
                print('{"type":"ready","version":1}', flush=True)
            elif m["type"] == "nextGeneration":
                assert m["generation"] == 1 and len(m["results"]) == 20
                assert all(r["sector"] == 0 and r["progress"] >= 0 and r["splits"] == []
                           and "time" not in r for r in m["results"])
                print('{"type":"ack"}', flush=True)
            else:

        """
        let workingActions = """
                actions = [{"id": o["id"], "steering": 0, "brake": True} for o in m["observations"]]
                print(json.dumps({"type": "actions", "actions": actions}), flush=True)
        """
        try (prelude + workingActions).write(to: script, atomically: true, encoding: .utf8)
        let module = try TrainingModule.load(from: temporary)
        let marker = temporary.appendingPathComponent("started")
        require(!FileManager.default.fileExists(atPath: marker.path), "Reading a module does not execute it")
        let control = TrainingRunControl()
        let algorithm = try PythonTrainingModule(script: script, isCancelled: { control.isStopped })
        var report: TrainingGeneration?
        var generations: [Int] = []
        try TrainingRunner.run(algorithm: algorithm, driverCount: 20, seed: .max,
                               settings: ["fixture-value": 8], control: control, paced: false) { frame in
            if frame.elapsed == 0 {
                require(frame.drivers.count == 20, "Python start shows all 20 drivers")
                generations.append(frame.generation)
                if frame.generation == 2 { control.stop() }
            }
        } onGeneration: { report = $0 }
        require(generations == [1, 2] && report?.population == 20 && report?.finished == 0,
                "The empty finish list reaches Python before the visible reset")
        require(FileManager.default.fileExists(atPath: marker.path) && module.id == "fixture",
                "The local directory module executes only upon start")

        let observation = TrainingObservation(id: 1, x: 0, y: 0, heading: 0, speed: 0, progress: 0,
                                              trackOffset: 0, headingError: 0, lookAheadAngle: 0,
                                              farLookAheadAngle: 0, sector: 0)
        let failures = [
            ("        print('bad JSON', flush=True)", "ungültige JSON-Antwort"),
            ("        sys.exit(3)", "wurde beendet"),
            ("        time.sleep(30)", "Zeitlimit")
        ]
        for (python, expected) in failures {
            try (prelude + python + "\n").write(to: script, atomically: true, encoding: .utf8)
            let failing = try PythonTrainingModule(script: script)
            try failing.start(driverCount: 20, seed: .max, settings: ["fixture-value": 8])
            do {
                _ = try failing.actions(generation: 1, tick: 0, observations: [observation])
                fatalError("Invalid Python execution must throw")
            } catch {
                require(error.localizedDescription.contains(expected), "Wrong Python failure: \(error.localizedDescription)")
            }
        }
    }

    private static func testLegacyLap(at path: String) throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let legacy = try JSONDecoder().decode(VerifiedTrainingLap.self, from: data)
        require(TrainingSimulation.verifiedLap(codes: legacy.actionCodes) == legacy.record,
                "Incremental live simulation reproduces the old verified lap exactly")
        var sectorSimulation = TrainingSimulation(captureLap: false)
        let sectorPrefix = legacy.actionCodes.prefix { code in
            guard sectorSimulation.timer.splits.isEmpty else { return false }
            _ = sectorSimulation.advance(code)
            return true
        }
        let stoppedOnTrack = FixtureAlgorithm(replay: Array(sectorPrefix))
        let stopBeforeSecondRun = TrainingRunControl()
        try TrainingRunner.run(algorithm: stoppedOnTrack, driverCount: 4, seed: 1, settings: [:],
                               control: stopBeforeSecondRun, paced: false) { frame in
            if frame.generation == 2 { stopBeforeSecondRun.stop() }
        } onGeneration: { report in
            require(report.finished == 0, "A completed sector alone is insufficient for a lap")
        }
        require(stoppedOnTrack.completions.first?.results.allSatisfy {
            $0.time == nil && $0.sector >= 1 && !$0.splits.isEmpty && $0.progress > 0
        } == true, "A DNF after the first sector sends cumulative splits and measured progress")

        let control = TrainingRunControl()
        let algorithm = FixtureAlgorithm(replay: legacy.actionCodes)
        var generation: TrainingGeneration?
        try TrainingRunner.run(algorithm: algorithm, driverCount: 4, seed: 1, settings: [:], control: control,
                               paced: false, onFrame: { _ in }, onGeneration: { report in
            generation = report
            control.stop()
        })
        let dataRoundTrip = try JSONEncoder().encode(generation)
        let decoded = try JSONDecoder().decode(TrainingGeneration.self, from: dataRoundTrip)
        require(decoded.finished == 4 && decoded.bestTime == legacy.record.time, "Identical inputs record the same times")
        let candidate = decoded.candidates[0]
        guard let record = candidate.verifiedRecord,
              let inputs = candidate.shareInputs(generation: decoded.id, legacyWinner: nil) else {
            fatalError("The verified candidate is saveable")
        }
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temporary) }
        try LocalDriverLibrary(directory: temporary).save(.init(id: "fixture", name: "Fixture",
            modelType: "Fixture", generation: decoded.id, record: record, shareInputs: inputs))
        let reloaded = try LocalDriverLibrary(directory: temporary).load()
        require(reloaded.first?.record == legacy.record && reloaded.first?.shareInputs?.actionCodes == legacy.actionCodes,
                "A confirmed candidate reloads as a saved Ghost with the same inputs")
        for speed in [TrainingSpeed.normal, .quadruple] {
            let pacedControl = TrainingRunControl(speed: speed)
            let fixedInputs = FixtureAlgorithm(replay: legacy.actionCodes)
            try TrainingRunner.run(algorithm: fixedInputs, driverCount: 4, seed: 1, settings: [:],
                                   control: pacedControl, onFrame: { _ in }) { report in
                require(report.candidates.allSatisfy { $0.verifiedRecord == legacy.record },
                        "Simulation at \(speed.rawValue)× verifies the same time, splits and ghost")
                pacedControl.stop()
            }
        }
        print("Legacy verification reproduced \(legacy.record.time) s with \(legacy.actionCodes.count) actions")
    }
}
