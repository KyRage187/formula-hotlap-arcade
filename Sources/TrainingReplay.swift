import Foundation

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

struct TrainingInputs: Codable {
    let candidateID: Int
    let actionCodes: [Int]
}
