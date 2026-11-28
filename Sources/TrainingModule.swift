import Foundation

struct TrainingParameter: Codable, Equatable, Identifiable {
    enum Kind: String, Codable { case integer, decimal }

    let id: String
    let name: String
    let kind: Kind
    let defaultValue: Double
    let minimum: Double
    let maximum: Double
    let step: Double

    func normalized(_ value: Double) -> Double {
        guard value.isFinite else { return defaultValue }
        let clamped = min(maximum, max(minimum, value))
        return min(maximum, max(minimum, minimum + ((clamped - minimum) / step).rounded() * step))
    }
}

struct TrainingModuleDescriptor: Codable, Equatable {
    let version: Int
    let id: String
    let name: String
    let modelDescription: String
    let parameters: [TrainingParameter]

    var mutationParameter: TrainingParameter? { parameters.first { $0.id == "mutation" } }
}

struct TrainingModule: Identifiable {
    let descriptor: TrainingModuleDescriptor
    let script: URL?
    var id: String { descriptor.id }

    static let builtIn = TrainingModule(
        descriptor: .init(version: 1, id: "swift-evolution", name: "Evolutionsstrategie",
                          modelDescription: "Neuronales Netz · 8 Eingaben, 6 versteckte Neuronen, 2 Ausgaben",
                          parameters: [.init(id: "mutation", name: "Mutationsstärke", kind: .decimal,
                                             defaultValue: 0.065, minimum: 0.001, maximum: 0.110, step: 0.001)]),
        script: nil
    )

    static func load(from directory: URL) throws -> Self {
        let manifest = directory.appendingPathComponent("module.json")
        guard let bytes = try manifest.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              bytes <= 32_768 else { throw TrainingFailure("Die Modulbeschreibung ist zu groß.") }
        let data = try Data(contentsOf: manifest)
        let descriptor = try JSONDecoder().decode(TrainingModuleDescriptor.self, from: data)
        let entry = try JSONDecoder().decode(Entry.self, from: data).entryPoint ?? "train.py"
        guard descriptor.version == 1 else { throw TrainingFailure("Diese Modulversion wird nicht unterstützt.") }
        guard validID(descriptor.id), descriptor.id != builtIn.id,
              !descriptor.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, descriptor.name.count <= 64,
              !descriptor.modelDescription.isEmpty, descriptor.modelDescription.count <= 240,
              descriptor.parameters.count <= 12,
              Set(descriptor.parameters.map(\.id)).count == descriptor.parameters.count,
              descriptor.parameters.allSatisfy(validParameter),
              entry.hasSuffix(".py"), entry == (entry as NSString).lastPathComponent, !entry.contains("\\")
        else { throw TrainingFailure("Die Modulbeschreibung enthält ungültige Angaben.") }
        let script = directory.appendingPathComponent(entry)
        guard (try? script.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
            throw TrainingFailure("Das Python-Skript des Moduls fehlt.")
        }
        return .init(descriptor: descriptor, script: script)
    }

    private struct Entry: Decodable { let entryPoint: String? }

    private static func validID(_ id: String) -> Bool {
        id.range(of: "^[a-z][a-z0-9_-]{0,63}$", options: .regularExpression) != nil
    }

    private static func validParameter(_ parameter: TrainingParameter) -> Bool {
        let numbers = [parameter.minimum, parameter.maximum, parameter.step, parameter.defaultValue]
        return validID(parameter.id) && !parameter.name.isEmpty && parameter.name.count <= 60
            && numbers.allSatisfy { $0.isFinite && abs($0) <= 1_000_000 }
            && parameter.minimum < parameter.maximum
            && parameter.minimum...parameter.maximum ~= parameter.defaultValue
            && parameter.step >= 0.000_001 && parameter.step <= parameter.maximum - parameter.minimum
            && (parameter.kind != .integer || numbers.allSatisfy { $0 == $0.rounded() })
    }
}

struct TrainingObservation: Codable {
    let id: Int
    let x, y, heading, speed, progress, trackOffset, headingError, lookAheadAngle, farLookAheadAngle: Double
    let sector: Int
}

struct TrainingAction: Codable {
    let id: Int
    let steering: Int
    let brake: Bool

    var code: Int { steering + 1 + (brake ? 3 : 0) }
}

struct TrainingResult: Codable {
    let id, sector, impacts: Int
    let time: Double?
    let splits: [Double]
    let progress: Double
}

struct TrainingFailure: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { self.errorDescription = message }
}

protocol TrainingAlgorithm: AnyObject {
    func start(driverCount: Int, seed: UInt64, settings: [String: Double]) throws
    func actions(generation: Int, tick: Int, observations: [TrainingObservation]) throws -> [TrainingAction]
    func nextGeneration(_ generation: Int, results: [TrainingResult]) throws
    func close()
}
