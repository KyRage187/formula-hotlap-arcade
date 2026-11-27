import AppKit
import UniformTypeIdentifiers

private struct LiveRun {
    static let track = Track.northLoop
    static let reference = 10.801344931440202

    let checkpoint: MaxCheckpoint
    private(set) var car: Car
    private(set) var currentAction: MaxAction?
    private(set) var finishTime: Double?
    private(set) var tick = 0
    private var projection: Track.Projection
    private var timer: LapTimer
    private var clock = 0.0
    private var progress = 0.0
    private var highWater = 0.0
    private var lastProgressTick = 0

    init(checkpoint: MaxCheckpoint) {
        self.checkpoint = checkpoint
        car = Car(marker: Self.track.marker(at: Self.track.outLapStart))
        projection = Self.track.projection(of: car.position)
        timer = LapTimer(track: Self.track)
    }

    var step: Double { 1 / Double(checkpoint.ticksPerSecond) }
    var timedElapsed: Double? { finishTime ?? timer.elapsed(at: clock) }
    var stalled: Bool { tick - lastProgressTick > checkpoint.ticksPerSecond * 5 || clock >= 60 }
    var ended: Bool { finishTime != nil || stalled }

    mutating func advance() {
        guard !ended else { return }
        let track = Self.track
        let action = checkpoint.action(for: car, projection: projection)
        currentAction = action
        car.advance(action.drive, on: track, step: step, tune: .standard, slide: .timeTrial)
        let next = track.projection(of: car.position)
        let event = timer.advance(from: projection.progress, to: next.progress, time: clock, step: step)
        finishTime = event?.completedLap?.time
        let change = next.progress - projection.progress
        progress += change - (change / track.length).rounded() * track.length
        if progress > highWater + 1 {
            highWater = progress
            lastProgressTick = tick
        }
        projection = next
        clock += step
        tick += 1
    }

    static func verify(url: URL) throws -> String {
        let checkpoint = try MaxCheckpoint.load(from: url)
        var run = Self(checkpoint: checkpoint)
        while !run.ended { run.advance() }
        guard let time = run.finishTime, abs(time - checkpoint.time) < 0.000001 else {
            throw NSError(domain: "MaxLive", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Die Live-Runde stimmt nicht mit der Checkpoint-Zeit überein."])
        }
        return "Generation \(checkpoint.generation) · \(String(format: "%.6f", time)) s · \(run.tick) Modellentscheidungen"
    }
}

private final class TrackView: NSView {
    var car: Car? { didSet { needsDisplay = true } }

    private let track = LiveRun.track
    private let minX = LiveRun.track.points.map(\.x).min()!
    private let maxX = LiveRun.track.points.map(\.x).max()!
    private let minY = LiveRun.track.points.map(\.y).min()!
    private let maxY = LiveRun.track.points.map(\.y).max()!

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        NSColor(srgbRed: 0.06, green: 0.10, blue: 0.15, alpha: 1).setFill()
        dirtyRect.fill()
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let padding = 2 * track.roadHalfWidth + 52
        let scale = min(bounds.width / (maxX - minX + padding), bounds.height / (maxY - minY + padding))
        context.saveGState()
        context.translateBy(x: bounds.midX, y: bounds.midY)
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -(minX + maxX) / 2, y: -(minY + maxY) / 2)

        let route = NSBezierPath()
        route.move(to: point(track.points[0]))
        for center in track.points.dropFirst() { route.line(to: point(center)) }
        route.close()
        route.lineJoinStyle = .round
        route.lineWidth = track.roadHalfWidth * 2 + 5
        NSColor(srgbRed: 0.30, green: 0.38, blue: 0.44, alpha: 1).setStroke()
        route.stroke()
        route.lineWidth = track.roadHalfWidth * 2
        NSColor(srgbRed: 0.18, green: 0.24, blue: 0.30, alpha: 1).setStroke()
        route.stroke()

        let start = track.marker(at: track.startDistance)
        context.saveGState()
        context.translateBy(x: start.position.x, y: start.position.y)
        context.rotate(by: start.angle)
        let square = track.roadHalfWidth / 4
        for row in 0..<8 {
            for column in 0..<2 {
                ((row + column).isMultiple(of: 2) ? NSColor.white : NSColor.black).setFill()
                NSRect(x: CGFloat(column - 1) * square, y: CGFloat(row - 4) * square, width: square, height: square).fill()
            }
        }
        context.restoreGState()

