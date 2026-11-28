import Combine
import Foundation

enum TrainingPhase: Equatable {
    case ready, running, paused, complete, failed
}

struct TrainingCandidate: Codable, Identifiable {
    let id: Int
    let time: Double?
    let impacts: Int
    let sector: Int
    let samples: [ReplaySample]
    let record: LapRecord?
    let actionCodes: [Int]?
    var progress: Double? = nil

    var verifiedRecord: LapRecord? {
        guard let record, time == record.time, record.splits.count == Track.northLoop.sectorCount - 1,
              GhostReplay(record: record) != nil else { return nil }
        return record
    }

    var duration: Double { samples.last?.time ?? 0 }

    func shareInputs(generation: Int, legacyWinner: VerifiedTrainingLap?) -> TrainingInputs? {
        guard let verifiedRecord else { return nil }
        if let actionCodes {
            return TrainingInputs(candidateID: id, actionCodes: actionCodes)
        }
        guard let legacyWinner, legacyWinner.generation == generation,
              legacyWinner.candidateID == id, legacyWinner.record == verifiedRecord else { return nil }
        return TrainingInputs(candidateID: id, actionCodes: legacyWinner.actionCodes)
    }

    func pose(at elapsed: Double) -> (point: Point, heading: Double, finished: Bool)? {
        guard let first = samples.first, let last = samples.last else { return nil }
        if elapsed >= last.time { return (last.position, last.heading, true) }
        if elapsed <= first.time { return (first.position, first.heading, false) }
        var low = 0
        var high = samples.count - 1
        while low + 1 < high {
            let middle = (low + high) / 2
            if samples[middle].time <= elapsed { low = middle } else { high = middle }
        }
        let a = samples[low]
        let b = samples[high]
        let fraction = (elapsed - a.time) / (b.time - a.time)
        let turn = (b.heading - a.heading).remainder(dividingBy: 2 * .pi)
        return (a.position + (b.position - a.position) * fraction, a.heading + turn * fraction, false)
    }
}

struct TrainingGeneration: Codable, Identifiable {
    let generation: Int
    let population: Int
    let finished: Int
    let bestTime: Double?
    let candidates: [TrainingCandidate]
    var endReason: TrainingGenerationEndReason? = nil

    var id: Int { generation }
    var summary: TrainingGenerationSummary {
        .init(generation: generation, population: population, finished: finished,
              bestTime: candidates.compactMap { $0.verifiedRecord?.time }.min(),
              farthestProgress: candidates.compactMap(\.progress).max(), endReason: endReason)
    }
}

struct TrainingGenerationSummary {
    let generation, population, finished: Int
    let bestTime, farthestProgress: Double?
    let endReason: TrainingGenerationEndReason?
}

struct TrainingRunBest: Sendable {
    let generation: Int
    let time: Double
}

struct TrainingHistoryRun: Identifiable {
    let id: String
    let title: String
    let moduleName: String
    let driverCount: Int?
    let mutation: Double?
    var generations: [Int]
}

@MainActor
final class TrainingSession: ObservableObject {
    @Published private(set) var modules: [TrainingModule]
    @Published private(set) var selectedModuleID: String
    @Published var driverCount: Int {
        didSet { defaults.set(driverCount, forKey: "TrainingDriverCount") }
    }
    @Published private(set) var parameterValues: [String: Double] = [:]
    @Published private(set) var phase = TrainingPhase.ready
    @Published private(set) var message = ""
    @Published private(set) var currentRun: TrainingHistoryRun?
    @Published private(set) var archiveRun: TrainingHistoryRun?
    @Published private(set) var archives: [TrainingHistoryRun] = []
    @Published private(set) var live: TrainingLiveFrame?
    @Published private(set) var selection: Int?
    @Published private(set) var selectedGeneration: TrainingGeneration?
    private(set) var selectedSummary: TrainingGenerationSummary?
    @Published private(set) var isActive = false
    @Published private(set) var trainingSpeed: TrainingSpeed = .normal
    @Published private(set) var generationLimit: Int?
    @Published private(set) var latestSummary: TrainingGenerationSummary?
    @Published private(set) var recordedBest: TrainingRunBest?
    @Published private var archiveBest: TrainingRunBest?
    private(set) var legacyWinner: VerifiedTrainingLap?

    private struct Manifest: Codable {
        let module: TrainingModuleDescriptor
        let driverCount: Int
        let settings: [String: Double]
        let seed: String
        let startedAt: Date
    }

    private struct Launch {
        let module: TrainingModule
        let manifest: Manifest
        let seed: UInt64
    }

    private struct ArchivedBest: Decodable {
        let generation: Int
        let bestTime: Double?
    }

