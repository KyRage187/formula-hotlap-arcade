import Darwin
import Dispatch
import Foundation

/// Version 1 of the external algorithm protocol. Call from the training worker.
final class PythonTrainingModule: TrainingAlgorithm {
    private static let version = 1
    private static let maximumLineBytes = 256 * 1024
    private static let controlTimeout: UInt64 = 10_000_000_000
    private static let actionTimeout: UInt64 = 2_000_000_000

    private struct Start: Encodable {
        let type = "start"
        let version = PythonTrainingModule.version
        let driverCount: Int
        let seed: String
        let settings: [String: Double]
    }

    private struct ActionRequest: Encodable {
        let type = "actions"
        let generation: Int
        let tick: Int
        let observations: [TrainingObservation]
    }

    private struct GenerationRequest: Encodable {
        let type = "nextGeneration"
        let generation: Int
        let results: [TrainingResult]
    }

    private struct Response: Decodable {
        let type: String
        let version: Int?
        let actions: [TrainingAction]?
        let message: String?
    }

    private struct ModuleError: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    private let input: FileHandle
    private let output: FileHandle
    private let isCancelled: () -> Bool
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private var child: pid_t?
    private var bufferedOutput = Data()
    private var started = false

    init(script: URL, interpreter: URL? = nil, isCancelled: @escaping () -> Bool = { false }) throws {
        self.isCancelled = isCancelled
        let inputPipe = Pipe()
        let outputPipe = Pipe()
        input = inputPipe.fileHandleForWriting
        output = outputPipe.fileHandleForReading

        do {
            try Self.makeNonblocking(input)
            try Self.makeNonblocking(output)
            guard fcntl(input.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else {
                throw Self.systemError("Schreibschutz für die Python-Verbindung", code: errno)
            }
            child = try Self.spawn(script: script, interpreter: interpreter,
                                   stdin: inputPipe.fileHandleForReading.fileDescriptor,
                                   stdout: outputPipe.fileHandleForWriting.fileDescriptor)
            try inputPipe.fileHandleForReading.close()
            try outputPipe.fileHandleForWriting.close()
        } catch {
            close()
            throw error
        }
    }

    deinit { close() }

    func start(driverCount: Int, seed: UInt64, settings: [String: Double]) throws {
        try withCleanup {
            guard !started else { throw ModuleError("Das Python-Modul wurde bereits gestartet.") }
            let response = try request(Start(driverCount: driverCount, seed: String(seed), settings: settings),
                                       expecting: "ready", timeout: Self.controlTimeout)
            guard response.version == Self.version else {
                throw ModuleError("Das Python-Modul muss Protokollversion 1 bestätigen.")
            }
            started = true
        }
    }

    func actions(generation: Int, tick: Int, observations: [TrainingObservation]) throws -> [TrainingAction] {
        try withCleanup {
            guard started else { throw ModuleError("Das Python-Modul ist nicht bereit.") }
            let response = try request(ActionRequest(generation: generation, tick: tick, observations: observations),
                                       expecting: "actions", timeout: Self.actionTimeout)
            guard let actions = response.actions, actions.count == observations.count else {
                throw ModuleError("Das Python-Modul muss je beobachtetem Fahrer genau eine Aktion liefern.")
            }
            var byID: [Int: TrainingAction] = [:]
            for action in actions {
                guard (-1...1).contains(action.steering), byID.updateValue(action, forKey: action.id) == nil else {
                    throw ModuleError("Das Python-Modul hat ungültige oder doppelte Fahreraktionen geliefert.")
                }
            }
            return try observations.map { observation in
                guard let action = byID.removeValue(forKey: observation.id) else {
                    throw ModuleError("Eine Python-Aktion für Fahrer \(observation.id) fehlt.")
                }
                return action
            }
        }
    }

    func nextGeneration(_ generation: Int, results: [TrainingResult]) throws {
        try withCleanup {
            guard started else { throw ModuleError("Das Python-Modul ist nicht bereit.") }
            _ = try request(GenerationRequest(generation: generation, results: results),
                            expecting: "ack", timeout: Self.controlTimeout)
        }
    }

    func close() {
        try? input.close()
        try? output.close()
        guard let child else { return }
        self.child = nil
        started = false

        // Keep the leader unreaped until both signals have targeted its original process group.
        _ = Darwin.kill(-child, SIGTERM)
        Thread.sleep(forTimeInterval: 0.10)
        _ = Darwin.kill(-child, SIGKILL)
        if !Self.reap(child, options: WNOHANG) {
            DispatchQueue.global(qos: .utility).async { _ = Self.reap(child, options: 0) }
        }
    }

    private func withCleanup<Value>(_ operation: () throws -> Value) throws -> Value {
        do {
            return try operation()
        } catch {
            close()
            throw error
        }
    }

    private func request<Message: Encodable>(_ message: Message, expecting type: String,
                                              timeout: UInt64) throws -> Response {
        guard child != nil else { throw ModuleError("Die Python-Verbindung ist geschlossen.") }
        var line = try encoder.encode(message)
        guard line.count <= Self.maximumLineBytes else { throw Self.lineTooLong }
        line.append(0x0A)
        let deadline = DispatchTime.now().uptimeNanoseconds + timeout
        try write(line, deadline: deadline)
        let reply = try readLine(deadline: deadline)
        let response: Response
        do { response = try decoder.decode(Response.self, from: reply) }
        catch { throw ModuleError("Das Python-Modul hat eine ungültige JSON-Antwort gesendet.") }
        if response.type == "error" {
            let reason = response.message.map { String($0.prefix(300)) } ?? "unbekannter Fehler"
            throw ModuleError("Das Python-Modul meldet: \(reason)")
        }
        guard response.type == type else {
            throw ModuleError("Das Python-Modul hat den erwarteten Antworttyp „\(type)“ nicht gesendet.")
        }
        return response
    }

    private func write(_ line: Data, deadline: UInt64) throws {
        try line.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            var sent = 0
            while sent < bytes.count {
                try wait(for: Int16(POLLOUT), fd: input.fileDescriptor, deadline: deadline)
                let count = Darwin.write(input.fileDescriptor, base.advanced(by: sent), bytes.count - sent)
                if count > 0 {
                    sent += count
                } else if count < 0 {
                    let code = errno
                    if code == EINTR || code == EAGAIN { continue }
                    throw Self.systemError("Senden an das Python-Modul", code: code)
                } else {
                    throw ModuleError("Das Python-Modul nimmt keine Anfragen mehr an.")
                }
            }
        }
    }