        if let car { drawCar(car, context: context) }
        context.restoreGState()
    }

    private func drawCar(_ car: Car, context: CGContext) {
        context.saveGState()
        context.translateBy(x: car.position.x, y: car.position.y)
        context.rotate(by: car.heading)

        NSColor.black.setFill()
        for axle in [-9.0, 5.0] {
            for side in [-7.0, 4.0] { NSRect(x: axle, y: side, width: 5, height: 3).fill() }
        }
        NSColor(srgbRed: 0.69, green: 0.91, blue: 0.40, alpha: 1).setFill()
        let body = NSBezierPath()
        body.move(to: NSPoint(x: 11, y: 0))
        body.line(to: NSPoint(x: 3, y: 4))
        body.line(to: NSPoint(x: -9, y: 4))
        body.line(to: NSPoint(x: -9, y: -4))
        body.line(to: NSPoint(x: 3, y: -4))
        body.close()
        body.fill()
        context.restoreGState()
    }

    private func point(_ value: Point) -> CGPoint { CGPoint(x: value.x, y: value.y) }
}

private final class LiveApp: NSObject, NSApplicationDelegate {
    private var window: NSWindow?
    private let trackView = TrackView()
    private let modelLabel = NSTextField(labelWithString: "Kein Modell geladen")
    private let stageLabel = NSTextField(labelWithString: "Kieselring · Live-Simulation")
    private let timeLabel = NSTextField(labelWithString: "–.––– s")
    private let inputLabel = NSTextField(labelWithString: "Gas –     Bremse –     Lenkung –")
    private let statusLabel = NSTextField(labelWithString: "")
    private let playButton = NSButton(title: "Start", target: nil, action: nil)
    private let resetButton = NSButton(title: "Neu starten", target: nil, action: nil)
    private var run: LiveRun?
    private var timer: Timer?
    private var lastFrame = 0.0
    private var accumulator = 0.0

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMenu()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1010, height: 690),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Max Live"
        window.contentMinSize = NSSize(width: 740, height: 505)
        window.appearance = NSAppearance(named: .darkAqua)

        let loadButton = NSButton(title: "Modell laden …", target: self, action: #selector(chooseModel))
        playButton.target = self
        playButton.action = #selector(togglePlayback)
        resetButton.target = self
        resetButton.action = #selector(restart)
        let title = NSTextField(labelWithString: "Max Live")
        title.font = .systemFont(ofSize: 27, weight: .semibold)
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let header = NSStackView(views: [title, spacer, loadButton, playButton, resetButton])
        header.alignment = .centerY
        header.spacing = 8

        modelLabel.textColor = .secondaryLabelColor
        stageLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        timeLabel.font = .monospacedDigitSystemFont(ofSize: 26, weight: .medium)
        inputLabel.font = .monospacedSystemFont(ofSize: 14, weight: .medium)
        statusLabel.textColor = .secondaryLabelColor
        let metrics = NSStackView(views: [stageLabel, timeLabel, inputLabel])
        metrics.alignment = .centerY
        metrics.spacing = 20

        let content = NSView()
        let stack = NSStackView(views: [header, modelLabel, trackView, metrics, statusLabel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -18),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
            header.widthAnchor.constraint(equalTo: stack.widthAnchor),
            trackView.widthAnchor.constraint(equalTo: stack.widthAnchor),
            trackView.heightAnchor.constraint(greaterThanOrEqualToConstant: 300)
        ])
        window.contentView = content
        window.center()
        window.makeKeyAndOrderFront(nil)
        self.window = window
        refresh()
        statusLabel.stringValue = "Wähle den Modell-Export max-model-v1.json."
        if let url = Bundle.main.url(forResource: "max-model-v1", withExtension: "json") { load(url) }
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    private func installMenu() {
        let menu = NSMenu()
        let item = NSMenuItem()
        let app = NSMenu()
        app.addItem(withTitle: "Max Live beenden", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        item.submenu = app
        menu.addItem(item)
        NSApp.mainMenu = menu
    }

    @objc private func chooseModel() {
        stop()
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.json]
        panel.prompt = "Modell laden"
        panel.beginSheetModal(for: window) { [weak self] response in
            if response == .OK, let url = panel.url { self?.load(url) }
        }
    }

    private func load(_ url: URL) {
        do {
            let checkpoint = try MaxCheckpoint.load(from: url)
            run = LiveRun(checkpoint: checkpoint)
            modelLabel.stringValue = "Generation \(checkpoint.generation) · \(origin(checkpoint.origin)) · Checkpoint \(time(checkpoint.time)) · \(checkpoint.ticksPerSecond) Entscheidungen/s"
            statusLabel.stringValue = "Modell bereit. Start fährt Einfahrt und eine gezeitete Runde."
            refresh()
        } catch {
            statusLabel.stringValue = "Modell konnte nicht geladen werden. \(error.localizedDescription)"
        }
    }

    @objc private func togglePlayback() {
        if timer != nil {
            stop()
        } else if let run {
            if run.ended { self.run = LiveRun(checkpoint: run.checkpoint) }
            start()
        }
    }

    @objc private func restart() {
        guard let run else { return }
        let wasPlaying = timer != nil
        stop()
        self.run = LiveRun(checkpoint: run.checkpoint)
        statusLabel.stringValue = "Einfahrt zurückgesetzt."
        if wasPlaying { start() } else { refresh() }
    }

    private func start() {
        lastFrame = ProcessInfo.processInfo.systemUptime
        accumulator = 0
        let timer = Timer(timeInterval: 1 / 60, target: self, selector: #selector(frame), userInfo: nil, repeats: true)
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
        statusLabel.stringValue = "Das Modell entscheidet aus dem aktuellen Fahrzeugzustand."
        refresh()
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
        refresh()
    }

    @objc private func frame(_ sender: Timer) {
        guard var run else { return }
        let now = ProcessInfo.processInfo.systemUptime
        accumulator += min(0.2, max(0, now - lastFrame))
        lastFrame = now
        while accumulator >= run.step, !run.ended {
            run.advance()
            accumulator -= run.step
        }
        self.run = run
        if run.ended {
            if let finished = run.finishTime {
                let delta = String(format: "%+.3f s", finished - LiveRun.reference)
                statusLabel.stringValue = "Runde abgeschlossen · Δ \(delta) zur Referenz \(time(LiveRun.reference))."
            } else {
                statusLabel.stringValue = "Die Fahrt endete vor der Ziellinie."
            }
            stop()
        } else {
            refresh()
        }
    }

    private func refresh() {
        playButton.isEnabled = run != nil
        resetButton.isEnabled = run != nil
        playButton.title = timer != nil ? "Pause" : (run?.ended == true ? "Nochmal fahren" : "Start")
        trackView.car = run?.car
        if let run {
            stageLabel.stringValue = run.finishTime != nil ? "Ziel" : (run.timedElapsed != nil ? "Runde" : "Einfahrt")
            timeLabel.stringValue = run.timedElapsed.map(time) ?? "–.––– s"
        }
        if let drive = run?.currentAction?.drive {
            let gas = drive.throttle ? "AN " : "AUS"
            let brake = drive.brake ? "AN " : "AUS"
            let steering = drive.steering > 0 ? "links" : (drive.steering < 0 ? "rechts" : "gerade")
            inputLabel.stringValue = "Gas \(gas)     Bremse \(brake)     Lenkung \(steering)"
        } else {
            inputLabel.stringValue = "Gas –       Bremse –       Lenkung –"
        }
    }

    private func time(_ seconds: Double) -> String { String(format: "%.3f s", seconds) }

    private func origin(_ origin: MaxCheckpoint.Origin) -> String {
        switch origin {
        case .teacherScaffold: "Lehrermodell"
        case .imitation: "Imitation"
        case .evolution: "Evolution"
        }
    }
}

@main
private enum MaxLiveApp {
    static func main() {
        let args = CommandLine.arguments
        if args.count == 3, args[1] == "--verify-model" {
            do { print(try LiveRun.verify(url: URL(fileURLWithPath: args[2]))) }
            catch {
                FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
                exit(1)
            }
            return
        }
        let delegate = LiveApp()
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
