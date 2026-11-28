import AppKit

private enum MenuColor {
    static let background = NSColor(hex: 0x0B1622)
    static let panel = NSColor(hex: 0x101F2E)
    static let border = NSColor(hex: 0x2A4458)
    static let ink = NSColor(hex: 0xFFF4E6)
    static let muted = NSColor(hex: 0xA8BDC9)
    static let accent = NSColor(hex: 0x58DFDF)
}

final class MainMenuView: NSView {
    enum Screen {
        case home, training, settings
    }

    enum Action {
        case drive, training, replay(TrainedDriver), rival(TrainedDriver), camera(Bool), look(CircuitLook)
        case sharedDrivers, share(TrainedDriver), deleteDriver(TrainedDriver)
    }

    private enum Page {
        case home, training, settings, driver(TrainedDriver)

        init(_ screen: Screen) {
            switch screen {
            case .home: self = .home
            case .training: self = .training
            case .settings: self = .settings
            }
        }
    }

    private static let logicalSize = CGSize(width: 1120, height: 740)
    private let canvas = MenuCanvas()
    private let best: LapRecord?
    private let drivers: [TrainedDriver]
    private let driverNotice: String?
    private let onAction: (Action) -> Void
    private var page: Page
    private var rival: TrainedDriver?
    private var followsCar: Bool
    private var look: CircuitLook
    private var rivalButtons: [String: MenuControl] = [:]
    private var cameraButtons: [MenuControl] = []
    private var lookButtons: [MenuControl] = []
    private weak var libraryScroll: NSScrollView?
    private var libraryPosition = CGPoint.zero

    init(frame: NSRect, best: LapRecord?, drivers: [TrainedDriver],
         rival: TrainedDriver?, followsCar: Bool, look: CircuitLook,
         screen: Screen = .home, driverNotice: String? = nil, onAction: @escaping (Action) -> Void) {
        self.best = best
        self.drivers = drivers
        self.driverNotice = driverNotice
        self.rival = rival
        self.followsCar = followsCar
        self.look = look
        self.page = Page(screen)
        self.onAction = onAction
        super.init(frame: frame)
        addSubview(canvas)
        sizeCanvas()
        render()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var acceptsFirstResponder: Bool { true }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        sizeCanvas()
    }

    private func sizeCanvas() {
        let size = Self.logicalSize
        let scale = min(bounds.width / size.width, bounds.height / size.height)
        let scaled = CGSize(width: size.width * scale, height: size.height * scale)
        canvas.frame = CGRect(x: bounds.midX - scaled.width / 2, y: bounds.midY - scaled.height / 2,
                              width: scaled.width, height: scaled.height)
        canvas.bounds = CGRect(origin: .zero, size: size)
    }

    override func draw(_ dirtyRect: NSRect) {
        MenuColor.background.setFill()
        dirtyRect.fill()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.keyCode == 53 && goBack() { return true }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 && goBack() { return }
        if case .home = page, event.keyCode == 36 || event.keyCode == 76 {
            if !event.isARepeat { onAction(.drive) }
            return
        }
        super.keyDown(with: event)
    }

    @discardableResult
    private func goBack() -> Bool {
        switch page {
        case .home: return false
        case .driver: open(.training)
        case .training, .settings: open(.home)
        }
        return true
    }

    private func open(_ page: Page) {
        if let libraryScroll { libraryPosition = libraryScroll.contentView.bounds.origin }
        self.page = page
        render()
        window?.makeFirstResponder(self)
    }

    private func render() {
        canvas.subviews.forEach { $0.removeFromSuperview() }
        rivalButtons.removeAll()
        cameraButtons.removeAll()
        lookButtons.removeAll()
        libraryScroll = nil
        switch page {
        case .home:
            buildHeader(subtitle: "Zeitfahren", showsBest: true)
            buildHome()
        case .training:
            buildHeader(subtitle: "Training")
            buildTraining()
        case .settings:
            buildHeader(subtitle: "Einstellungen", showsBest: true)
            buildSettings()
        case let .driver(driver):
            buildHeader(subtitle: "Training · Fahrerprofil")
            buildDriver(driver)
        }
    }

