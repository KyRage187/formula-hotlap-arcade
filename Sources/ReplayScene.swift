import AppKit
import SpriteKit

final class ReplayScene: SKScene {
    private let replay: GhostReplay?
    private let palette: CircuitPalette
    private let driverName: String
    private let onBack: () -> Void
    private let track = Track.northLoop
    private let world = SKNode()
    private let car = SKNode()
    private let drivenLine = SKShapeNode()
    private let clockLabel = SKLabelNode(fontNamed: "AvenirNextCondensed-HeavyItalic")
    private let statusLabel = SKLabelNode(fontNamed: "DINCondensed-Bold")
    private let progressLine = SKShapeNode()
    private let backButton = CGRect(x: 858, y: 23, width: 110, height: 40)
    private let restartButton = CGRect(x: 980, y: 23, width: 112, height: 40)
    private let ink = NSColor(hex: 0xFFF4E6)
    private let muted = NSColor(hex: 0xB0B8C5)
    private let accent = NSColor(hex: 0xC3C0FF)
    private var playbackStart: TimeInterval?
    private var finished = false
    private var leaving = false
    private var trail = TrailCurve(spacing: 1.4)
    private var nextSample = 0

    init(record: LapRecord, driverName: String, look: CircuitLook, onBack: @escaping () -> Void) {
        replay = GhostReplay(record: record)
        palette = look.palette
        self.driverName = driverName
        self.onBack = onBack
        super.init(size: CGSize(width: 1120, height: 740))
        scaleMode = .aspectFit
        backgroundColor = NSColor(hex: palette.ground)
    }

    required init?(coder: NSCoder) { nil }

    override func didMove(to view: SKView) {
        guard children.isEmpty else { return }

        let zoom = 1.16
        world.setScale(zoom)
        world.position = CGPoint(x: 560 - 426 * zoom, y: 367 - 377 * zoom)
        addChild(world)
        drawTrack()

        drivenLine.zPosition = 2
        drivenLine.lineWidth = 2.1
        drivenLine.lineCap = .round
        drivenLine.lineJoin = .round
        drivenLine.strokeColor = accent.withAlphaComponent(0.76)
        world.addChild(drivenLine)
        drawCar()
        drawControls()
        restart()
    }

    func handleKey(_ code: UInt16) -> Bool {
        switch code {
        case 15: restart()
        case 53: goBack()
        default: return false
        }
        return true
    }

    override func mouseDown(with event: NSEvent) {
        let point = event.location(in: self)
        if backButton.contains(point) { goBack() }
        if restartButton.contains(point) { restart() }
    }

    override func update(_ currentTime: TimeInterval) {
        guard let replay, !finished, !leaving else { return }
        if playbackStart == nil { playbackStart = currentTime }
        let elapsed = min(replay.duration, max(0, currentTime - (playbackStart ?? currentTime)))
        finished = elapsed >= replay.duration
        drawPlayback(replay, at: elapsed)
    }

    private func restart() {
        guard let replay else { return }
        playbackStart = nil
        finished = false
        trail = TrailCurve(spacing: 1.4)
        nextSample = 0
        drawPlayback(replay, at: 0)
    }

    private func goBack() {
        guard !leaving else { return }
        leaving = true
        onBack()
    }

    private func drawPlayback(_ replay: GhostReplay, at elapsed: Double) {
        guard let pose = replay.pose(at: elapsed) else { return }
        car.position = point(pose.position)
        car.zRotation = pose.heading

        while nextSample <= pose.sampleIndex {
            let sample = replay.samples[nextSample]
            trail.append(sample.position, impact: sample.impact == true)
            nextSample += 1
        }
        drivenLine.path = trail.visible(endingAt: pose.position)
        clockLabel.text = String(format: "%.3f s", elapsed)
        statusLabel.text = finished ? "IM ZIEL" : "RUNDE LÄUFT"
        statusLabel.fontColor = finished ? accent : muted

        let progress = CGMutablePath()
        let length = 612 * elapsed / replay.duration
        progress.move(to: CGPoint(x: 34, y: 27))
        progress.addLine(to: CGPoint(x: 34 + length, y: 27))
        progressLine.path = progress
    }

