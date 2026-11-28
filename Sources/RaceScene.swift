import AppKit
import SpriteKit
import simd

private extension Point {
    var cgPoint: CGPoint { CGPoint(x: x, y: y) }
}

enum GhostChoice: String, CaseIterable {
    case personal
    case rival = "max" // Keep the preference used by 0.7.2.
    case off
}

final class RaceScene: SKScene {
    private let track = Track.northLoop
    private let viewport = CGRect(x: 0, y: 0, width: 1120, height: 740)
    private let resumeButton = CGRect(x: 252, y: 435, width: 282, height: 53)
    private let restartButton = CGRect(x: 252, y: 369, width: 282, height: 48)
    private let homeButton = CGRect(x: 252, y: 307, width: 282, height: 48)
    private let cameraButton = CGRect(x: 583, y: 262, width: 286, height: 42)
    private let enablesHairpinTool = ProcessInfo.processInfo.arguments.contains("--hairpin-training")
    private let ghostButtons: [(GhostChoice, CGRect)] = [
        (.personal, CGRect(x: 583, y: 435, width: 286, height: 46)),
        (.rival, CGRect(x: 583, y: 382, width: 286, height: 46)),
        (.off, CGRect(x: 583, y: 329, width: 286, height: 46))
    ]
    private let autoStartBounds = CGRect(x: 451, y: 47, width: 218, height: 41)
    private let cockpit = SKNode()
    private let world = SKNode()
    private let trackGraphic = SKNode()
    private let upperShade = SKSpriteNode()
    private let lowerShade = SKSpriteNode()
    private let carGraphic = SKNode()
    private let minimapCar = SKNode()
    private let trailGraphic = SKShapeNode()
    private let ghostCar = SKNode()
    private let ghostTrail = SKShapeNode()
    private let autoStartButton = SKNode()
    private let liveTime = SKLabelNode()
    private let circuitCaption = SKLabelNode()
    private let bestCaption = SKLabelNode()
    private let bestTime = SKLabelNode()
    private let splitTime = SKLabelNode()
    private let splitDelta = SKLabelNode()
    private let splitCaption = SKLabelNode()
    private let speedLabel = SKLabelNode()
    private let statusLabel = SKLabelNode()
    private let cameraLabel = SKLabelNode()
    private var ghostRows: [GhostChoice: (box: SKShapeNode, title: SKLabelNode, time: SKLabelNode)] = [:]
    private var sectorLights: [SKShapeNode] = []
    private let splitBanner = SKNode()
    private let bannerTimeShadow = SKLabelNode()
    private let bannerTime = SKLabelNode()
    private let bannerDeltaShadow = SKLabelNode()
    private let bannerDelta = SKLabelNode()
    private let pauseLayer = SKNode()

    private let accent = NSColor(hex: 0x58DFDF)
    private let ink = NSColor(hex: 0xFFF4E6)
    private let muted = NSColor(hex: 0xB0B8C5)
    private let faster = NSColor(hex: 0x87EDA5)
    private let slower = NSColor(hex: 0xFF747B)
    private let hairline = NSColor(hex: 0x56606E)
    private let timerFont = "AvenirNextCondensed-HeavyItalic"
    private let captionFont = "DINCondensed-Bold"

    private struct DisplayedSplit {
        let split: LapTimer.Split
        let delta: Double?
    }

    private struct LapFinish {
        let time: Double
        let completedAt: Double
        let delta: Double?
    }

    var onMainMenu: (() -> Void)?
    private var records: BestLaps
    private let tune = DriveTune.standard
    private let throttleMode = ThrottleMode.automatic
    private var autoArmed = false
    private var practice: HairpinSession?
    private var practiceBest: Double?
    private let arcadeSetup = LapSetup(draft: .timeTrial)
    private(set) var best: LapRecord?
    private(set) var personalGhost: LapRecord?
    private(set) var rival: TrainedDriver?
    private var lapReference: LapRecord?
    private var replay: GhostReplay?
    private(set) var ghostChoice: GhostChoice
    private var ghostCurve = TrailCurve(spacing: 2)
    private var ghostPathIndex = 0
    private var ghostPathEnd: Point?
    private(set) var look: CircuitLook
    private var car: Car
    private var previousCar: Car
    private var timer: LapTimer
    private var trace = LapTrace()
    private var trail = TrailCurve()
    private var trailNeedsRefresh = false
    private var trackProgress = 0.0
    private var displayedSplit: DisplayedSplit?
    private var lapFinish: LapFinish?
    private var sectorDeltas: [Double?] = []
    private var lastImpact = -Double.infinity
    private var followsCar = true
    private(set) var startFollowsCar = true
    private var cameraCenter: Point?
    private var clock = 0.0
    private var accumulator = 0.0
    private var lastFrame: Double?
    private let step = 1.0 / 120
    private var needsResume = false
    private var storageProblem = false
    private var pbJustSet = false
    private var keys: Set<UInt16> = []

