import AppKit
import SpriteKit
import SwiftUI

private final class GameWindow: NSWindow {
    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            if contentView is NSHostingView<TrainingView>,
               let editor = firstResponder as? NSTextView, editor.isFieldEditor,
               let field = editor.delegate as? NSTextField, field.window === self,
               !field.bounds.contains(field.convert(event.locationInWindow, from: nil)) {
                makeFirstResponder(nil)
            }
        default:
            break
        }
        super.sendEvent(event)
    }
}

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

private final class GameApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow?
    private var scene: RaceScene?
    private var racingView: RacingView?
    private var drivers: [TrainedDriver] = []
    private var driverLibrary: LocalDriverLibrary?
    private var trainingSession: TrainingSession?
    private let sharedDriversClient = SharedDriversClient.configured()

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
        let window = GameWindow(contentRect: size, styleMask: [.titled, .closable, .miniaturizable, .resizable],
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
        let library = LocalDriverLibrary(directory: dataDirectory.appendingPathComponent("trained-drivers", isDirectory: true))
        driverLibrary = library
        drivers = (try? library.load()) ?? []
        let previousPreferences = UserDefaults(suiteName: "local.formulahotlap.arcade.navigation")
        let trainingPreferences = UserDefaults(suiteName: "local.formulahotlap.arcade.training")
        let carsPreferences = UserDefaults(suiteName: "local.formulahotlap.arcade.trainingcars")
        let verifiedPreferences = UserDefaults(suiteName: "local.formulahotlap.arcade.trainingverified")
        let serverPreferences = UserDefaults(suiteName: "local.formulahotlap.arcade.trainingserver")
        let sharingPreferences = UserDefaults(suiteName: "local.formulahotlap.arcade.sharedrivers")
        let internetPreferences = UserDefaults(suiteName: "local.formulahotlap.arcade.internetsharing")
        let menuPreferences = UserDefaults(suiteName: "local.formulahotlap.arcade.trainingmenus")
        let libraryPreferences = UserDefaults(suiteName: "local.formulahotlap.arcade.driverlibrary")
        let layoutPreferences = UserDefaults(suiteName: "local.formulahotlap.arcade.driverlibrarylayout")
        let preferences: [UserDefaults?] = [.standard, layoutPreferences, libraryPreferences, menuPreferences, internetPreferences, sharingPreferences, serverPreferences, verifiedPreferences,
                                            carsPreferences, trainingPreferences, previousPreferences]
        for key in ["TrainingDriverCount", "TrainingInitialMutation"] where UserDefaults.standard.object(forKey: key) == nil {
            if let saved = preferences.dropFirst().compactMap({ $0?.object(forKey: key) }).first {
                UserDefaults.standard.set(saved, forKey: key)
            }
        }
        trainingSession = TrainingSession(
            bundledExample: Bundle.main.url(forResource: "PythonTrainingExample", withExtension: nil),
            runRoot: dataDirectory.appendingPathComponent("training-runs", isDirectory: true)
        )
        let savedRivalID = preferences.compactMap { $0?.string(forKey: "RivalDriverID") }.first
        let rival = drivers.first { $0.id == savedRivalID }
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

    private func showMenu(screen: MainMenuView.Screen = .home, driverNotice: String? = nil) {
        guard let window, let scene else { return }
        racingView?.presentScene(nil)
        let size = window.contentLayoutRect.size
        let menu = MainMenuView(frame: NSRect(origin: .zero, size: size), best: scene.best,
                                drivers: drivers, rival: scene.rival, followsCar: scene.startFollowsCar,
                                look: scene.look, screen: screen, driverNotice: driverNotice) { [weak self, weak scene] action in
            switch action {
            case .drive: self?.showRace()
            case .training: self?.showTraining()
            case .sharedDrivers: self?.showSharedDrivers()
            case .share(let driver): self?.showSharedDrivers(publishing: driver)
            case .deleteDriver(let driver): self?.deleteDriver(driver)
            case .replay(let driver): self?.showReplay(driver)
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
        } onSave: { [weak self] generation, candidate, name, inputs in
            guard let record = candidate.verifiedRecord, !name.isEmpty else { return false }
            return self?.saveDriver(.init(id: UUID().uuidString, name: String(name.prefix(40)),
                                          modelType: session.displayedModuleName, generation: generation.id,
                                          record: record, shareInputs: inputs)) ?? false
        }
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(origin: .zero, size: window.contentLayoutRect.size)
        window.contentView = hosting
        window.makeFirstResponder(hosting)
    }

    private func showSharedDrivers(publishing: TrainedDriver? = nil) {
        guard let window else { return }
        racingView?.presentScene(nil)
        let screen = SharedDriversView(client: sharedDriversClient, driverToPublish: publishing) { [weak self] in
            self?.showMenu(screen: .training)
        } onReplay: { [weak self] driver in
            self?.showReplay(driver) { [weak self] in self?.showSharedDrivers() }
        } onDrive: { [weak self] driver in
            guard let self, let scene = self.scene, self.saveDriver(driver) else { return false }
            scene.selectRival(driver)
            self.showRace()
            return true
        }
        let hosting = NSHostingView(rootView: screen)
        hosting.frame = NSRect(origin: .zero, size: window.contentLayoutRect.size)
        window.contentView = hosting
        window.makeFirstResponder(hosting)
    }

    private func saveDriver(_ driver: TrainedDriver) -> Bool {
        guard let library = driverLibrary else { return false }
        do {
            try library.save(driver)
            drivers.removeAll { $0.id == driver.id }
            drivers.append(driver)
            return true
        } catch {
            return false
        }
    }

    private func deleteDriver(_ driver: TrainedDriver) {
        guard let library = driverLibrary else { return }
        do {
            try library.trash(driver)
            drivers.removeAll { $0.id == driver.id }
            scene?.clearRival(matching: driver.id)
            showMenu(screen: .training, driverNotice: "\(driver.name) liegt im Papierkorb.")
        } catch {
            if let remaining = try? library.load() {
                drivers = remaining
                if !remaining.contains(where: { $0.id == driver.id }) {
                    scene?.clearRival(matching: driver.id)
                }
            }
            showMenu(screen: .training, driverNotice: "Der Fahrer konnte nicht in den Papierkorb verschoben werden.")
        }
    }

    private func showRace() {
        guard let window, let racingView, let scene else { return }
        window.contentView = racingView
        racingView.presentScene(scene)
        window.makeFirstResponder(racingView)
        scene.startFromMenu()
    }

    private func showReplay(_ driver: TrainedDriver, onBack: (() -> Void)? = nil) {
        guard let window, let racingView, let scene else { return }
        let originatingMenu = window.contentView as? MainMenuView
        let replay = ReplayScene(record: driver.record, driverName: driver.name, look: scene.look) { [weak self] in
            guard let self, let window = self.window else { return }
            if let onBack {
                onBack()
            } else if let originatingMenu {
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
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let trainingSession, trainingSession.isActive else { return .terminateNow }
        trainingSession.stopForTermination { sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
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