    private func buildHeader(subtitle: String, showsBest: Bool = false) {
        label("Formula Hotlap", x: 47, y: 652, width: 530, height: 49, size: 42, weight: .semibold)
        label(subtitle, x: 49, y: 622, width: 535, height: 22, size: 18, color: MenuColor.muted)
        guard showsBest else { return }
        label("PERSÖNLICHE BESTZEIT", x: 802, y: 675, width: 269, height: 18,
              size: 12, weight: .semibold, color: MenuColor.muted, align: .right)
        label(time(best), x: 810, y: 623, width: 261, height: 44, size: 37, weight: .semibold,
              align: .right, monospaced: true)
    }

    private func buildHome() {
        let previewY: CGFloat = 244
        let previewHeight: CGFloat = 333
        let columnWidth: CGFloat = 500
        let left: CGFloat = 48
        let right: CGFloat = 572
        for x in [left, right] {
            card(CGRect(x: x, y: previewY, width: columnWidth, height: previewHeight), gradient: true)
        }
        label("Kieselring", x: left, y: 519, width: columnWidth, height: 40,
              size: 30, weight: .semibold, align: .center)
        let course = MenuCourse(frame: CGRect(x: left + 26, y: 268, width: columnWidth - 52, height: 241))
        course.look = look
        canvas.addSubview(course)

        label("Fahrertraining", x: right, y: 519, width: columnWidth, height: 40,
              size: 30, weight: .semibold, align: .center)
        label(drivers.count.formatted(.number.locale(Locale(identifier: "de_DE"))),
              x: right, y: 361, width: columnWidth, height: 93, size: 78,
              weight: .semibold, align: .center, monospaced: true)
        let countLabel = drivers.count == 1 ? "gespeicherter Fahrer" : "gespeicherte Fahrer"
        label(countLabel, x: right, y: 329, width: columnWidth, height: 30,
              size: 18, color: MenuColor.muted, align: .center)

        let drive = control("Fahren", rect: CGRect(x: left, y: 151, width: columnWidth, height: 69)) { [weak self] _ in
            self?.onAction(.drive)
        }
        drive.prominent = true
        drive.keyEquivalent = "\r"
        drive.keyEquivalentModifierMask = []
        drive.fontSize = 24
        drive.keyHint = "↵"

        let training = control("Trainieren", rect: CGRect(x: right, y: 151, width: columnWidth, height: 69)) { [weak self] _ in
            self?.open(.training)
        }
        training.prominent = true
        training.fontSize = 24
        let settings = control("", rect: CGRect(x: 1009, y: 38, width: 63, height: 44)) { [weak self] _ in
            self?.open(.settings)
        }
        settings.symbol = "gearshape"
        settings.setAccessibilityLabel("Einstellungen")
        settings.toolTip = "Einstellungen"
    }

    private func buildTraining() {
        let training = control("Trainieren", rect: CGRect(x: 48, y: 505, width: 1024, height: 69)) { [weak self] _ in
            self?.onAction(.training)
        }
        training.prominent = true
        training.fontSize = 24

        label("Gespeicherte Fahrer", x: 49, y: 440, width: 540, height: 38, size: 29, weight: .semibold)
        let shared = control("Geteilte Fahrer", rect: CGRect(x: 894, y: 439, width: 178, height: 44)) { [weak self] _ in
            self?.onAction(.sharedDrivers)
        }
        shared.symbol = "person.2"
        if drivers.isEmpty {
            card(CGRect(x: 48, y: 118, width: 1024, height: 301))
            label("Noch keine Fahrer gespeichert.", x: 71, y: 365, width: 710, height: 26,
                  size: 17, color: MenuColor.muted)
        } else {
            buildDriverList()
        }
        addBack()
        if let driverNotice {
            label(driverNotice, x: 205, y: 46, width: 867, height: 28, size: 16, color: MenuColor.ink)
        }
    }