    init(recordsFile: URL, comparableRecordsFiles: [URL], rival: TrainedDriver? = nil) {
        let settings = UserDefaults.standard
        let earlier = UserDefaults(suiteName: "local.formulahotlap.desktop")
        let previous = UserDefaults(suiteName: "local.formulahotlap.tuning")
        let preview = UserDefaults(suiteName: "local.formulahotlap.arcade.maxpreview")
        let priorMenu = UserDefaults(suiteName: "local.formulahotlap.arcade")
        let navigation = UserDefaults(suiteName: "local.formulahotlap.arcade.navigation")
        let training = UserDefaults(suiteName: "local.formulahotlap.arcade.training")
        let trainingCars = UserDefaults(suiteName: "local.formulahotlap.arcade.trainingcars")
        let trainingVerified = UserDefaults(suiteName: "local.formulahotlap.arcade.trainingverified")
        let trainingServer = UserDefaults(suiteName: "local.formulahotlap.arcade.trainingserver")
        let sharedDrivers = UserDefaults(suiteName: "local.formulahotlap.arcade.sharedrivers")
        let internetSharing = UserDefaults(suiteName: "local.formulahotlap.arcade.internetsharing")
        let trainingMenus = UserDefaults(suiteName: "local.formulahotlap.arcade.trainingmenus")
        let driverLibrary = UserDefaults(suiteName: "local.formulahotlap.arcade.driverlibrary")
        let driverLibraryLayout = UserDefaults(suiteName: "local.formulahotlap.arcade.driverlibrarylayout")
        var stored = BestLaps(file: recordsFile, comparableFiles: comparableRecordsFiles)
        do {
            try stored.migratePersonalRecords(for: .standard, mode: .automatic, setup: arcadeSetup)
        } catch {
            storageProblem = true
        }
        records = stored
        best = stored.best(for: .standard, mode: .automatic, setup: arcadeSetup)
        personalGhost = stored.bestReplay(for: .standard, mode: .automatic, setup: arcadeSetup)
        self.rival = rival
        let lookSources = [settings, driverLibraryLayout, driverLibrary, trainingMenus, internetSharing, sharedDrivers, trainingServer, trainingVerified, trainingCars, training, navigation, priorMenu, preview, previous, earlier]
        let savedLook = lookSources.compactMap { $0?.string(forKey: "CircuitLook") }.first
        look = savedLook.flatMap(CircuitLook.init(rawValue:)) ?? .evening
        let savedChoice = [settings, driverLibraryLayout, driverLibrary, trainingMenus, internetSharing, sharedDrivers, trainingServer, trainingVerified, trainingCars, training, navigation, priorMenu, preview]
            .compactMap { $0?.string(forKey: "GhostChoice") }.first.flatMap(GhostChoice.init(rawValue:))
        ghostChoice = savedChoice ?? (rival == nil ? .personal : .rival)
        if ghostChoice == .rival && rival == nil { ghostChoice = .personal }
        startFollowsCar = [settings, driverLibraryLayout, driverLibrary, trainingMenus, internetSharing, sharedDrivers, trainingServer, trainingVerified, trainingCars, training, navigation, priorMenu]
            .compactMap { $0?.object(forKey: "StartFollowsCar") as? Bool }.first ?? true
        let start = Track.northLoop.marker(at: Track.northLoop.outLapStart)
        car = Car(marker: start)
        previousCar = car
        timer = LapTimer(track: Track.northLoop)
        trackProgress = Track.northLoop.projection(of: start.position).progress

        super.init(size: CGSize(width: 1120, height: 740))
        scaleMode = .aspectFit
        backgroundColor = NSColor(hex: look.palette.ground)
    }

    required init?(coder: NSCoder) { nil }

    override func didMove(to view: SKView) {
        guard children.isEmpty else { return }
        drawLayout()
        trackGraphic.zPosition = 1
        world.addChild(trackGraphic)
        drawTrack()
        drawTrail()
        drawGhost()
        drawCar()
        drawMinimap()
        drawSplitBanner()
        drawPause()
        drawFrame(fraction: 1)
    }

    func startFromMenu() {
        if practice != nil {
            practice = nil
            drawTrack()
        }
        followsCar = startFollowsCar
        restart()
        armAutomaticThrottle()
    }

    func setStartCamera(followsCar: Bool) {
        startFollowsCar = followsCar
        UserDefaults.standard.set(followsCar, forKey: "StartFollowsCar")
    }

    func keyDown(_ key: UInt16, repeatKey: Bool) -> Bool {
        switch key {
        case 15:
            if !repeatKey { restart() }
        case 8:
            if !repeatKey { toggleCamera() }
        case 5:
            if !repeatKey && needsResume { toggleGhost() }
        case 36, 76, 13, 126:
            if !repeatKey && showsAutoStart { armAutomaticThrottle() }
        case 17:
            guard enablesHairpinTool else { return false }
            if !repeatKey && needsResume { togglePractice() }
        case 37:
            if !repeatKey && needsResume { toggleLook() }
        case 49, 53:
            if !repeatKey { setPaused(!needsResume) }
        case 0, 1, 2, 7, 123, 124, 125:
            if !needsResume { keys.insert(key) }
        default:
            return false
        }
        return true
    }

    func keyUp(_ key: UInt16) -> Bool {
        keys.remove(key)
        return (key == 17 && enablesHairpinTool)
            || [0, 1, 2, 5, 7, 8, 13, 15, 36, 37, 49, 53, 76, 123, 124, 125, 126].contains(key)
    }

    func loseFocus() {
        keys.removeAll()
        if !needsResume && (autoArmed || clock > 0) { setPaused(true) }
    }

    override func mouseDown(with event: NSEvent) {
        let point = event.location(in: self)
        if !needsResume {
            if showsAutoStart && autoStartBounds.contains(point) { armAutomaticThrottle() }
            return
        }
        if cameraButton.contains(point) {
            toggleCamera()
        } else if resumeButton.contains(point) {
            setPaused(false)
        } else if restartButton.contains(point) {
            restart()
        } else if homeButton.contains(point) {
            onMainMenu?()
        } else if practice == nil, let row = ghostButtons.first(where: { $0.1.contains(point) }) {
            selectGhost(row.0)
        }
    }