    private func readLine(deadline: UInt64) throws -> Data {
        var line = Data()
        var chunk = [UInt8](repeating: 0, count: 4096)
        while true {
            if let newline = bufferedOutput.firstIndex(of: 0x0A) {
                let prefix = bufferedOutput.prefix(upTo: newline)
                guard line.count + prefix.count <= Self.maximumLineBytes else { throw Self.lineTooLong }
                line.append(prefix)
                bufferedOutput.removeSubrange(bufferedOutput.startIndex...newline)
                return line
            }
            guard line.count + bufferedOutput.count <= Self.maximumLineBytes else { throw Self.lineTooLong }
            line.append(bufferedOutput)
            bufferedOutput.removeAll(keepingCapacity: true)

            try wait(for: Int16(POLLIN), fd: output.fileDescriptor, deadline: deadline)
            let count = chunk.withUnsafeMutableBytes { bytes in
                Darwin.read(output.fileDescriptor, bytes.baseAddress, bytes.count)
            }
            if count > 0 {
                bufferedOutput.append(contentsOf: chunk.prefix(count))
            } else if count == 0 {
                throw ModuleError("Das Python-Modul wurde beendet, bevor es geantwortet hat.")
            } else {
                let code = errno
                if code != EINTR && code != EAGAIN { throw Self.systemError("Lesen vom Python-Modul", code: code) }
            }
        }
    }

    private static var lineTooLong: ModuleError { ModuleError("Eine Python-Nachricht überschreitet 256 KiB.") }

