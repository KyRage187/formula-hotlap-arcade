import Foundation

final class EvolutionTrainingAlgorithm: TrainingAlgorithm {
    private var random = SeededRandom(state: 0)
    private var population: [MaxNetwork] = []
    private var mutation = 0.065

    func start(driverCount: Int, seed: UInt64, settings: [String: Double]) throws {
        random = SeededRandom(state: seed)
        mutation = settings["mutation"] ?? mutation
        population = (0..<driverCount).map { _ in
            MaxNetwork(weights: (0..<MaxNetwork.count).map { _ in Double.random(in: -0.45...0.45, using: &random) })
        }
    }

    func actions(generation: Int, tick: Int, observations: [TrainingObservation]) throws -> [TrainingAction] {
        observations.map { observation in
            let track = TrainingSimulation.track
            let features = [
                observation.headingError / .pi,
                observation.lookAheadAngle / .pi,
                observation.farLookAheadAngle / .pi,
                (observation.speed - 125) / 125,
                observation.trackOffset / track.roadHalfWidth,
                sin(observation.heading),
                cos(observation.heading),
                min(1, observation.progress / track.length)
            ]
            let code = population[observation.id - 1].action(for: features).code
            return .init(id: observation.id, steering: code % 3 - 1, brake: code >= 3)
        }
    }

    func nextGeneration(_ generation: Int, results: [TrainingResult]) throws {
        let leaders = results.sorted { a, b in
            switch (a.time, b.time) {
            case let (aTime?, bTime?) where aTime != bTime: return aTime < bTime
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil) where a.progress != b.progress: return a.progress > b.progress
            default:
                if a.impacts != b.impacts { return a.impacts < b.impacts }
                return a.id < b.id
            }
        }.prefix(max(1, population.count / 4))
        guard let fastest = leaders.first else { throw TrainingFailure("Die Generation enthält keine Ergebnisse.") }
        let parents = leaders.map { population[$0.id - 1] }
        var next = [population[fastest.id - 1]]
        while next.count < population.count {
            let parent = parents[Int.random(in: parents.indices, using: &random)]
            let weights = parent.weights.map { weight in
                let change = Double.random(in: -mutation...mutation, using: &random)
                    + Double.random(in: -mutation...mutation, using: &random)
                return maxClamp(weight + change, to: -8...8)
            }
            next.append(MaxNetwork(weights: weights))
        }
        population = next
    }

    func close() {}

    private struct SeededRandom: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var bits = state
            bits = (bits ^ (bits >> 30)) &* 0xBF58476D1CE4E5B9
            bits = (bits ^ (bits >> 27)) &* 0x94D049BB133111EB
            return bits ^ (bits >> 31)
        }
    }
}