    private func toggleCamera() {
        followsCar.toggle()
        cameraCenter = nil
        drawFrame(fraction: 1)
    }

    private func toggleGhost() {
        guard practice == nil else { return }
        switch ghostChoice {
        case .personal: selectGhost(rival == nil ? .off : .rival)
        case .rival: selectGhost(.off)
        case .off: selectGhost(.personal)
        }
    }

    func selectGhost(_ choice: GhostChoice) {
        guard choice != .rival || rival != nil else { return }
        ghostChoice = choice
        UserDefaults.standard.set(choice.rawValue, forKey: "GhostChoice")
        resetGhost()
        if !children.isEmpty { drawFrame(fraction: 1) }
    }

    func selectRival(_ driver: TrainedDriver) {
        rival = driver
        UserDefaults.standard.set(driver.id, forKey: "RivalDriverID")
        selectGhost(.rival)
    }

    func clearRival(matching id: String) {
        guard rival?.id == id else { return }
        rival = nil
        UserDefaults.standard.set("", forKey: "RivalDriverID")
        if ghostChoice == .rival {
            selectGhost(personalGhost == nil ? .off : .personal)
        }
    }

    private var showsAutoStart: Bool { !needsResume && !autoArmed }

    private func armAutomaticThrottle() {
        autoArmed = true
        refreshHUD()
    }

    private func togglePractice() {
        if practice == nil {
            practice = HairpinSession(track: track)
        } else {
            practice = nil
        }
        drawTrack()
        restart(paused: true)
    }

    private func toggleLook() {
        setLook(look.next)
    }

    func setLook(_ look: CircuitLook) {
        self.look = look
        UserDefaults.standard.set(look.rawValue, forKey: "CircuitLook")
        backgroundColor = NSColor(hex: look.palette.ground)
        guard !children.isEmpty else { return }
        drawTrack()
        updateEdgeShading()
        refreshHUD()
    }

    private func restart(paused: Bool = false) {
        if practice != nil { practice = HairpinSession(track: track) }
        car = practice?.startingCar(on: track) ?? Car(marker: track.marker(at: track.outLapStart))
        trackProgress = track.projection(of: car.position).progress
        previousCar = car
        timer = LapTimer(track: track)
        trace = LapTrace()
        resetTrail()
        resetGhost()
        displayedSplit = nil
        lapFinish = nil
        sectorDeltas = []
        lastImpact = -.infinity
        cameraCenter = nil
        clock = 0
        autoArmed = false
        pbJustSet = false
        setPaused(paused)
        drawFrame(fraction: 1)
    }

    private func setPaused(_ paused: Bool) {
        needsResume = paused
        keys.removeAll()
        lastFrame = nil
        accumulator = 0
        previousCar = car
        pauseLayer.isHidden = !paused
        refreshHUD()
    }

    override func update(_ currentTime: TimeInterval) {
        guard !needsResume else { return }
        guard let lastFrame else {
            self.lastFrame = currentTime
            drawFrame(fraction: 1)
            return
        }
        self.lastFrame = currentTime
        let frameTime = currentTime - lastFrame
        if frameTime > 0.25 {
            if autoArmed || clock > 0 { setPaused(true) }
            return
        }

        let input = throttleMode.input(
            armed: autoArmed,
            gas: false,
            brake: keys.contains(1) || keys.contains(125),
            reverse: keys.contains(7),
            steering: ((keys.contains(0) || keys.contains(123)) ? 1 : 0)
                - ((keys.contains(2) || keys.contains(124)) ? 1 : 0)
        )
        if clock == 0 && !input.throttle && !input.brake {
            drawFrame(fraction: 1)
            return
        }
        accumulator += max(0, frameTime)
        while accumulator >= step {
            simulate(input)
            accumulator -= step
        }
        drawFrame(fraction: accumulator / step, frameTime: frameTime)
    }

    private func simulate(_ input: DriveInput) {
        previousCar = car
        let hit = car.advance(input, on: track, step: step, tune: tune, slide: .timeTrial) > 12
        if hit { lastImpact = clock }
        let progress = track.projection(of: car.position).progress
        if practice != nil {
            if let result = practice?.advance(from: trackProgress, to: progress, time: clock, step: step, on: track) {
                practiceBest = min(practiceBest ?? .infinity, result)
            }
        } else {
            let priorLapStart = timer.startedAt
            let event = timer.advance(from: trackProgress, to: progress, time: clock, step: step)
            let completedTrace = trace.advance(from: previousCar, to: car, tickStart: clock, step: step,
                                               lapStart: timer.startedAt, impact: hit)
            if let event { recordSplit(event, replay: completedTrace) }
            if priorLapStart != timer.startedAt {
                resetTrail(at: trace.samples.first?.position)
                resetGhost()
            }
        }
        if trail.append(car.position, impact: hit) { trailNeedsRefresh = true }
        trackProgress = progress
        clock += step
    }