    private func wait(for events: Int16, fd: Int32, deadline: UInt64) throws {
        while true {
            guard !isCancelled() else { throw CancellationError() }
            let now = DispatchTime.now().uptimeNanoseconds
            guard now < deadline else { throw ModuleError("Zeitlimit für die Python-Antwort erreicht.") }
            let milliseconds = (deadline - now + 999_999) / 1_000_000
            var descriptor = pollfd(fd: fd, events: events, revents: 0)
            let result = Darwin.poll(&descriptor, 1, Int32(min(milliseconds, 50)))
            if result > 0 {
                guard descriptor.revents & Int16(POLLNVAL) == 0 else {
                    throw ModuleError("Die Python-Verbindung ist geschlossen.")
                }
                return
            }
            if result < 0 {
                let code = errno
                if code != EINTR { throw Self.systemError("Python-Verbindung", code: code) }
            }
        }
    }

    private static func makeNonblocking(_ handle: FileHandle) throws {
        let fd = handle.fileDescriptor
        let flags = fcntl(fd, F_GETFL)
        guard flags != -1, fcntl(fd, F_SETFL, flags | O_NONBLOCK) != -1 else {
            throw systemError("Nicht blockierende Python-Verbindung", code: errno)
        }
    }

    private static func spawn(script: URL, interpreter: URL?, stdin: Int32, stdout: Int32) throws -> pid_t {
        let command = interpreter?.path ?? "/usr/bin/env"
        let arguments = interpreter == nil ? [command, "python3", "-u", script.path] : [command, "-u", script.path]
        var argv = arguments.map { strdup($0) }
        defer { argv.forEach { free($0) } }
        guard argv.allSatisfy({ $0 != nil }) else { throw systemError("Python-Prozess starten", code: ENOMEM) }
        argv.append(nil)
        var environment = ProcessInfo.processInfo.environment
        environment["PYTHONIOENCODING"] = "utf-8"
        var envp = environment.map { strdup("\($0.key)=\($0.value)") }
        defer { envp.forEach { free($0) } }
        guard envp.allSatisfy({ $0 != nil }) else { throw systemError("Python-Prozess starten", code: ENOMEM) }
        envp.append(nil)

        var actions: posix_spawn_file_actions_t?
        try checkSpawn(posix_spawn_file_actions_init(&actions))
        defer { posix_spawn_file_actions_destroy(&actions) }
        try checkSpawn(posix_spawn_file_actions_adddup2(&actions, stdin, STDIN_FILENO))
        try checkSpawn(posix_spawn_file_actions_adddup2(&actions, stdout, STDOUT_FILENO))
        try checkSpawn(posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, "/dev/null", O_WRONLY, 0))
        try checkSpawn(posix_spawn_file_actions_addchdir_np(&actions, script.deletingLastPathComponent().path))

        var attributes: posix_spawnattr_t?
        try checkSpawn(posix_spawnattr_init(&attributes))
        defer { posix_spawnattr_destroy(&attributes) }
        try checkSpawn(posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT)))
        try checkSpawn(posix_spawnattr_setpgroup(&attributes, 0))

        var childID: pid_t = 0
        let status = argv.withUnsafeMutableBufferPointer { buffer in
            envp.withUnsafeMutableBufferPointer { variables in
                posix_spawn(&childID, command, &actions, &attributes, buffer.baseAddress!, variables.baseAddress!)
            }
        }
        try checkSpawn(status)
        return childID
    }

    private static func reap(_ child: pid_t, options: Int32) -> Bool {
        while true {
            let result = waitpid(child, nil, options)
            if result < 0 && errno == EINTR { continue }
            return result != 0
        }
    }

    private static func checkSpawn(_ status: Int32) throws {
        guard status == 0 else { throw systemError("Python-Prozess starten", code: status) }
    }

    private static func systemError(_ operation: String, code: Int32) -> ModuleError {
        let detail = String(cString: strerror(code))
        return ModuleError("\(operation) fehlgeschlagen (\(detail)).")
    }
}