    private func buildDriverList() {
        let viewport = CGRect(x: 48, y: 118, width: 1024, height: 301)
        let scroll = NSScrollView(frame: viewport)
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        let rowStride: CGFloat = 100
        let list = MenuListView(frame: CGRect(x: 0, y: 0, width: viewport.width,
                                              height: max(viewport.height, CGFloat(drivers.count) * rowStride)))
        for (index, driver) in drivers.enumerated() {
            let row = MenuCard(frame: CGRect(x: 0, y: CGFloat(index) * rowStride + 1,
                                             width: viewport.width - 12, height: rowStride - 12))
            list.addSubview(row)
            label(driver.name, x: 20, y: 44, width: 285, height: 32, size: 23, weight: .semibold, in: row)
            label("\(driver.modelType) · Generation \(driver.generation)", x: 21, y: 17, width: 377, height: 23,
                  size: 14, color: MenuColor.muted, in: row)
            label(time(driver.record), x: 383, y: 29, width: 128, height: 32, size: 24, weight: .semibold,
                  align: .right, monospaced: true, in: row)
            let info = control("Details", rect: CGRect(x: 522, y: 24, width: 86, height: 40), in: row) { [weak self] _ in
                self?.open(.driver(driver))
            }
            info.symbol = "info.circle"
            addReplay(driver, at: CGRect(x: 616, y: 24, width: 89, height: 40), in: row)
            addRival(driver, at: CGRect(x: 713, y: 24, width: 162, height: 40), in: row)
            if driver.shareInputs != nil {
                let share = control("Freigeben", rect: CGRect(x: 883, y: 24, width: 110, height: 40), in: row) { [weak self] _ in
                    self?.onAction(.share(driver))
                }
                share.setAccessibilityLabel("\(driver.name) für Freunde freigeben")
            }
        }
        scroll.documentView = list
        canvas.addSubview(scroll)
        scroll.contentView.scroll(to: libraryPosition)
        scroll.reflectScrolledClipView(scroll.contentView)
        libraryScroll = scroll
    }

    private func buildDriver(_ driver: TrainedDriver) {
        let panel = card(CGRect(x: 48, y: 160, width: 1024, height: 409), gradient: true)
        label(driver.name, x: 24, y: 323, width: 700, height: 58, size: 46, weight: .semibold, in: panel)
        label(time(driver.record), x: 746, y: 329, width: 252, height: 49, size: 38, weight: .semibold,
              align: .right, monospaced: true, in: panel)
        label("\(driver.modelType) · Generation \(driver.generation)", x: 25, y: 283, width: 945, height: 28,
              size: 17, color: MenuColor.muted, in: panel)
        label("Sektorzeiten", x: 25, y: 225, width: 400, height: 30, size: 20, weight: .semibold, in: panel)
        for sector in 1...min(6, driver.record.splits.count + 1) {
            guard let duration = driver.record.sectorTime(sector) else { continue }
            let x = 25 + CGFloat(sector - 1) * 164
            label("S\(sector)", x: x, y: 184, width: 145, height: 21, size: 14,
                  color: MenuColor.muted, monospaced: true, in: panel)
            label(seconds(duration), x: x, y: 150, width: 145, height: 30, size: 24, weight: .semibold,
                  monospaced: true, in: panel)
        }
        addReplay(driver, at: CGRect(x: 25, y: 36, width: 166, height: 46), in: panel)
        addRival(driver, at: CGRect(x: 201, y: 36, width: 239, height: 46), in: panel)
        if driver.shareInputs != nil {
            let share = control("Für Freunde freigeben", rect: CGRect(x: 450, y: 36, width: 225, height: 46), in: panel) { [weak self] _ in
                self?.onAction(.share(driver))
            }
            share.symbol = "square.and.arrow.up"
        }
        let delete = control("Fahrer löschen", rect: CGRect(x: 807, y: 36, width: 191, height: 46), in: panel) { [weak self] _ in
            self?.onAction(.deleteDriver(driver))
        }
        delete.destructive = true
        delete.symbol = "trash"
        delete.setAccessibilityLabel("\(driver.name) löschen")
        addBack()
    }