    private let runRoot: URL
    private let defaults: UserDefaults
    private var importedDirectories: [String: String]
    private let bundledModuleID: String?
    private var preferences: [String: [String: Double]]
    private var control: TrainingRunControl?
    private var pendingLaunch: Launch?
    private var terminationReply: (() -> Void)?

    init(bundledExample: URL?, runRoot: URL, defaults: UserDefaults = .standard) {
        self.runRoot = runRoot
        self.defaults = defaults
        let example = bundledExample.flatMap { try? TrainingModule.load(from: $0) }
        bundledModuleID = example?.id
        var available: [TrainingModule] = [.builtIn]
        if let example { available.append(example) }
        let directories = defaults.dictionary(forKey: "TrainingModuleDirectories") as? [String: String] ?? [:]
        for (id, path) in directories.sorted(by: { $0.key < $1.key }) where id != example?.id {
            if let module = try? TrainingModule.load(from: URL(fileURLWithPath: path, isDirectory: true)),
               module.id == id {
                available.append(module)
            }
        }
        modules = available
        importedDirectories = directories
        let savedID = defaults.string(forKey: "SelectedTrainingModule")
        selectedModuleID = available.first { $0.id == savedID }?.id ?? TrainingModule.builtIn.id
        let count = defaults.object(forKey: "TrainingDriverCount") as? Int ?? 32
        driverCount = (4...64).contains(count) ? count : 32
        var stored = defaults.dictionary(forKey: "TrainingModuleValues") as? [String: [String: Double]] ?? [:]
        if stored[TrainingModule.builtIn.id] == nil,
           let old = (defaults.object(forKey: "TrainingInitialMutation") as? NSNumber)?.doubleValue {
            stored[TrainingModule.builtIn.id] = ["mutation": old]
        }
        preferences = stored
        refreshParameterValues()
        archives = loadArchives()
    }

    var configurationModule: TrainingModule {
        modules.first { $0.id == selectedModuleID } ?? .builtIn
    }

    var currentModuleName: String { currentRun?.moduleName ?? configurationModule.descriptor.name }
    var displayedRun: TrainingHistoryRun? { archiveRun ?? currentRun }
    var displayedModuleName: String { archiveRun?.moduleName ?? currentModuleName }
    var runBest: TrainingRunBest? {
        if archiveRun != nil { return archiveBest }
        if let live, let time = live.drivers.compactMap(\.time).min(), time < (recordedBest?.time ?? .infinity) {
            return TrainingRunBest(generation: live.generation, time: time)
        }
        return recordedBest
    }
    var canEditSetup: Bool { !isStopping && (!isActive || phase == .paused) }
    var canStart: Bool { canEditSetup && (4...64).contains(driverCount) }
    var isStopping: Bool { control?.isStopped == true }
    var canControlGeneration: Bool {
        guard selection == nil, let index = live?.generation else { return false }
        return control?.canAdvance(index) == true
    }

    func selectModule(_ id: String) {
        guard canEditSetup, modules.contains(where: { $0.id == id }) else { return }
        selectedModuleID = id
        defaults.set(id, forKey: "SelectedTrainingModule")
        refreshParameterValues()
        if !isActive { phase = .ready }
        message = isActive ? "Pausiert" : ""
    }

    func setMutation(_ value: Double) {
        guard canEditSetup, let parameter = configurationModule.descriptor.mutationParameter else { return }
        let mutation = parameter.normalized(value)
        parameterValues[parameter.id] = mutation
        preferences[selectedModuleID] = [parameter.id: mutation]
        defaults.set(preferences, forKey: "TrainingModuleValues")
    }

    func importModule(from directory: URL) {
        guard canEditSetup else { return }
        do {
            let module = try TrainingModule.load(from: directory)
            guard module.id != bundledModuleID else {
                throw TrainingFailure("Diese Modul-ID gehört zur mitgelieferten Python-Vorlage.")
            }
            if let existing = modules.firstIndex(where: { $0.id == module.id }) {
                modules[existing] = module
            } else {
                modules.append(module)
            }
            importedDirectories[module.id] = directory.path
            defaults.set(importedDirectories, forKey: "TrainingModuleDirectories")
            selectModule(module.id)
        } catch {
            if !isActive { phase = .failed }
            message = "Modul konnte nicht geladen werden. \(error.localizedDescription)"
        }
    }

    func start() {
        guard canStart else { return }
        let module = configurationModule
        let seed = UInt64.random(in: .min ... .max)
        let manifest = Manifest(module: module.descriptor, driverCount: driverCount, settings: parameterValues,
                                seed: String(seed), startedAt: Date())
        let launch = Launch(module: module, manifest: manifest, seed: seed)
        if isActive {
            pendingLaunch = launch
            stop()
        } else {
            launchRun(launch)
        }
    }