    private func drawTrack() {
        let width = track.roadHalfWidth * 2
        for (color, offset) in [(palette.shadows, 21.0), (palette.rim, 7.0),
                                (palette.rail, 1.7), (palette.asphalt, -1.7)] {
            line(track.points, color: NSColor(hex: color), width: width + offset, parent: world)
        }

        let curbs = [(0.208, 0.249, -1.0), (0.364, 0.404, 1.0),
                     (0.525, 0.558, -1.0), (0.639, 0.674, 1.0),
                     (0.809, 0.858, -1.0), (0.962, 0.994, 1.0)]
        for (start, end, side) in curbs {
            let startDistance = track.length * start
            let count = Int(track.length * (end - start) / 6)
            let offset = (track.roadHalfWidth - 1) * side
            for index in 0..<count {
                let a = track.marker(at: startDistance + Double(index) * 6)
                let b = track.marker(at: startDistance + Double(index + 1) * 6)
                let color = index.isMultiple(of: 2) ? ink : NSColor(hex: palette.curbStripe)
                line([a.position + a.side * offset, b.position + b.side * offset],
                     color: color, width: 4, parent: world)
            }
        }

        for index in 1..<track.sectorCount {
            let gate = track.marker(at: track.sectorBoundary(index))
            for side in [-1.0, 1.0] {
                line([gate.position + gate.side * (side * 18),
                      gate.position + gate.side * (side * track.roadHalfWidth)],
                     color: NSColor(hex: palette.timingMark), width: 1.8, parent: world)
            }
        }

        let start = track.marker(at: track.startDistance)
        let checker = SKNode()
        checker.position = point(start.position)
        checker.zRotation = start.angle
        world.addChild(checker)
        for column in 0..<2 {
            for row in 0..<12 {
                let rect = CGRect(x: 4 * column - 4, y: 4 * row - 24, width: 4, height: 4)
                let color = (column + row).isMultiple(of: 2) ? ink : NSColor(hex: palette.shade)
                box(rect, fill: color, parent: checker)
            }
        }
    }

    private func drawCar() {
        car.zPosition = 4
        car.isHidden = replay == nil
        world.addChild(car)

        box(CGRect(x: -14, y: -9, width: 27, height: 16),
            fill: NSColor.black.withAlphaComponent(0.52), corner: 4, parent: car)
        for x in [-10.0, 6.0] {
            for y in [-8.0, 4.0] {
                box(CGRect(x: x, y: y, width: 5, height: 4),
                    fill: NSColor(hex: 0x151B23), stroke: NSColor(hex: 0x7D8198), corner: 1, parent: car)
            }
        }
        box(CGRect(x: -12, y: -5.4, width: 3, height: 10.8), fill: accent, corner: 1, parent: car)
        box(CGRect(x: 8, y: -6.6, width: 3, height: 13.2), fill: accent, corner: 1, parent: car)
        let nose = [Point(-10, -3), Point(-5, -4.3), Point(0, -4), Point(10, -1.8),
                    Point(10, 1.8), Point(0, 4), Point(-5, 4.3), Point(-10, 3), Point(-10, -3)]
        line(nose, color: accent, width: 0.8, fill: NSColor(hex: 0x524FA6), parent: car)
        box(CGRect(x: -4.2, y: -1.9, width: 5.8, height: 3.8),
            fill: NSColor(hex: 0x1E233D), corner: 1.5, parent: car)
        box(CGRect(x: 4, y: -0.65, width: 5.3, height: 1.3), fill: ink, parent: car)
    }