    private func addReplay(_ driver: TrainedDriver, at rect: CGRect, in container: NSView) {
        let replay = control("Replay", rect: rect, in: container) { [weak self] _ in self?.onAction(.replay(driver)) }
        replay.symbol = "play.fill"
        replay.isEnabled = GhostReplay(record: driver.record) != nil
    }

    private func addRival(_ driver: TrainedDriver, at rect: CGRect, in container: NSView) {
        let button = control("", rect: rect, in: container) { [weak self] _ in self?.chooseRival(driver) }
        rivalButtons[driver.id] = button
        button.isEnabled = GhostReplay(record: driver.record) != nil
        updateRivalButton(driver.id, button: button)
    }

    private func updateRivalButton(_ id: String, button: MenuControl) {
        let active = rival?.id == id
        button.title = active ? "Aktiver Rivale" : "Als Rivalen wählen"
        button.symbol = active ? "checkmark" : nil
        mark(button, selected: active)
    }

    private func chooseRival(_ driver: TrainedDriver) {
        rival = driver
        for (id, button) in rivalButtons { updateRivalButton(id, button: button) }
        onAction(.rival(driver))
    }

    private func buildSettings() {
        let panel = card(CGRect(x: 48, y: 171, width: 1024, height: 394), gradient: true)
        label("Kamera", x: 26, y: 310, width: 423, height: 42, size: 28, weight: .semibold, in: panel)
        let cameraChoices = [("Verfolgerkamera", true), ("Streckenübersicht", false)]
        for (index, (title, value)) in cameraChoices.enumerated() {
            let button = control(title, rect: CGRect(x: 26 + CGFloat(index) * 259, y: 251, width: 247, height: 48),
                                 in: panel) { [weak self] _ in self?.chooseCamera(value) }
            cameraButtons.append(button)
        }
        label("Streckenlicht", x: 26, y: 153, width: 423, height: 42, size: 28, weight: .semibold, in: panel)
        for (index, mode) in CircuitLook.allCases.enumerated() {
            let button = control(mode.rawValue, rect: CGRect(x: 26 + CGFloat(index) * 259, y: 94, width: 247, height: 48),
                                 in: panel) { [weak self] _ in self?.chooseLook(mode) }
            lookButtons.append(button)
        }
        updateSettings()
        addBack()
    }

    private func chooseCamera(_ value: Bool) {
        followsCar = value
        updateSettings()
        onAction(.camera(value))
    }

    private func chooseLook(_ mode: CircuitLook) {
        look = mode
        updateSettings()
        onAction(.look(mode))
    }

    private func updateSettings() {
        for (index, button) in cameraButtons.enumerated() { mark(button, selected: (index == 0) == followsCar) }
        for (mode, button) in zip(CircuitLook.allCases, lookButtons) { mark(button, selected: look == mode) }
    }

    private func mark(_ button: MenuControl, selected: Bool) {
        button.selected = selected
        button.setAccessibilityValue((selected ? "Ausgewählt" : "") as NSString)
    }

    private func addBack() {
        let back = control("Zurück", rect: CGRect(x: 48, y: 38, width: 139, height: 44)) { [weak self] _ in
            self?.goBack()
        }
        back.symbol = "chevron.left"
    }

    private func time(_ record: LapRecord?) -> String { record.map { seconds($0.time) } ?? "–,––– s" }

    private func seconds(_ value: Double) -> String {
        String(format: "%.3f s", locale: Locale(identifier: "de_DE"), value)
    }