    private func launchRun(_ launch: Launch) {
        let (module, manifest, seed) = (launch.module, launch.manifest, launch.seed)
        let id = UUID().uuidString
        let directory = runDirectory(id)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try JSONEncoder().encode(manifest).write(to: directory.appendingPathComponent("run.json"), options: .atomic)
        } catch {
            finish(error: "Der Lauf konnte nicht angelegt werden. \(error.localizedDescription)")
            return
        }

        let runControl = TrainingRunControl()
        control = runControl
        closeArchive()
        currentRun = .init(id: id, title: runTitle(module.descriptor.name, date: manifest.startedAt),
                           moduleName: module.descriptor.name, driverCount: manifest.driverCount,
                           mutation: manifest.settings["mutation"], generations: [])
        legacyWinner = nil
        selection = nil
        selectedGeneration = nil
        selectedSummary = nil
        live = nil
        latestSummary = nil
        recordedBest = nil
        generationLimit = nil
        trainingSpeed = .normal
        phase = .running
        message = "Generation 1 wird vorbereitet …"
        isActive = true
        refreshArchive()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let errorMessage: String?
            do {
                if !runControl.isStopped {
                    let algorithm: TrainingAlgorithm
                    if let script = module.script {
                        algorithm = try PythonTrainingModule(script: script, isCancelled: { runControl.isStopped })
                    } else {
                        algorithm = EvolutionTrainingAlgorithm()
                    }
                    try TrainingRunner.run(algorithm: algorithm, driverCount: manifest.driverCount, seed: seed,
                                           settings: manifest.settings, control: runControl) { [weak self] frame in
                        DispatchQueue.main.async { [weak self] in self?.receive(frame, from: runControl) }
                    } onGeneration: { [weak self] report in
                        try JSONEncoder().encode(report).write(
                            to: Self.reportURL(report.id, in: directory), options: .atomic
                        )
                        let summary = report.summary
                        DispatchQueue.main.async { [weak self] in self?.recordGeneration(summary, from: runControl) }
                    }
                }
                errorMessage = nil
            } catch {
                errorMessage = runControl.isStopped ? nil : error.localizedDescription
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.control === runControl else { return }
                self.finish(error: errorMessage)
            }
        }
    }

    func setTrainingSpeed(_ speed: TrainingSpeed) {
        guard let control, !control.isStopped else { return }
        control.setSpeed(speed)
        trainingSpeed = speed
    }

    @discardableResult
    func setGenerationLimit(_ value: Int?) -> Bool {
        guard selection == nil, let index = live?.generation,
              control?.setGenerationLimit(value, during: index) == true else { return false }
        generationLimit = value
        return true
    }

    func advanceGeneration() {
        guard selection == nil, let index = live?.generation, control?.advance(index) == true else { return }
        message = "Generation \(index) wird ausgewertet …"
    }

    func togglePause() {
        guard let control, !control.isStopped else { return }
        if phase == .paused {
            phase = .running
            message = ""
            control.setPaused(false)
        } else if phase == .running {
            control.setPaused(true)
            phase = .paused
            message = "Pausiert"
        }
    }

    func pauseForDeparture() {
        if phase == .running { togglePause() }
    }

    func stop() {
        guard let control, !control.isStopped else { return }
        control.stop()
        message = "Lauf wird beendet …"
    }

    func stopForTermination(reply: @escaping () -> Void) {
        pendingLaunch = nil
        terminationReply = reply
        stop()
    }

    func openArchive(_ id: String) {
        guard !isActive, let run = archives.first(where: { $0.id == id }) else { return }
        let file = runDirectory(id).appendingPathComponent("fastest-verified-v1.json")
        legacyWinner = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(VerifiedTrainingLap.self, from: $0) }
        archiveBest = nil
        archiveRun = run
        showGeneration(nil)
        message = ""
        showGeneration(run.generations.last)
        let directory = runDirectory(run.id)
        let id = run.id
        let generations = run.generations
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let decoder = JSONDecoder()
            var best: TrainingRunBest?
            for generation in generations {
                guard let bytes = try? Data(contentsOf: Self.reportURL(generation, in: directory)),
                      let report = try? decoder.decode(ArchivedBest.self, from: bytes),
                      report.generation == generation, let time = report.bestTime,
                      time > 0, time < (best?.time ?? .infinity) else { continue }
                best = TrainingRunBest(generation: generation, time: time)
            }
            let result = best
            DispatchQueue.main.async { [weak self] in
                guard self?.archiveRun?.id == id else { return }
                self?.archiveBest = result
            }
        }
    }

    func closeArchive() {
        guard archiveRun != nil else { return }
        archiveRun = nil
        archiveBest = nil
        legacyWinner = nil
        showGeneration(nil)
        message = ""
    }

    func showGeneration(_ id: Int?) {
        guard let id else {
            selection = nil
            selectedGeneration = nil
            selectedSummary = nil
            return
        }
        guard let run = displayedRun, run.generations.contains(id), selection != id else { return }
        do {
            let file = Self.reportURL(id, in: runDirectory(run.id))
            let report = try JSONDecoder().decode(TrainingGeneration.self, from: Data(contentsOf: file))
            guard report.id == id else { throw TrainingFailure("Die Generationsnummer stimmt nicht überein.") }
            selectedSummary = report.summary
            selection = id
            selectedGeneration = report
        } catch {
            message = "Generation \(id) konnte nicht geladen werden. \(error.localizedDescription)"
        }
    }

    private func receive(_ frame: TrainingLiveFrame, from source: TrainingRunControl) {
        guard control === source, !source.isStopped else { return }
        if frame.generation != live?.generation { message = phase == .paused ? "Pausiert" : "" }
        live = frame
    }

    private func recordGeneration(_ summary: TrainingGenerationSummary, from source: TrainingRunControl) {
        guard control === source else { return }
        currentRun?.generations.append(summary.generation)
        latestSummary = summary
        if let time = summary.bestTime, time < (recordedBest?.time ?? .infinity) {
            recordedBest = TrainingRunBest(generation: summary.generation, time: time)
        }
        refreshArchive()
    }

    private func finish(error: String?) {
        let reachedLimit = error == nil && control?.isStopped == false
            && generationLimit != nil && latestSummary?.generation == generationLimit
        control = nil
        isActive = false
        phase = error == nil ? .complete : .failed
        message = error ?? (reachedLimit ? "Generationslimit erreicht" : "Lauf beendet")
        if let launch = pendingLaunch {
            pendingLaunch = nil
            launchRun(launch)
            return
        }
        let reply = terminationReply
        terminationReply = nil
        reply?()
    }

    private func refreshParameterValues() {
        let descriptor = configurationModule.descriptor
        var settings = Dictionary(uniqueKeysWithValues: descriptor.parameters.map { ($0.id, $0.defaultValue) })
        if let parameter = descriptor.mutationParameter, let saved = preferences[selectedModuleID]?[parameter.id] {
            settings[parameter.id] = parameter.normalized(saved)
        }
        parameterValues = settings
    }

    private func refreshArchive() {
        guard let run = currentRun, !run.generations.isEmpty else { return }
        if let index = archives.firstIndex(where: { $0.id == run.id }) {
            archives[index] = run
        } else {
            archives.insert(run, at: 0)
        }
    }

    private func loadArchives() -> [TrainingHistoryRun] {
        let manager = FileManager.default
        let directories = (try? manager.contentsOfDirectory(at: runRoot, includingPropertiesForKeys: [.creationDateKey],
                                                            options: .skipsHiddenFiles)) ?? []
        return directories.compactMap { directory -> (TrainingHistoryRun, Date)? in
            let id = directory.lastPathComponent
            guard UUID(uuidString: id) != nil,
                  let files = try? manager.contentsOfDirectory(atPath: directory.path) else { return nil }
            let generations = files.compactMap { file -> Int? in
                guard file.hasPrefix("generation-"), file.hasSuffix(".json") else { return nil }
                return Int(file.dropFirst("generation-".count).dropLast(".json".count))
            }.sorted()
            guard !generations.isEmpty else { return nil }
            let manifest = (try? Data(contentsOf: directory.appendingPathComponent("run.json")))
                .flatMap { try? JSONDecoder().decode(Manifest.self, from: $0) }
            let date = manifest?.startedAt ?? (try? directory.resourceValues(forKeys: [.creationDateKey]).creationDate)
                ?? .distantPast
            let name = manifest?.module.name ?? "Evolutionsstrategie"
            return (.init(id: id, title: runTitle(name, date: date), moduleName: name,
                          driverCount: manifest?.driverCount, mutation: manifest?.settings["mutation"],
                          generations: generations), date)
        }.sorted { $0.1 > $1.1 }.map { $0.0 }
    }

    private func runTitle(_ name: String, date: Date) -> String {
        "\(name) · \(date.formatted(.dateTime.day().month().hour().minute()))"
    }

    private func runDirectory(_ id: String) -> URL { runRoot.appendingPathComponent(id, isDirectory: true) }

    nonisolated private static func reportURL(_ id: Int, in directory: URL) -> URL {
        directory.appendingPathComponent("generation-\(id).json")
    }
}
