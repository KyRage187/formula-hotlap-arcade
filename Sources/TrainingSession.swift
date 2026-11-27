import Combine
import Foundation

enum TrainingPhase: Equatable {
    case ready, running, paused, complete, failed
}

struct TrainingCandidate: Decodable, Identifiable {
    let id: Int
    let time: Double?
    let impacts: Int
    let sector: Int
    let samples: [ReplaySample]
    let record: LapRecord?

    var verifiedRecord: LapRecord? {
        guard let record, time == record.time, record.splits.count == Track.northLoop.sectorCount - 1,
              GhostReplay(record: record) != nil else { return nil }
        return record
    }

    var duration: Double { samples.last?.time ?? 0 }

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

struct TrainingGeneration: Decodable, Identifiable {
    let generation: Int
    let population: Int
    let finished: Int
    let bestTime: Double?
    let candidates: [TrainingCandidate]

    var id: Int { generation }
}

@MainActor
final class TrainingSession: ObservableObject {
    static let generationCount = 18

    @Published private(set) var generations: [TrainingGeneration] = []
    @Published private(set) var phase = TrainingPhase.ready
    @Published private(set) var message = ""
    let referenceTime: Double?

    private let executable: URL?
    private let baseline: URL?
    private let runRoot: URL
    private var process: Process?
    private var directory: URL?
    private var poller: Timer?
    private var stopping = false

    init(executable: URL?, baseline: URL?, runRoot: URL, referenceTime: Double?) {
        self.executable = executable
        self.baseline = baseline
        self.runRoot = runRoot
        self.referenceTime = referenceTime
        if let latest = try? Data(contentsOf: runRoot.appendingPathComponent("latest-run")),
           let id = UUID(uuidString: String(decoding: latest, as: UTF8.self)) {
            directory = runRoot.appendingPathComponent(id.uuidString, isDirectory: true)
            loadReports()
        }
    }

    var isActive: Bool { process != nil }
    var isStopping: Bool { stopping }

    func start() {
        guard process == nil else { return }
        guard let executable, FileManager.default.isExecutableFile(atPath: executable.path) else {
            phase = .failed
            message = "Der Trainer fehlt im App-Paket."
            return
        }
        guard let baseline, FileManager.default.isReadableFile(atPath: baseline.path) else {
            phase = .failed
            message = "Der Max-Trainingsstand fehlt im App-Paket."
            return
        }
        let runID = UUID().uuidString
        let output = runRoot.appendingPathComponent(runID, isDirectory: true)
        let log = output.appendingPathComponent("trainer.log")
        do {
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            try Data().write(to: log)
            let logHandle = try FileHandle(forWritingTo: log)
            defer { try? logHandle.close() }
            let child = Process()
            child.executableURL = executable
            let seed = UInt64.random(in: 0...UInt64.max)
            child.arguments = ["--live", "--generations", String(Self.generationCount), "--seed", String(seed),
                               "--from-model", baseline.path, "--output", output.path]
            child.standardInput = FileHandle.nullDevice
            child.standardOutput = logHandle
            child.standardError = logHandle
            try child.run()

            process = child
            directory = output
            generations = []
            phase = .running
            message = "Erste Generation wird ausgewertet."
            try? Data(runID.utf8).write(to: runRoot.appendingPathComponent("latest-run"), options: .atomic)
            poller = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.poll() }
            }
        } catch {
            phase = .failed
            message = "Der Trainer konnte nicht starten. \(error.localizedDescription)"
        }
    }

    func togglePause() {
        guard process?.isRunning == true, !stopping, let directory else { return }
        let marker = directory.appendingPathComponent("paused")
        do {
            if phase == .paused {
                try FileManager.default.removeItem(at: marker)
                phase = .running
                message = "Training läuft."
            } else {
                try Data().write(to: marker, options: .atomic)
                phase = .paused
                message = "Pause nach der laufenden Generation."
            }
        } catch {
            message = "Pause konnte nicht umgeschaltet werden. \(error.localizedDescription)"
        }
    }

    func pauseForDeparture() {
        if phase == .running { togglePause() }
    }

    func stop() {
        guard let process, process.isRunning, !stopping else { return }
        stopping = true
        message = "Training wird beendet."
        process.terminate()
    }

    private func loadReports() {
        guard let directory else { return }
        var updated = generations
        for index in 1...Self.generationCount where !updated.contains(where: { $0.generation == index }) {
            let file = directory.appendingPathComponent("generation-\(index).json")
            guard let data = try? Data(contentsOf: file),
                  let report = try? JSONDecoder().decode(TrainingGeneration.self, from: data),
                  report.generation == index else { continue }
            updated.append(report)
        }
        if updated.count != generations.count { generations = updated.sorted { $0.id < $1.id } }
    }

    private func poll() {
        let previousGeneration = generations.last?.id
        loadReports()
        if phase == .running, !stopping, let latest = generations.last, latest.id != previousGeneration {
            message = "Generation \(latest.id) ausgewertet."
        }
        guard let process, !process.isRunning else { return }
        poller?.invalidate()
        poller = nil
        self.process = nil

        if stopping {
            stopping = false
            phase = .complete
            message = "Training beendet. Fertige Generationen bleiben verfügbar."
        } else if process.terminationStatus == 0 {
            phase = .complete
            message = "Der Lauf ist abgeschlossen."
        } else {
            phase = .failed
            let log = directory.flatMap { try? String(contentsOf: $0.appendingPathComponent("trainer.log"), encoding: .utf8) }
            let detail = log?.split(whereSeparator: \.isNewline).last.map { String($0.prefix(220)) }
            message = detail.map { "Training abgebrochen. \($0)" } ?? "Der Trainer wurde unerwartet beendet."
        }
    }
}
