import Cocoa
import SpriteKit

final class SetupPanel: SKNode {
    enum Action {
        case selectA, selectB, rearPlay(Double), gripReturn(Double), save, load, reset
    }

    private enum Parameter {
        case rearPlay, gripReturn
    }

    private struct Button {
        let bounds: CGRect
        let box: SKShapeNode
        let label: SKLabelNode
    }

    private struct Slider {
        let bounds: CGRect
        let track: CGRect
        let title: SKLabelNode
        let value: SKLabelNode
        let fill: SKShapeNode
        let thumb: SKShapeNode
    }

    var onAction: ((Action) -> Void)?

    private let bounds = CGRect(x: 760, y: 211, width: 340, height: 411)
    private let accent = NSColor(hex: 0x58DFDF)
    private let ink = NSColor(hex: 0xFFF4E6)
    private let muted = NSColor(hex: 0xB0B8C5)
    private let hairline = NSColor(hex: 0x56606E)
    private let background = NSColor(hex: 0x202738)

    private lazy var buttonA = makeButton("A · Basis", x: 781, y: 516, width: 143)
    private lazy var buttonB = makeButton("B · Kart-Slide", x: 935, y: 516, width: 144)
    private lazy var rearSlider = makeSlider("Heckspiel / Rotation", y: 450)
    private lazy var gripSlider = makeSlider("Grip-Rückkehr", y: 385)
    private lazy var saveButton = makeButton("Speichern", x: 781, y: 240, width: 95)
    private lazy var loadButton = makeButton("Laden", x: 882, y: 240, width: 74)
    private lazy var resetButton = makeButton("Zurücksetzen", x: 962, y: 240, width: 117)
    private lazy var currentLabel = label(x: 781, y: 333, size: 14)
    private lazy var savedLabel = label(x: 781, y: 307, size: 13)

    private var isB = false
    private var hasSavedSetup = false
    private var draggedParameter: Parameter?
    private var lastDragValue: Double?

