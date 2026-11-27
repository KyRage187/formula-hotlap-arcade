import Foundation

struct SlideSetup: Codable {
    let name: String
    let tuning: SlideTuning
}

struct SlideSetups {
    private let file: URL
    private(set) var entries: [SlideSetup] = []

    init(file: URL, earlierFile: URL? = nil) {
        self.file = file
        let source = FileManager.default.fileExists(atPath: file.path) ? file : (earlierFile ?? file)
        if let data = try? Data(contentsOf: source),
           let saved = try? JSONDecoder().decode([SlideSetup].self, from: data) {
            entries = saved.filter {
                !$0.name.isEmpty && (0...SlideTuning.maximumRearPlay).contains($0.tuning.rearPlay)
                    && (0...1).contains($0.tuning.gripReturn)
            }
        }
    }

    mutating func save(_ setup: SlideSetup) throws {
        var updated = entries.filter { $0.name.caseInsensitiveCompare(setup.name) != .orderedSame }
        updated.append(setup)
        updated.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(updated).write(to: file, options: .atomic)
        entries = updated
    }
}