    private func recordSplit(_ event: LapTimer.Event, replay: [ReplaySample]?) {
        if var record = event.completedLap {
            lapFinish = LapFinish(time: record.time, completedAt: event.split.completedAt,
                                  delta: lapReference.map { record.time - $0.time })
            displayedSplit = nil
            sectorDeltas = []
            pbJustSet = record.time < (best?.time ?? .infinity)
            record.replay = replay
            do {
                try records.recordPersonalLap(record, for: tune, mode: throttleMode, setup: arcadeSetup)
                storageProblem = false
            } catch {
                storageProblem = true
            }
            best = records.best(for: tune, mode: throttleMode, setup: arcadeSetup)
            personalGhost = records.bestReplay(for: tune, mode: throttleMode, setup: arcadeSetup)
        } else {
            let delta = lapReference?.sectorTime(event.split.number).map { event.split.duration - $0 }
            displayedSplit = DisplayedSplit(split: event.split, delta: delta)
            sectorDeltas.append(delta)
        }
    }

    private func drawFrame(fraction: Double, frameTime: Double = 0) {
        let position = previousCar.position + (car.position - previousCar.position) * fraction
        let heading = previousCar.heading + (car.heading - previousCar.heading) * fraction
        carGraphic.position = position.cgPoint
        carGraphic.zRotation = heading
        if trailNeedsRefresh {
            trailGraphic.path = trail.visible()
            trailNeedsRefresh = false
        }
        minimapCar.position = position.cgPoint
        minimapCar.zRotation = heading
        let renderedTime = max(0, clock - step * (1 - fraction))
        updateGhost(at: renderedTime)
        updateCamera(position: position, heading: heading, frameTime: frameTime)
        refreshHUD()
    }

    private func updateCamera(position: Point, heading: Double, frameTime: Double) {
        if followsCar {
            let ahead = Point(cos(heading), sin(heading)) * 24 + car.velocity * 0.21
            let target = position + ahead
            let prior = cameraCenter ?? target
            let center = prior + (target - prior) * (1 - exp(-12 * max(0, frameTime)))
            cameraCenter = center
            let zoom = 2.72
            world.setScale(zoom)
            world.position = CGPoint(x: viewport.midX - center.x * zoom, y: viewport.midY - center.y * zoom)
        } else {
            let zoom = 1.19
            world.setScale(zoom)
            world.position = CGPoint(x: viewport.midX - 426 * zoom, y: viewport.midY - 377 * zoom)
        }
    }

    private func timeString(_ time: Double?) -> String {
        guard let time, time.isFinite, time >= 0, time < Double(Int32.max) else { return "–:––.–––" }
        let milliseconds = Int((time * 1_000).rounded())
        return String(format: "%ld:%02ld.%03ld", milliseconds / 60_000, (milliseconds / 1_000) % 60,
                      milliseconds % 1_000)
    }

    private func deltaString(_ delta: Double) -> String {
        let milliseconds = (abs(delta) * 1_000).rounded() / 1_000
        guard milliseconds > 0 else { return "±0.000" }
        return String(format: "%@%.3f", delta < 0 ? "−" : "+", milliseconds)
    }

    private func deltaColor(_ delta: Double) -> NSColor {
        if abs(delta) < 0.0005 { return ink }
        return delta < 0 ? faster : slower
    }

    private func refreshHUD() {
        if let practice {
            circuitCaption.text = "HAARNADELTRAINING · AUTO-GAS"
            let elapsed = practice.elapsed(at: clock)
            liveTime.text = elapsed.map { timeString($0) } ?? "BEREIT"
            bestCaption.text = "TRAININGSBESTZEIT"
            bestTime.text = timeString(practiceBest)
            bestTime.fontColor = ink
        } else {
            circuitCaption.text = "KIESELRING · AUTO-GAS"
            liveTime.text = timer.startedAt == nil ? "OUT LAP" : timeString(timer.elapsed(at: clock))
            bestCaption.text = "BESTZEIT"
            bestTime.text = timeString(best?.time)
            bestTime.fontColor = ink
        }
        speedLabel.text = String(Int((car.speed * 0.96).rounded()))

        if let result = displayedSplit {
            let duration = String(format: "%.3f", result.split.duration)
            let delta = result.delta.map(deltaString)
            let color = result.delta.map(deltaColor) ?? ink
            splitCaption.text = "S\(result.split.number)"
            splitTime.text = "\(duration) s"
            splitTime.fontColor = color
            splitDelta.text = delta
            splitDelta.fontColor = color

        } else {
            splitCaption.text = nil
            splitTime.text = nil
            splitDelta.text = nil
        }
        refreshTimingBanner()

        if practice?.result != nil {
            statusLabel.text = "R · WIEDERHOLEN"
            statusLabel.fontColor = accent
        } else if storageProblem && practice == nil {
            statusLabel.text = "Rundendaten konnten nicht gespeichert werden"
            statusLabel.fontColor = slower
        } else if clock - lastImpact < 0.55 {
            statusLabel.text = "WANDKONTAKT"
            statusLabel.fontColor = accent
        } else if pbJustSet {
            statusLabel.text = "NEUE BESTZEIT"
            statusLabel.fontColor = faster
        } else if timer.startedAt == nil && practice?.startedAt == nil && clock > 0 {
            statusLabel.text = practice == nil ? "ZEITNAHME AB START / ZIEL" : "ZEITNAHME AB DER STARTMARKE"
            statusLabel.fontColor = muted
        } else {
            statusLabel.text = nil
        }

        for (index, light) in sectorLights.enumerated() {
            light.isHidden = practice != nil
            if index < sectorDeltas.count {
                light.fillColor = sectorDeltas[index].map(deltaColor) ?? ink
            } else if timer.startedAt != nil && index == sectorDeltas.count {
                light.fillColor = accent
            } else {
                light.fillColor = hairline
            }
        }
        autoStartButton.isHidden = !showsAutoStart
        if needsResume { refreshPause() }
    }