    private func label(_ title: String, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, size: CGFloat,
                       weight: NSFont.Weight = .medium, color: NSColor = MenuColor.ink, align: NSTextAlignment = .left,
                       monospaced: Bool = false, in container: NSView? = nil) {
        let field = NSTextField(labelWithString: title)
        field.frame = CGRect(x: x, y: y, width: width, height: height)
        field.font = monospaced ? .monospacedDigitSystemFont(ofSize: size, weight: weight) : .systemFont(ofSize: size, weight: weight)
        field.textColor = color
        field.alignment = align
        field.lineBreakMode = .byTruncatingTail
        (container ?? canvas).addSubview(field)
    }

    @discardableResult
    private func card(_ rect: CGRect, gradient: Bool = false) -> MenuCard {
        let card = MenuCard(frame: rect)
        card.gradient = gradient
        canvas.addSubview(card)
        return card
    }

    private func control(_ title: String, rect: CGRect, in container: NSView? = nil,
                         _ action: @escaping (MenuControl) -> Void) -> MenuControl {
        let button = MenuControl(title: title, frame: rect, action: action)
        (container ?? canvas).addSubview(button)
        return button
    }
}

private final class MenuCanvas: NSView {
    override func draw(_ dirtyRect: NSRect) {
        MenuColor.background.setFill()
        dirtyRect.fill()
        MenuColor.border.setFill()
        for y in [601.0, 99.0] { CGRect(x: 48, y: y, width: 1024, height: 1).fill() }
    }
}

private final class MenuListView: NSView {
    override var isFlipped: Bool { true }
}

private final class MenuCard: NSView {
    var gradient = false

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let shape = NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10)
        if gradient {
            NSGradient(starting: NSColor(hex: 0x19354A), ending: MenuColor.panel)?.draw(in: shape, angle: -90)
        } else {
            MenuColor.panel.setFill()
            shape.fill()
        }
        (gradient ? NSColor(hex: 0x3B6476) : MenuColor.border).setStroke()
        shape.lineWidth = 1
        shape.stroke()
    }
}

private final class MenuCourse: NSView {
    var look = CircuitLook.floodlight { didSet { needsDisplay = true } }
    private let track = Track.northLoop

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let xs = track.points.map(\.x)
        let ys = track.points.map(\.y)
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return }
        let scale = min((bounds.width - 28) / (maxX - minX), (bounds.height - 24) / (maxY - minY))
        let palette = look.palette
        context.saveGState()
        context.translateBy(x: bounds.midX, y: bounds.midY)
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -(minX + maxX) / 2, y: -(minY + maxY) / 2)

        let path = NSBezierPath()
        path.move(to: CGPoint(x: track.points[0].x, y: track.points[0].y))
        for point in track.points.dropFirst() { path.line(to: CGPoint(x: point.x, y: point.y)) }
        path.close()
        path.lineJoinStyle = .round
        NSColor(hex: palette.rim).setStroke()
        path.lineWidth = track.roadHalfWidth * 1.48
        path.stroke()
        NSColor(hex: palette.asphalt).setStroke()
        path.lineWidth = track.roadHalfWidth * 1.20
        path.stroke()
        NSColor(hex: palette.rail).withAlphaComponent(0.88).setStroke()
        path.lineWidth = 3.2
        path.stroke()

        let start = track.marker(at: track.startDistance)
        context.translateBy(x: start.position.x, y: start.position.y)
        context.rotate(by: start.angle)
        MenuColor.accent.setFill()
        CGRect(x: -3, y: -track.roadHalfWidth * 0.82, width: 6, height: track.roadHalfWidth * 1.64).fill()
        context.restoreGState()
    }
}

private final class MenuControl: NSButton {
    var prominent = false { didSet { needsDisplay = true } }
    var selected = false { didSet { needsDisplay = true } }
    var destructive = false { didSet { needsDisplay = true } }
    var symbol: String? { didSet { needsDisplay = true } }
    var fontSize: CGFloat = 16 { didSet { needsDisplay = true } }
    var keyHint: String? { didSet { needsDisplay = true } }
    private let invoke: (MenuControl) -> Void
    private var hover = false
    private var area: NSTrackingArea?