    override init() {
        super.init()
        let card = SKShapeNode(rect: bounds, cornerRadius: 6)
        card.fillColor = background
        card.strokeColor = hairline
        addChild(card)

        let title = label(x: 781, y: 578, size: 26)
        title.text = "Kart-Setup"
        title.fontColor = ink

        let restartHint = label(x: 781, y: 287, size: 13)
        restartHint.text = "R · Einfahrt wiederholen"
        restartHint.fontColor = muted

        refresh(isB: false, rearPlay: 0.5, gripReturn: 0.5, name: "Basis", savedName: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func refresh(isB: Bool, rearPlay: Double, gripReturn: Double, name: String, savedName: String?) {
        self.isB = isB
        hasSavedSetup = savedName != nil
        if !isB { endDrag() }

        style(buttonA, selected: !isB)
        style(buttonB, selected: isB)
        style(saveButton, enabled: isB)
        style(loadButton, enabled: hasSavedSetup)
        style(resetButton, enabled: isB)
        style(rearSlider, value: rearPlay, maximum: SlideTuning.maximumRearPlay, enabled: isB)
        style(gripSlider, value: gripReturn, maximum: 1, enabled: isB)
        currentLabel.text = "Beim Fortsetzen: \(shortName(name))"
        currentLabel.fontColor = ink
        savedLabel.text = hasSavedSetup ? "Lokale Setups verfügbar." : "Kein lokales Setup gespeichert."
        savedLabel.fontColor = muted
    }

    func begin(at scenePoint: CGPoint) -> Bool {
        let point = panelPoint(scenePoint)
        guard !isHidden, bounds.contains(point) else { return false }
        endDrag()

        if buttonA.bounds.contains(point) {
            onAction?(.selectA)
        } else if buttonB.bounds.contains(point) {
            onAction?(.selectB)
        } else if isB && rearSlider.bounds.contains(point) {
            draggedParameter = .rearPlay
            updateSlider(at: point)
        } else if isB && gripSlider.bounds.contains(point) {
            draggedParameter = .gripReturn
            updateSlider(at: point)
        } else if isB && saveButton.bounds.contains(point) {
            onAction?(.save)
        } else if hasSavedSetup && loadButton.bounds.contains(point) {
            onAction?(.load)
        } else if isB && resetButton.bounds.contains(point) {
            onAction?(.reset)
        }
        return true
    }

    func drag(to scenePoint: CGPoint) {
        updateSlider(at: panelPoint(scenePoint))
    }

    func endDrag() {
        draggedParameter = nil
        lastDragValue = nil
    }

    private func updateSlider(at point: CGPoint) {
        guard isB, let parameter = draggedParameter else { return }
        let track = parameter == .rearPlay ? rearSlider.track : gripSlider.track
        let position = Double((point.x - track.minX) / track.width)
        let maximum = parameter == .rearPlay ? SlideTuning.maximumRearPlay : 1
        let value = (min(1, max(0, position)) * maximum * 100).rounded() / 100
        guard value != lastDragValue else { return }
        lastDragValue = value
        onAction?(parameter == .rearPlay ? .rearPlay(value) : .gripReturn(value))
    }

    private func panelPoint(_ scenePoint: CGPoint) -> CGPoint {
        guard let scene else { return scenePoint }
        return convert(scenePoint, from: scene)
    }

    private func label(x: CGFloat, y: CGFloat, size: CGFloat, align: SKLabelHorizontalAlignmentMode = .left) -> SKLabelNode {
        let node = SKLabelNode(fontNamed: "AvenirNext-DemiBold")
        node.position = CGPoint(x: x, y: y)
        node.fontSize = size
        node.horizontalAlignmentMode = align
        node.verticalAlignmentMode = .center
        node.zPosition = 2
        addChild(node)
        return node
    }

    private func makeButton(_ title: String, x: CGFloat, y: CGFloat, width: CGFloat) -> Button {
        let rect = CGRect(x: x, y: y, width: width, height: 38)
        let box = SKShapeNode(rect: rect, cornerRadius: 5)
        box.zPosition = 1
        addChild(box)

        let titleNode = label(x: rect.midX, y: rect.midY, size: 14, align: .center)
        titleNode.text = title
        return Button(bounds: rect, box: box, label: titleNode)
    }

    private func makeSlider(_ title: String, y: CGFloat) -> Slider {
        let track = CGRect(x: 789, y: y, width: 282, height: 5)
        let hitArea = track.insetBy(dx: -8, dy: -12)
        let trackNode = SKShapeNode(rect: track, cornerRadius: track.height / 2)
        trackNode.fillColor = hairline
        trackNode.strokeColor = .clear
        trackNode.zPosition = 1
        addChild(trackNode)

        let fill = SKShapeNode()
        fill.strokeColor = .clear
        fill.zPosition = 2
        addChild(fill)

        let thumb = SKShapeNode(circleOfRadius: 8)
        thumb.strokeColor = background
        thumb.lineWidth = 1.5
        thumb.zPosition = 3
        addChild(thumb)

        let titleNode = label(x: 781, y: y + 25, size: 15)
        titleNode.text = title
        let valueNode = label(x: 1079, y: y + 25, size: 15, align: .right)
        return Slider(bounds: hitArea, track: track, title: titleNode, value: valueNode, fill: fill, thumb: thumb)
    }

    private func style(_ button: Button, selected: Bool = false, enabled: Bool = true) {
        button.box.fillColor = selected ? accent : NSColor(hex: 0x171E2B)
        button.box.strokeColor = selected ? accent : hairline
        button.label.fontColor = selected ? background : ink
        let opacity: CGFloat = enabled ? 1 : 0.45
        button.box.alpha = opacity
        button.label.alpha = opacity
    }

    private func style(_ slider: Slider, value: Double, maximum: Double, enabled: Bool) {
        let clamped = min(maximum, max(0, value))
        let tint = enabled ? accent : muted
        var fillRect = slider.track
        fillRect.size.width *= clamped / maximum
        let radius = min(fillRect.width, fillRect.height) / 2
        slider.fill.path = fillRect.width > 0 ? CGPath(roundedRect: fillRect, cornerWidth: radius, cornerHeight: radius, transform: nil) : nil
        slider.fill.fillColor = tint
        slider.thumb.position = CGPoint(x: fillRect.maxX, y: fillRect.midY)
        slider.thumb.fillColor = tint
        slider.title.fontColor = enabled ? ink : muted
        slider.value.text = "\(Int((clamped * 100).rounded())) %"
        slider.value.fontColor = tint
    }

    private func shortName(_ name: String) -> String {
        let limit = 22
        return name.count > limit ? "\(name.prefix(limit))…" : name
    }
}