    private func refreshPause() {
        cameraLabel.text = followsCar ? "Verfolgerkamera" : "Streckenübersicht"
        for (choice, row) in ghostRows {
            let available = practice == nil && (choice != .rival || rival != nil)
            let selected = available && ghostChoice == choice
            let title: String
            let record: LapRecord?
            switch choice {
            case .personal: (title, record) = ("Eigener Ghost", personalGhost)
            case .rival:
                let name = rival?.name ?? "Trainingsfahrer"
                title = name.count <= 17 ? name : String(name.prefix(16)) + "…"
                record = rival?.record
            case .off: (title, record) = ("Aus", nil)
            }
            row.title.text = (selected ? "✓    " : "○    ") + title
            row.time.text = record.map { String(format: "%.3f", locale: Locale(identifier: "de_DE"), $0.time) }
            row.title.fontColor = available ? ink : muted
            row.time.fontColor = selected ? accent : muted
            row.box.strokeColor = selected ? accent : hairline
            row.box.fillColor = selected ? NSColor(hex: 0x17404B) : NSColor(hex: 0x222D3E)
            row.box.alpha = available ? 1 : 0.6
        }
    }

    private func refreshTimingBanner() {
        if let finish = lapFinish {
            let remaining = 1.6 - max(0, clock - finish.completedAt)
            if remaining > 0 {
                let subtitle = finish.delta.map(deltaString) ?? "Erste Bestzeit"
                let color = finish.delta.map(deltaColor) ?? faster
                showTimingBanner(timeString(finish.time), subtitle: subtitle, color: color, remaining: remaining)
                return
            }
        }
        if let result = displayedSplit {
            let remaining = 0.84 - max(0, clock - result.split.completedAt)
            if remaining > 0 {
                showTimingBanner(String(format: "%.3f", result.split.duration), subtitle: result.delta.map(deltaString),
                                 color: result.delta.map(deltaColor) ?? ink, remaining: remaining)
                return
            }
        }
        splitBanner.isHidden = true
    }

    private func showTimingBanner(_ time: String, subtitle: String?, color: NSColor, remaining: Double) {
        splitBanner.isHidden = false
        splitBanner.alpha = min(1, remaining / 0.20)
        bannerTime.text = time
        bannerTimeShadow.text = time
        bannerTime.fontColor = color
        bannerDelta.text = subtitle
        bannerDeltaShadow.text = subtitle
        bannerDelta.fontColor = color
    }

    private func path(_ points: [Point], parent: SKNode, stroke: NSColor, width: CGFloat,
                      closed: Bool = false, fill: NSColor = .clear) {
        guard let first = points.first else { return }
        let line = CGMutablePath()
        line.move(to: first.cgPoint)
        for point in points.dropFirst() { line.addLine(to: point.cgPoint) }
        if closed { line.closeSubpath() }
        let node = SKShapeNode(path: line)
        node.strokeColor = stroke
        node.fillColor = fill
        node.lineWidth = width
        node.lineCap = .round
        node.lineJoin = .round
        parent.addChild(node)
    }