    init(title: String, frame: NSRect, action: @escaping (MenuControl) -> Void) {
        invoke = action
        super.init(frame: frame)
        self.title = title
        isBordered = false
        focusRingType = .exterior
        target = self
        self.action = #selector(pressed)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func pressed() { invoke(self) }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let area = NSTrackingArea(rect: .zero, options: [.activeInKeyWindow, .mouseEnteredAndExited, .inVisibleRect], owner: self)
        addTrackingArea(area)
        self.area = area
    }

    override func mouseEntered(with event: NSEvent) { hover = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hover = false; needsDisplay = true }

    override var focusRingMaskBounds: NSRect { bounds.insetBy(dx: 1, dy: 1) }

    override func drawFocusRingMask() {
        NSColor.white.setFill()
        NSBezierPath(roundedRect: focusRingMaskBounds, xRadius: 7, yRadius: 7).fill()
    }

    override func draw(_ dirtyRect: NSRect) {
        let active = isEnabled && (hover || cell?.isHighlighted == true)
        let fill: NSColor
        let stroke: NSColor
        let text: NSColor
        if prominent {
            fill = active ? NSColor(hex: 0x90F3EF) : MenuColor.accent
            stroke = fill
            text = MenuColor.background
        } else if destructive {
            fill = active ? NSColor(hex: 0x492D3B) : NSColor(hex: 0x2D2432)
            stroke = NSColor(hex: 0x714450)
            text = NSColor(hex: 0xFFB9B7)
        } else if selected && isEnabled {
            fill = active ? NSColor(hex: 0x244557) : NSColor(hex: 0x173340)
            stroke = MenuColor.accent
            text = MenuColor.accent
        } else {
            fill = active ? NSColor(hex: 0x203B4E) : NSColor(hex: 0x132534)
            stroke = isEnabled ? MenuColor.border : MenuColor.border.withAlphaComponent(0.52)
            text = isEnabled ? MenuColor.ink : NSColor(hex: 0x758996)
        }
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 7, yRadius: 7)
        fill.setFill()
        shape.fill()
        stroke.setStroke()
        shape.lineWidth = 1
        shape.stroke()

        let title = NSAttributedString(string: title, attributes: [.font: NSFont.systemFont(ofSize: fontSize, weight: .semibold),
                                                                   .foregroundColor: text])
        let textSize = title.size()
        let iconSize: CGFloat = title.length == 0 ? 19 : 12
        let gap: CGFloat = title.length == 0 ? 0 : 9
        let icon = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
        let width = textSize.width + (icon == nil ? 0 : iconSize + gap)
        var leading = floor(bounds.midX - width / 2)
        if let icon {
            let iconRect = CGRect(x: leading, y: bounds.midY - iconSize / 2, width: iconSize, height: iconSize)
            let tinted = NSImage(size: iconRect.size, flipped: false) { rect in
                icon.draw(in: rect)
                text.setFill()
                rect.fill(using: .sourceAtop)
                return true
            }
            tinted.draw(in: iconRect)
            leading += iconSize + gap
        }
        title.draw(at: CGPoint(x: leading, y: floor(bounds.midY - textSize.height / 2)))
        if let keyHint {
            let key = CGRect(x: bounds.maxX - 45, y: bounds.midY - 12, width: 30, height: 24)
            MenuColor.background.withAlphaComponent(0.13).setFill()
            NSBezierPath(roundedRect: key, xRadius: 4, yRadius: 4).fill()
            let hint = NSAttributedString(string: keyHint, attributes: [.font: NSFont.systemFont(ofSize: 16, weight: .medium),
                                                                       .foregroundColor: text])
            hint.draw(at: CGPoint(x: key.midX - hint.size().width / 2, y: key.midY - hint.size().height / 2))
        }
    }
}
