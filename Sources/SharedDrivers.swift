import Foundation

struct TrainingInputs: Codable {
    let candidateID: Int
    let actionCodes: [Int]
}

struct TrainedDriver: Codable, Identifiable {
    let id: String
    let name: String
    let modelType: String
    let generation: Int
    let record: LapRecord
    var shareInputs: TrainingInputs? = nil
}

struct SharedDriverEntry: Decodable, Identifiable {
    let id: UUID
    let name: String
    let time: Double
}

struct SharedDriversClient {
    let baseURL: URL

    private static let physics = "kieselring-arcade-250-50-v1"

    static func configured(in bundle: Bundle = .main) -> SharedDriversClient? {
        guard let address = bundle.object(forInfoDictionaryKey: "SharedDriversURL") as? String,
              let url = sharingAddress(address) else { return nil }
        return SharedDriversClient(baseURL: url)
    }

    static func address(_ input: String) -> URL? {
        let address = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parts = URLComponents(string: address),
              ["http", "https"].contains(parts.scheme?.lowercased() ?? ""),
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil,
              parts.query == nil, parts.fragment == nil, parts.path.isEmpty || parts.path == "/"
        else { return nil }
        return parts.url
    }

    static func sharingAddress(_ input: String) -> URL? {
        guard let url = address(input), let host = url.host?.lowercased() else { return nil }
        if url.scheme?.lowercased() == "https" { return url }
        return ["127.0.0.1", "localhost", "::1", "[::1]"].contains(host) ? url : nil
    }

    func list() async throws -> [SharedDriverEntry] {
        try await read()
    }

    func download(_ entry: SharedDriverEntry) async throws -> TrainedDriver {
        let driver: TrainedDriver = try await read(id: entry.id)
        guard UUID(uuidString: driver.id) == entry.id, driver.name == entry.name, driver.record.time == entry.time,
              driver.record.splits.count == Track.northLoop.sectorCount - 1, GhostReplay(record: driver.record) != nil
        else { throw ClientError.invalidResponse }
        return TrainedDriver(id: "shared-\(entry.id.uuidString.lowercased())", name: driver.name, modelType: driver.modelType,
                             generation: driver.generation, record: driver.record)
    }

    func publish(_ driver: TrainedDriver) async throws -> SharedDriverEntry {
        guard let inputs = driver.shareInputs else { throw ClientError.noInputs }
        let lap = VerifiedTrainingLap(generation: driver.generation, candidateID: inputs.candidateID,
                                      record: driver.record, actionCodes: inputs.actionCodes)
        let body = try JSONEncoder().encode(Submission(name: driver.name, physics: Self.physics, lap: lap))
        return try await read(body: body)
    }

    private func read<Value: Decodable>(id: UUID? = nil, body: Data? = nil) async throws -> Value {
        guard Self.sharingAddress(baseURL.absoluteString) != nil else { throw ClientError.insecureAddress }
        var endpoint = baseURL.appendingPathComponent("v1").appendingPathComponent("drivers")
        if let id { endpoint.appendPathComponent(id.uuidString.lowercased()) }
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        if let body {
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await URLSession.shared.data(for: request, delegate: RejectRedirects())
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200, 201: return try JSONDecoder().decode(Value.self, from: data)
        case 401: throw ClientError.accessDenied
        case 422: throw ClientError.replayRejected
        default: throw ClientError.invalidResponse
        }
    }

    private struct Submission: Encodable {
        let name: String
        let physics: String
        let lap: VerifiedTrainingLap
    }

    private final class RejectRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private enum ClientError: LocalizedError {
        case invalidResponse, accessDenied, replayRejected, noInputs, insecureAddress

        var errorDescription: String? {
            switch self {
            case .invalidResponse: "Der Server konnte die Anfrage nicht abschließen."
            case .accessDenied: "Der Dienst hat den Zugriff abgelehnt."
            case .replayRejected: "Der Server konnte diese Runde nicht reproduzieren."
            case .noInputs: "Zu dieser Runde fehlen die aufgezeichneten Eingaben."
            case .insecureAddress: "Die Fahrerfreigabe ist derzeit nicht verfügbar."
            }
        }
    }
}
