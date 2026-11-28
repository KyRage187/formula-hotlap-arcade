import Foundation

struct LocalDriverLibrary {
    let directory: URL

    func load() throws -> [TrainedDriver] {
        var seen = Set<String>()
        return try files().compactMap { entry in
            seen.insert(entry.driver.id).inserted ? entry.driver : nil
        }
    }

    func save(_ driver: TrainedDriver) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let existing = try files().first { $0.driver.id == driver.id }?.url
        let filename = driver.id.contains("/") ? UUID().uuidString : driver.id
        let conventional = directory.appendingPathComponent("\(filename).json")
        let available = FileManager.default.fileExists(atPath: conventional.path)
            ? directory.appendingPathComponent("\(UUID().uuidString).json") : conventional
        let file = existing ?? available
        try JSONEncoder().encode(driver).write(to: file, options: .atomic)
    }

    func trash(_ driver: TrainedDriver) throws {
        for entry in try files() where entry.driver.id == driver.id {
            try FileManager.default.trashItem(at: entry.url, resultingItemURL: nil)
        }
    }

    private func files() throws -> [(url: URL, driver: TrainedDriver)] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey]
        let urls: [URL]
        do {
            urls = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return []
        }
        let decoder = JSONDecoder()
        return urls.sorted { $0.lastPathComponent < $1.lastPathComponent }.compactMap { file in
            guard file.pathExtension == "json", let values = try? file.resourceValues(forKeys: keys),
                  values.isRegularFile == true, values.isSymbolicLink != true,
                  let data = try? Data(contentsOf: file), let driver = try? decoder.decode(TrainedDriver.self, from: data),
                  !driver.id.isEmpty, !driver.name.isEmpty, GhostReplay(record: driver.record) != nil else { return nil }
            return (file, driver)
        }
    }
}
