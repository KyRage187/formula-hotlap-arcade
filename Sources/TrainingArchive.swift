import Combine
import Foundation

@MainActor
final class TrainingArchive: ObservableObject {
    @Published private(set) var generations: [TrainingGeneration] = []
    @Published private(set) var message = "Verbinde mit dem Trainingsserver …"
    private(set) var legacyWinner: VerifiedTrainingLap?

    private struct Manifest: Decodable {
        let id: String
        let physics: String
        let generations: [Int]
    }

    private var source: URL?
    private var runID: String?

    func follow(_ url: URL) async {
        if source != url {
            source = url
            runID = nil
            generations = []
            legacyWinner = nil
        }
        message = "Verbinde mit dem Trainingsserver …"
        while !Task.isCancelled {
            do {
                try await refresh(url)
                if let latest = generations.last {
                    message = "Verbunden · Generation \(latest.id) verfügbar"
                } else {
                    message = "Verbunden · Warte auf die erste fertige Generation."
                }
            } catch {
                if Task.isCancelled { return }
                if case ArchiveError.incompatible = error {
                    message = "Die Strecken- oder Physikversion des Servers passt nicht."
                } else {
                    message = "Server nicht erreichbar · Verbindung wird erneut versucht."
                }
            }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    private func refresh(_ url: URL) async throws {
        let manifest: Manifest = try await read("run", from: url)
        guard manifest.physics == "kieselring-arcade-250-50-v1" else { throw ArchiveError.incompatible }
        guard manifest.generations.allSatisfy({ (1...500).contains($0) }) else { throw ArchiveError.invalidResponse }
        try Task.checkCancellation()
        let previous = runID == manifest.id ? generations : []
        let loaded = Set(previous.map(\.id))
        let missing = Set(manifest.generations).subtracting(loaded)
        var incoming: [TrainingGeneration] = []
        for id in missing.sorted() {
            let generation: TrainingGeneration = try await read("generation-\(id).json", from: url)
            guard generation.id == id, generation.population > 0,
                  (0...generation.population).contains(generation.finished),
                  Set(generation.candidates.map(\.id)).count == generation.candidates.count
            else { throw ArchiveError.invalidResponse }
            incoming.append(generation)
        }
        let changed = runID != manifest.id || !incoming.isEmpty
        if changed {
            let winner: VerifiedTrainingLap? = try? await read("fastest-verified-v1.json", from: url)
            try Task.checkCancellation()
            legacyWinner = winner
        }
        try Task.checkCancellation()
        if changed {
            generations = (previous + incoming).sorted { $0.id < $1.id }
        }
        runID = manifest.id
    }

    private func read<Value: Decodable>(_ name: String, from url: URL) async throws -> Value {
        var request = URLRequest(url: url.appendingPathComponent("v1").appendingPathComponent(name))
        request.timeoutInterval = 3
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw ArchiveError.invalidResponse }
        return try JSONDecoder().decode(Value.self, from: data)
    }

    private enum ArchiveError: Error {
        case incompatible, invalidResponse
    }
}