    @discardableResult
    private func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat,
                     fill: NSColor, stroke: NSColor = .clear, radius: CGFloat = 0,
                     parent: SKNode) -> SKShapeNode {
        let shape = SKShapeNode(rect: CGRect(x: x, y: y, width: width, height: height), cornerRadius: radius)
        shape.fillColor = fill
        shape.strokeColor = stroke
        shape.lineWidth = stroke == .clear ? 0 : 1
        parent.addChild(shape)
        return shape
    }

    @discardableResult
    private func label(_ text: String, at x: CGFloat, _ y: CGFloat, size: CGFloat, color: NSColor,
                       font: String = "AvenirNext-DemiBold", parent: SKNode,
                       align: SKLabelHorizontalAlignmentMode = .left, node: SKLabelNode = SKLabelNode()) -> SKLabelNode {
        node.text = text
        node.fontName = font
        node.fontSize = size
        node.fontColor = color
        node.horizontalAlignmentMode = align
        node.verticalAlignmentMode = .baseline
        node.position = CGPoint(x: x, y: y)
        parent.addChild(node)
        return node
    }

    private func drawLayout() {
        addChild(world)
        addChild(cockpit)
        cockpit.zPosition = 10
        drawEdgeShading()

        box(32, 639, 4, 67, fill: accent, parent: cockpit)
        label("", at: 49, 690, size: 20, color: ink, font: captionFont, parent: cockpit, node: circuitCaption)
        label("", at: 46, 639, size: 55, color: ink, font: timerFont, parent: cockpit, node: liveTime)
        label("", at: 48, 612, size: 15, color: muted, font: captionFont, parent: cockpit, node: statusLabel)

        label("BESTZEIT", at: 1086, 690, size: 18, color: muted, font: captionFont, parent: cockpit,
              align: .right, node: bestCaption)
        label("", at: 1087, 648, size: 43, color: ink, font: timerFont, parent: cockpit,
              align: .right, node: bestTime)

        for index in 0..<track.sectorCount {
            let x = 892.0 + Double(index) * 33
            let light = box(x, 630, 29, 4, fill: hairline, parent: cockpit)
            sectorLights.append(light)
        }

        label("", at: 892, 604, size: 15, color: muted, font: captionFont, parent: cockpit, node: splitCaption)
        label("", at: 922, 603, size: 18, color: ink, font: timerFont, parent: cockpit, node: splitTime)
        label("", at: 1086, 603, size: 17, color: muted, font: timerFont, parent: cockpit,
              align: .right, node: splitDelta)
        drawControlShortcuts()

        label("", at: 33, 36, size: 48, color: ink, font: timerFont, parent: cockpit, node: speedLabel)
        label("KM/H", at: 126, 40, size: 18, color: muted, font: captionFont, parent: cockpit)

    }

    private func drawControlShortcuts() {
        let start = autoStartBounds
        cockpit.addChild(autoStartButton)
        box(start.minX, start.minY, start.width, start.height, fill: accent, radius: 4, parent: autoStartButton)
        label("Start", at: start.minX + 15, start.midY - 6, size: 17, color: NSColor(hex: 0x151B23), parent: autoStartButton)
        label("Enter", at: start.maxX - 15, start.midY - 5, size: 13, color: NSColor(hex: 0x151B23),
              parent: autoStartButton, align: .right)
        label("A D / ← → lenken  ·  S / ↓ bremsen", at: start.midX, 28, size: 13, color: ink,
              parent: autoStartButton, align: .center)
    }

    private func drawEdgeShading() {
        lowerShade.size = CGSize(width: viewport.width, height: 130)
        lowerShade.position = CGPoint(x: viewport.midX, y: 65)
        cockpit.addChild(lowerShade)
        upperShade.size = CGSize(width: viewport.width, height: 164)
        upperShade.position = CGPoint(x: viewport.midX, y: viewport.maxY - 82)
        upperShade.zRotation = .pi
        cockpit.addChild(upperShade)
        updateEdgeShading()
    }

    private func updateEdgeShading() {
        guard let context = CGContext(data: nil, width: 2, height: 128, bitsPerComponent: 8,
                                      bytesPerRow: 8, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        let shade = NSColor(hex: look.palette.shade)
        let stops = [shade.withAlphaComponent(0.94).cgColor,
                     shade.withAlphaComponent(0.44).cgColor, shade.withAlphaComponent(0).cgColor]
        guard let gradient = CGGradient(colorsSpace: context.colorSpace, colors: stops as CFArray,
                                        locations: [0, 0.50, 1]) else { return }
        context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: 128), options: [])
        guard let image = context.makeImage() else { return }
        let texture = SKTexture(cgImage: image)
        lowerShade.texture = texture
        upperShade.texture = texture
    }

    private func drawTrack() {
        let map = trackGraphic
        map.removeAllChildren()
        let palette = look.palette
        let edge = track.roadHalfWidth
        drawTerrain(in: map, color: NSColor(hex: palette.groundMark))
        path(track.points, parent: map, stroke: NSColor(hex: palette.shadows), width: edge * 2 + 21, closed: true)
        path(track.points, parent: map, stroke: NSColor(hex: palette.rim), width: edge * 2 + 7, closed: true)
        path(track.points, parent: map, stroke: NSColor(hex: palette.rail), width: edge * 2 + 1.7, closed: true)
        path(track.points, parent: map, stroke: NSColor(hex: palette.asphalt), width: edge * 2 - 1.7, closed: true)
        if look == .floodlight { drawFloodlights(in: map) }

        for (begin, end, side) in [(0.208, 0.249, -1.0), (0.364, 0.404, 1.0),
                                    (0.525, 0.558, -1.0), (0.639, 0.674, 1.0),
                                    (0.809, 0.858, -1.0), (0.962, 0.994, 1.0)] {
            var distance = track.length * begin
            var index = 0
            while distance + 6 <= track.length * end {
                let first = track.marker(at: distance)
                let second = track.marker(at: distance + 6)
                let offset = (edge - 1) * side
                path([first.position + first.side * offset, second.position + second.side * offset],
                     parent: map, stroke: index.isMultiple(of: 2) ? ink : NSColor(hex: palette.curbStripe), width: 4)
                distance += 6
                index += 1
            }
        }

        for index in 1..<track.sectorCount {
            let gate = track.marker(at: track.sectorBoundary(index))
            let color = NSColor(hex: palette.timingMark)
            for side in [-1.0, 1.0] {
                path([gate.position + gate.side * (side * 18), gate.position + gate.side * (side * edge)],
                     parent: map, stroke: color, width: 1.8)
            }
        }

        let start = track.marker(at: track.startDistance)
        let checker = SKNode()
        checker.position = start.position.cgPoint
        checker.zRotation = start.angle
        map.addChild(checker)
        for column in 0..<2 {
            for row in 0..<12 {
                box(CGFloat(column * 4 - 4), CGFloat(row * 4 - 24), 4, 4,
                    fill: (row + column).isMultiple(of: 2) ? ink : NSColor(hex: palette.shade), parent: checker)
            }
        }
        label("START / ZIEL", at: start.position.x, start.position.y - 43, size: 9, color: NSColor(hex: palette.rail),
              font: "Menlo-Bold", parent: map, align: .center)
        for progress in [track.startDistance + 42, track.length * 0.293, track.length * 0.752] {
            let marker = track.marker(at: progress)
            let tip = marker.position + marker.forward * 5
            let tail = marker.position - marker.forward * 4
            path([tail - marker.side * 4, tip, tail + marker.side * 4], parent: map,
                 stroke: NSColor(hex: palette.timingMark), width: 1.5)
        }
        if let practice { drawPracticeMarks(practice, in: map) }
    }

    private func drawPracticeMarks(_ section: HairpinSession, in map: SKNode) {
        for (distance, title) in [(section.start, "TRAINING START"), (section.finish, "TRAINING ZIEL")] {
            let marker = track.marker(at: distance)
            let edge = track.roadHalfWidth - 1
            path([marker.position - marker.side * edge, marker.position + marker.side * edge],
                 parent: map, stroke: accent, width: 1.9)
            let sign = marker.position - marker.side * (edge + 9)
            label(title, at: sign.x, sign.y, size: 8, color: accent, font: "Menlo-Bold", parent: map, align: .center)
        }
    }

    private func drawTerrain(in map: SKNode, color: NSColor) {
        let banks: [[Point]] = [
            [Point(-170, 313), Point(-67, 285), Point(18, 283), Point(86, 312), Point(144, 329), Point(224, 332)],
            [Point(208, 451), Point(287, 450), Point(358, 460), Point(420, 494), Point(477, 503)],
            [Point(369, 81), Point(467, 65), Point(591, 68), Point(693, 93), Point(809, 142)],
            [Point(531, 632), Point(596, 621), Point(664, 631), Point(746, 672), Point(858, 680)]
        ]
        let passes = look == .evening ? 4 : 2
        for bank in banks {
            for pass in 0..<passes {
                let shift = Point(Double(pass) * 6, Double(pass) * 12)
                path(bank.map { $0 + shift }, parent: map, stroke: color.withAlphaComponent(0.22), width: 0.65)
            }
        }
    }

    private func drawFloodlights(in map: SKNode) {
        guard let context = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8,
                                      bytesPerRow: 256, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        let light = NSColor(hex: 0xA8E5ED)
        let colors = [light.withAlphaComponent(0.22).cgColor, light.withAlphaComponent(0).cgColor]
        guard let gradient = CGGradient(colorsSpace: context.colorSpace, colors: colors as CFArray,
                                        locations: [0, 1]) else { return }
        let center = CGPoint(x: 32, y: 32)
        context.drawRadialGradient(gradient, startCenter: center, startRadius: 0,
                                   endCenter: center, endRadius: 31, options: [])
        guard let image = context.makeImage() else { return }
        let illumination = SKTexture(cgImage: image)
        for site in [Point(98, 154), Point(173, 304), Point(352, 220), Point(463, 571),
                     Point(603, 349), Point(729, 465), Point(755, 228)] {
            let glow = SKSpriteNode(texture: illumination, size: CGSize(width: 179, height: 179))
            glow.position = site.cgPoint
            map.addChild(glow)
        }
        for lamp in [Point(106, 138), Point(177, 309), Point(352, 218), Point(483, 616),
                     Point(602, 355), Point(718, 464), Point(779, 211)] {
            box(lamp.x - 3, lamp.y - 1.6, 6, 3.2, fill: light.withAlphaComponent(0.88), radius: 1, parent: map)
        }
    }

    private func drawTrail() {
        trailGraphic.zPosition = 2
        trailGraphic.strokeColor = accent.withAlphaComponent(0.55)
        trailGraphic.lineWidth = 1.65
        trailGraphic.lineCap = .round
        trailGraphic.lineJoin = .round
        world.addChild(trailGraphic)
    }

    private func resetTrail(at position: Point? = nil) {
        trail = TrailCurve()
        if let position { trail.append(position) }
        trailNeedsRefresh = false
        trailGraphic.path = nil
    }

    private func drawGhost() {
        ghostTrail.zPosition = 1.8
        ghostTrail.strokeColor = ink.withAlphaComponent(0.67)
        ghostTrail.lineWidth = 1.45
        ghostTrail.lineCap = .round
        ghostTrail.lineJoin = .round
        ghostTrail.isHidden = true
        world.addChild(ghostTrail)
        ghostCar.zPosition = 4
        ghostCar.alpha = 0.55
        ghostCar.isHidden = true
        world.addChild(ghostCar)
        drawCarBody(on: ghostCar, paint: NSColor(hex: 0xE9E1FF), wings: ink)
    }

    private func resetGhost() {
        lapReference = practice == nil && timer.startedAt != nil ? best : nil
        let target: LapRecord?
        switch ghostChoice {
        case .personal: target = personalGhost
        case .rival: target = rival?.record
        case .off: target = nil
        }
        replay = practice == nil ? target.flatMap(GhostReplay.init(record:)) : nil
        ghostCurve = TrailCurve(spacing: 2)
        ghostPathIndex = 0
        ghostPathEnd = nil
        ghostTrail.path = nil
        if let start = replay?.samples.first { ghostCurve.append(start.position) }
    }

    private func updateGhost(at time: Double) {
        guard practice == nil, let replay, let startedAt = timer.startedAt, time >= startedAt,
              let pose = replay.pose(at: min(replay.duration, time - startedAt)) else {
            ghostCar.isHidden = true
            ghostTrail.isHidden = true
            return
        }

        ghostCar.isHidden = time - startedAt > replay.duration
        ghostCar.position = pose.position.cgPoint
        ghostCar.zRotation = pose.heading
        ghostTrail.isHidden = false
        let moved = ghostPathEnd.map { simd_distance_squared($0, pose.position) >= 0.35 * 0.35 } ?? true
        guard moved || pose.sampleIndex > ghostPathIndex else { return }
        while ghostPathIndex < pose.sampleIndex {
            ghostPathIndex += 1
            let sample = replay.samples[ghostPathIndex]
            ghostCurve.append(sample.position, impact: sample.impact == true)
        }
        let visible = ghostCurve.visible(endingAt: pose.position)
        ghostTrail.path = visible?.copy(dashingWithPhase: 0, lengths: [5.6, 4])
        ghostPathEnd = pose.position
    }

    private func drawCar() {
        carGraphic.zPosition = 5
        world.addChild(carGraphic)
        drawCarBody(on: carGraphic, paint: accent, wings: ink)
        carGraphic.position = car.position.cgPoint
        carGraphic.zRotation = car.heading
    }

    private func drawCarBody(on body: SKNode, paint: NSColor, wings: NSColor) {
        for layer in FormulaCarArt.layers(paint: paint, wings: wings) {
            let node = SKShapeNode(path: layer.path)
            node.fillColor = layer.fill
            node.strokeColor = layer.stroke
            node.lineWidth = layer.width
            node.lineJoin = .round
            body.addChild(node)
        }
    }

    private func drawMinimap() {
        let map = SKNode()
        let scale = 0.194
        map.setScale(scale)
        map.position = CGPoint(x: 1017 - 425 * scale, y: 74 - 377 * scale)
        cockpit.addChild(map)
        path(track.points, parent: map, stroke: NSColor(hex: 0x151D27), width: 30, closed: true)
        path(track.points, parent: map, stroke: NSColor(hex: 0xB2B9C4), width: 13, closed: true)

        let start = track.marker(at: track.startDistance)
        path([start.position - start.side * 19, start.position + start.side * 19],
             parent: map, stroke: ink, width: 7)
        map.addChild(minimapCar)
        path([Point(24, 0), Point(-16, 16), Point(-11, 0), Point(-16, -16)],
             parent: minimapCar, stroke: NSColor(hex: 0x171E29), width: 6, closed: true, fill: accent)
    }

    private func drawSplitBanner() {
        splitBanner.isHidden = true
        splitBanner.position = CGPoint(x: viewport.midX, y: viewport.maxY - 84)
        cockpit.addChild(splitBanner)
        let shadow = NSColor(hex: 0x10151D).withAlphaComponent(0.88)
        label("", at: 1.5, -2, size: 43, color: shadow, font: timerFont, parent: splitBanner,
              align: .center, node: bannerTimeShadow).verticalAlignmentMode = .center
        label("", at: 0, 0, size: 43, color: ink, font: timerFont, parent: splitBanner,
              align: .center, node: bannerTime).verticalAlignmentMode = .center
        label("", at: 1, -34, size: 17, color: shadow, font: timerFont, parent: splitBanner,
              align: .center, node: bannerDeltaShadow)
        label("", at: 0, -32, size: 17, color: muted, font: timerFont, parent: splitBanner,
              align: .center, node: bannerDelta)
    }

    private func drawPause() {
        pauseLayer.zPosition = 20
        pauseLayer.isHidden = true
        addChild(pauseLayer)
        box(0, 0, viewport.width, viewport.height, fill: NSColor(hex: 0x0B1019).withAlphaComponent(0.72),
            parent: pauseLayer)
        box(218, 175, 684, 435, fill: NSColor(hex: 0x161E2C), stroke: hairline, radius: 10, parent: pauseLayer)
        box(252, 535, 4, 37, fill: accent, parent: pauseLayer)
        label("Pause", at: 268, 540, size: 48, color: ink, font: timerFont, parent: pauseLayer)
        box(557, 210, 1, 304, fill: hairline.withAlphaComponent(0.6), parent: pauseLayer)
        label("GHOST", at: 583, 499, size: 22, color: muted, font: captionFont, parent: pauseLayer)

        pauseButton(resumeButton, title: "Weiterfahren", key: "Esc / Leertaste", primary: true)
        pauseButton(restartButton, title: "Neu starten", key: "R")
        pauseButton(homeButton, title: "Hauptmenü")
        pauseButton(cameraButton, title: "", key: "C", node: cameraLabel)

        for (choice, bounds) in ghostButtons {
            let background = box(bounds.minX, bounds.minY, bounds.width, bounds.height,
                                 fill: .clear, stroke: hairline, radius: 5, parent: pauseLayer)
            let title = label("", at: bounds.minX + 14, bounds.midY - 6, size: 16, color: ink, parent: pauseLayer)
            let time = label("", at: bounds.maxX - 14, bounds.midY - 6, size: 17, color: muted,
                             font: "Menlo-Bold", parent: pauseLayer, align: .right)
            ghostRows[choice] = (background, title, time)
        }
    }

    private func pauseButton(_ bounds: CGRect, title: String, key: String? = nil,
                             primary: Bool = false, node: SKLabelNode = SKLabelNode()) {
        let color = primary ? NSColor(hex: 0x101D26) : ink
        box(bounds.minX, bounds.minY, bounds.width, bounds.height,
            fill: primary ? accent : NSColor(hex: 0x222D3E),
            stroke: primary ? .clear : hairline, radius: 5, parent: pauseLayer)
        label(title, at: bounds.minX + 14, bounds.midY - 6, size: 16, color: color, parent: pauseLayer, node: node)
        if let key {
            label(key, at: bounds.maxX - 14, bounds.midY - 5, size: 12, color: primary ? color : muted,
                  parent: pauseLayer, align: .right)
        }
    }
}
