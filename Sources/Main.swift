import AppKit
import SpriteKit
import SwiftUI

private final class RacingView: SKView {
    private var race: RaceScene? { scene as? RaceScene }

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        if let replay = scene as? ReplayScene, replay.handleKey(event.keyCode) { return }
        if race?.keyDown(event.keyCode, repeatKey: event.isARepeat) != true {
            super.keyDown(with: event)
        }
    }

    override func keyUp(with event: NSEvent) {
        if race?.keyUp(event.keyCode) != true { super.keyUp(with: event) }
    }
}

struct TrainedDriver: Codable {
    let id: String
    let name: String
    let modelType: String
    let generation: Int
    let record: LapRecord
}

private final class GameApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow?
    private var scene: RaceScene?
    private var racingView: RacingView?
    private var drivers: [TrainedDriver] = []
    private var trainingSession: TrainingSession?
    private var savedDriverDirectory: URL?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let mainItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Formula Hotlap beenden", action: #selector(NSApplication.terminate),
                        keyEquivalent: "q")
        mainItem.submenu = appMenu
        let menuBar = NSMenu()
        menuBar.addItem(mainItem)
        NSApp.mainMenu = menuBar

        let size = NSRect(x: 0, y: 0, width: 1120, height: 740)
        let window = NSWindow(contentRect: size, styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        window.title = version.map { "Formula Hotlap Arcade \($0)" } ?? "Formula Hotlap Arcade"
        window.backgroundColor = NSColor(srgbRed: 0.10, green: 0.08, blue: 0.12, alpha: 1)
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentAspectRatio = size.size
        window.contentMinSize = NSSize(width: 840, height: 555)
        window.collectionBehavior = [.fullScreenPrimary]
        window.delegate = self

        let view = RacingView(frame: size)
        view.preferredFramesPerSecond = 60
        view.ignoresSiblingOrder = false
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dataDirectory = support.appendingPathComponent("Formula Hotlap Arcade", isDirectory: true)
        let savedDrivers = dataDirectory.appendingPathComponent("trained-drivers", isDirectory: true)
        savedDriverDirectory = savedDrivers
        let builtInDrivers = Bundle.main.urls(forResourcesWithExtension: "json", subdirectory: "Drivers") ?? []
        let localDrivers = (try? FileManager.default.contentsOfDirectory(at: savedDrivers,
            includingPropertiesForKeys: nil))?.filter { $0.pathExtension == "json" } ?? []
        let driverFiles = builtInDrivers + localDrivers.sorted { $0.lastPathComponent < $1.lastPathComponent }
        var driverIDs: Set<String> = []
        drivers = driverFiles.compactMap { file in
            guard let data = try? Data(contentsOf: file),
                  let driver = try? JSONDecoder().decode(TrainedDriver.self, from: data),
                  !driver.id.isEmpty, !driver.name.isEmpty, GhostReplay(record: driver.record) != nil,
                  driverIDs.insert(driver.id).inserted else { return nil }
            return driver
        }
        let previousPreferences = UserDefaults(suiteName: "local.formulahotlap.arcade.navigation")
        let trainingPreferences = UserDefaults(suiteName: "local.formulahotlap.arcade.training")
        let carsPreferences = UserDefaults(suiteName: "local.formulahotlap.arcade.trainingcars")
        let savedRivalID = UserDefaults.standard.string(forKey: "RivalDriverID")
            ?? carsPreferences?.string(forKey: "RivalDriverID")
            ?? trainingPreferences?.string(forKey: "RivalDriverID")
            ?? previousPreferences?.string(forKey: "RivalDriverID") ?? "max"
        let rival = drivers.first { $0.id == savedRivalID } ?? drivers.first
        trainingSession = TrainingSession(
            executable: Bundle.main.url(forAuxiliaryExecutable: "MaxTrainer"),
            baseline: Bundle.main.url(forResource: "max-training-seed-v1", withExtension: "json"),
            runRoot: dataDirectory.appendingPathComponent("training-runs", isDirectory: true),
            referenceTime: drivers.first { $0.id == "max" }?.record.time
        )
        let scene = RaceScene(
            recordsFile: dataDirectory.appendingPathComponent("kieselring-arcade.json"),
            comparableRecordsFiles: ["kieselring-071.json", "kieselring-070.json", "kieselring-0618-arc.json"]
                .map { dataDirectory.appendingPathComponent($0) },
            rival: rival
        )
        scene.onMainMenu = { [weak self] in self?.showMenu() }
        self.scene = scene
        self.window = window
        racingView = view
        showMenu()
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func showMenu(screen: MainMenuView.Screen = .home) {
        guard let window, let scene else { return }
        racingView?.presentScene(nil)
        let size = window.contentLayoutRect.size
        let menu = MainMenuView(frame: NSRect(origin: .zero, size: size), best: scene.best,
                                personalGhost: scene.personalGhost, drivers: drivers, rival: scene.rival,
                                selection: scene.ghostChoice, followsCar: scene.startFollowsCar,
                                look: scene.look, screen: screen) { [weak self, weak scene] action in
            switch action {
            case .drive: self?.showRace()
            case .training: self?.showTraining()
            case .replay(let driver): self?.showReplay(driver)
            case .ghost(let choice): scene?.selectGhost(choice)
            case .rival(let driver): scene?.selectRival(driver)
            case .camera(let followsCar): scene?.setStartCamera(followsCar: followsCar)
            case .look(let look): scene?.setLook(look)
            }
        }
        window.contentView = menu
        window.makeFirstResponder(menu)
    }

    private func showTraining() {
        guard let window, let session = trainingSession else { return }
        let view = TrainingView(session: session) { [weak self] in
            session.pauseForDeparture()
            self?.showMenu(screen: .training)
        } onSave: { [weak self] generation, candidate, name in
            self?.saveDriver(generation: generation, candidate: candidate, name: name) ?? false
        }
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(origin: .zero, size: window.contentLayoutRect.size)
        window.contentView = hosting
        window.makeFirstResponder(hosting)
    }

    private func saveDriver(generation: TrainingGeneration, candidate: TrainingCandidate, name: String) -> Bool {
        guard let folder = savedDriverDirectory, let record = candidate.verifiedRecord else { return false }
        let displayName = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        guard !displayName.isEmpty else { return false }
        let driver = TrainedDriver(id: UUID().uuidString, name: displayName,
                                   modelType: "Max-Netz · Kandidat #\(candidate.id)",
                                   generation: generation.id, record: record)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(driver).write(to: folder.appendingPathComponent("\(driver.id).json"), options: .atomic)
            drivers.append(driver)
            return true
        } catch {
            return false
        }
    }

    private func showRace() {
        guard let window, let racingView, let scene else { return }
        window.contentView = racingView
        racingView.presentScene(scene)
        window.makeFirstResponder(racingView)
        scene.startFromMenu()
    }

    private func showReplay(_ driver: TrainedDriver) {
        guard let window, let racingView, let scene else { return }
        let originatingMenu = window.contentView as? MainMenuView
        let replay = ReplayScene(record: driver.record, driverName: driver.name, look: scene.look) { [weak self] in
            guard let self, let window = self.window else { return }
            if let originatingMenu {
                self.racingView?.presentScene(nil)
                window.contentView = originatingMenu
                window.makeFirstResponder(originatingMenu)
            } else {
                self.showMenu(screen: .training)
            }
        }
        window.contentView = racingView
        racingView.presentScene(replay)
        window.makeFirstResponder(racingView)
    }

    func windowDidResignKey(_ notification: Notification) {
        (racingView?.scene as? RaceScene)?.loseFocus()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { trainingSession?.stop() }
}

@main
struct FormulaHotlapApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = GameApp()
        app.setActivationPolicy(.regular)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