    private func drawControls() {
        let controls = SKNode()
        controls.zPosition = 5
        addChild(controls)
        let panel = NSColor(hex: 0x171C2A)
        let border = NSColor(hex: 0x545D70)

        box(CGRect(x: 0, y: 644, width: 1120, height: 96), fill: panel, parent: controls)
        box(CGRect(x: 0, y: 0, width: 1120, height: 84), fill: panel, parent: controls)
        box(CGRect(x: 0, y: 644, width: 1120, height: 1), fill: border, parent: controls)
        box(CGRect(x: 0, y: 83, width: 1120, height: 1), fill: border, parent: controls)

        label("KIESELRING", x: 34, y: 704, size: 15, font: "DINCondensed-Bold",
              color: muted, parent: controls)
        label("\(driverName) Replay", x: 34, y: 671, size: 37, font: "AvenirNextCondensed-HeavyItalic",
              color: ink, parent: controls)

        clockLabel.position = CGPoint(x: 1085, y: 688)
        clockLabel.horizontalAlignmentMode = .right
        clockLabel.verticalAlignmentMode = .center
        clockLabel.fontSize = 44
        clockLabel.fontColor = ink
        controls.addChild(clockLabel)

        statusLabel.position = CGPoint(x: 34, y: 50)
        statusLabel.horizontalAlignmentMode = .left
        statusLabel.verticalAlignmentMode = .center
        statusLabel.fontSize = 16
        statusLabel.fontColor = muted
        statusLabel.text = replay == nil ? "REPLAY NICHT VERFÜGBAR" : "RUNDE LÄUFT"
        controls.addChild(statusLabel)

        box(CGRect(x: 34, y: 25, width: 612, height: 4), fill: border, corner: 2, parent: controls)
        progressLine.strokeColor = accent
        progressLine.lineWidth = 4
        progressLine.lineCap = .round
        controls.addChild(progressLine)

        for (title, rect, active) in [("Esc · Zurück", backButton, true), ("R · Neu starten", restartButton, replay != nil)] {
            box(rect, fill: NSColor(hex: 0x252D40), stroke: border, corner: 5, parent: controls)
            label(title, x: rect.midX, y: rect.midY, size: 13, font: "AvenirNext-DemiBold",
                  color: active ? ink : muted, parent: controls, align: .center)
        }
    }

    private func point(_ vector: Point) -> CGPoint { CGPoint(x: vector.x, y: vector.y) }

    private func line(_ points: [Point], color: NSColor, width: CGFloat,
                      fill: NSColor = .clear, parent: SKNode) {
        guard let first = points.first else { return }
        let path = CGMutablePath()
        path.move(to: point(first))
        for vertex in points.dropFirst() { path.addLine(to: point(vertex)) }
        if fill != .clear { path.closeSubpath() }
        let shape = SKShapeNode(path: path)
        shape.fillColor = fill
        shape.strokeColor = color
        shape.lineWidth = width
        shape.lineCap = .round
        shape.lineJoin = .round
        parent.addChild(shape)
    }

    private func box(_ rect: CGRect, fill: NSColor, stroke: NSColor = .clear,
                     corner: CGFloat = 0, parent: SKNode) {
        let shape = SKShapeNode(rect: rect, cornerRadius: corner)
        shape.fillColor = fill
        shape.strokeColor = stroke
        shape.lineWidth = stroke == .clear ? 0 : 1
        parent.addChild(shape)
    }

    private func label(_ content: String, x: CGFloat, y: CGFloat, size: CGFloat, font: String,
                       color: NSColor, parent: SKNode, align: SKLabelHorizontalAlignmentMode = .left) {
        let label = SKLabelNode(fontNamed: font)
        label.text = content
        label.position = CGPoint(x: x, y: y)
        label.fontSize = size
        label.fontColor = color
        label.horizontalAlignmentMode = align
        label.verticalAlignmentMode = .center
        parent.addChild(label)
    }
}
