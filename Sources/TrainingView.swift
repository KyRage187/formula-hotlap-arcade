import AppKit
import SwiftUI

@MainActor
struct TrainingView: View {
    @ObservedObject var session: TrainingSession
    let onBack: @MainActor () -> Void
    let onSave: @MainActor (TrainingGeneration, TrainingCandidate, String, TrainingInputs?) -> Bool

    private enum Screen {
        case setup, monitor, archive
    }

    @State private var screen = Screen.setup
    @State private var selectedDriver: Int?
    @State private var replayOffset = 0.0
    @State private var replayStartedAt: Date?
    @State private var name = ""
    @State private var saveMessage = ""
    @State private var limitDraft = ""
    @State private var limitNotice: String?
    @State private var lastAdvanceClick: TimeInterval?
    @FocusState private var editingLimit: Bool

    private var report: TrainingGeneration? { session.selectedGeneration }
    private var visibleLive: TrainingLiveFrame? { session.archiveRun == nil ? session.live : nil }
    private var candidates: [TrainingCandidate] { report?.candidates ?? [] }
    private var rankedCandidates: [TrainingCandidate] {
        candidates.sorted { a, b in
            switch (a.time, b.time) {
            case let (first?, second?): return first == second ? a.id < b.id : first < second
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil):
                if (a.progress ?? -1) != (b.progress ?? -1) {
                    return (a.progress ?? -1) > (b.progress ?? -1)
                }
                return a.sector == b.sector ? a.id < b.id : a.sector > b.sector
            }
        }
    }
    private var shownCandidates: [TrainingCandidate] {
        candidates.filter { selectedDriver == nil || $0.id == selectedDriver }
    }
    private var replayLength: Double { shownCandidates.map(\.duration).max() ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            switch screen {
            case .setup: setup
            case .monitor: monitor
            case .archive: archive
            }
        }
        .padding(22)
        .frame(minWidth: 800, maxWidth: .infinity, minHeight: 515, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(TrainingColor.ink)
        .background(TrainingColor.background)
        .tint(TrainingColor.accent)
        .preferredColorScheme(.dark)
        .onExitCommand(perform: goBack)
        .onChange(of: session.selection) { _ in resetReplay() }
        .onChange(of: report?.id) { _ in resetReplay() }
        .onChange(of: session.currentRun?.id) { _ in
            resetReplay()
            limitDraft = session.generationLimit.map(String.init) ?? ""
            limitNotice = nil
            lastAdvanceClick = nil
        }
        .onChange(of: session.live?.generation) { _ in
            if session.selection == nil { selectedDriver = nil }
        }
        .onChange(of: session.generationLimit) { _ in
            limitDraft = session.generationLimit.map(String.init) ?? ""
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button(action: goBack) { Label("Zurück", systemImage: "chevron.left") }
                .buttonStyle(.borderless)
            Text(screen == .archive ? "Frühere Läufe" : "Training")
                .font(.system(size: 28, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if screen == .setup {
                if session.currentRun != nil {
                    headerButton("Aktueller Lauf", icon: "dot.radiowaves.left.and.right") {
                        screen = .monitor
                    }
                }
                if !session.isActive && !session.archives.isEmpty {
                    headerButton("Frühere Läufe", icon: "clock.arrow.circlepath") { screen = .archive }
                }
            } else if screen == .monitor && session.isActive {
                Button(session.phase == .paused ? "Fortsetzen" : "Pause", action: session.togglePause)
                    .disabled(session.isStopping)
                Button("Beenden", action: session.stop)
                    .disabled(session.isStopping)
            }
        }
        .buttonStyle(.bordered)
        .frame(height: 37)
    }

    private func goBack() {
        switch screen {
        case .setup: onBack()
        case .monitor:
            if session.archiveRun != nil {
                session.closeArchive()
                screen = .archive
                return
            }
            session.pauseForDeparture()
            screen = .setup
        case .archive: screen = .setup
        }
    }

    private func headerButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.callout.weight(.medium))
                .padding(.horizontal, 12)
                .frame(height: 33)
                .background(TrainingColor.row, in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
    }

    private var archive: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                ForEach(session.archives) { run in
                    Button { openArchive(run.id) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "clock.arrow.circlepath")
                                .foregroundStyle(TrainingColor.accent)
                            Text(run.title).font(.headline)
                            Spacer()
                            Text("\(run.generations.count) abgeschlossen")
                                .font(.callout)
                                .foregroundStyle(TrainingColor.muted)
                            Image(systemName: "chevron.right")
                                .foregroundStyle(TrainingColor.muted)
                        }
                        .padding(12)
                        .background(TrainingColor.row, in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .trainingPanel()
    }

    private var setup: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 14) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        modulePicker
                        Divider()
                        TrainingParameterControl(
                            title: "Fahrer pro Generation",
                            value: Binding(get: { Double(session.driverCount) },
                                           set: { session.driverCount = Int($0) }),
                            range: 4...64, step: 1, fractionDigits: 0
                        )
                        let module = session.configurationModule.descriptor
                        if let parameter = module.mutationParameter {
                            TrainingParameterControl(
                                title: "Mutationsstärke",
                                value: Binding(get: { session.parameterValues[parameter.id] ?? parameter.defaultValue },
                                               set: { session.setMutation($0) }),
                                range: parameter.minimum...parameter.maximum,
                                step: parameter.step,
                                fractionDigits: parameter.kind == .integer ? 0 : decimalPlaces(parameter.step),
                                detail: "Bestimmt, wie stark der Algorithmus neue Fahrer variiert."
                            )
                            .id("\(module.id)/\(parameter.id)")
                        }
                    }
                    .padding(.trailing, 4)
                }
                .disabled(!session.canEditSetup)
                if !session.message.isEmpty {
                    Text(session.message)
                        .font(.callout)
                        .foregroundStyle(session.phase == .failed ? TrainingColor.warning : TrainingColor.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button {
                    session.start()
                    if session.isActive { screen = .monitor }
                } label: {
                    Text(session.isActive ? "Neuen Lauf starten" : "Training starten")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!session.canStart)
            }
            .padding(18)
            .frame(minWidth: 355, idealWidth: 435, maxWidth: 475, maxHeight: .infinity, alignment: .topLeading)
            .trainingPanel()

            VStack(alignment: .leading, spacing: 0) {
                Text("Kieselring")
                    .font(.title2.weight(.semibold))
                    .padding(16)
                TrainingTrackCanvas(drivers: [])
                    .padding(.horizontal, 8)
                    .padding(.bottom, 8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .trainingPanel()
        }
    }

    private var modulePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Algorithmus").font(.headline)
            Picker("Algorithmus", selection: Binding(get: { session.selectedModuleID }, set: { session.selectModule($0) })) {
                ForEach(session.modules, id: \.descriptor.id) { module in
                    Text(module.descriptor.name).tag(module.descriptor.id)
                }
            }
            .labelsHidden()
            .controlSize(.large)
            .accessibilityLabel("Algorithmus")
            Text(session.configurationModule.descriptor.modelDescription)
                .font(.callout)
                .foregroundStyle(TrainingColor.muted)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button { importFolder() } label: {
                    Label("Modul hinzufügen …", systemImage: "folder.badge.plus")
                }
                if let starter = Bundle.main.url(forResource: "Formula Hotlap Python Starter", withExtension: nil) {
                    Button {
                        _ = NSWorkspace.shared.open(starter)
                    } label: {
                        Label("Moduldateien öffnen", systemImage: "folder")
                    }
                }
            }
            .buttonStyle(.bordered)
            if session.configurationModule.script != nil {
                Text("Python läuft mit den Berechtigungen deines Benutzerkontos. Starte Module aus Quellen, denen du vertraust.")
                    .font(.callout)
                    .foregroundStyle(TrainingColor.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func importFolder() {
        let picker = NSOpenPanel()
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.allowsMultipleSelection = false
        picker.title = "Trainingsmodul importieren"
        picker.prompt = "Importieren"
        if picker.runModal() == .OK, let url = picker.url {
            session.importModule(from: url)
        }
    }

    private var monitor: some View {
        let message = limitNotice ?? session.message
        return VStack(spacing: 10) {
            if session.isActive { runControls }
            HStack(alignment: .top, spacing: 10) {
                historyRail
                trackPanel
                driverRail
            }
            Text(message.isEmpty ? " " : message)
                .font(.callout)
                .foregroundStyle(session.phase == .failed || limitNotice != nil ? TrainingColor.warning : TrainingColor.muted)
                .lineLimit(2)
                .frame(maxWidth: .infinity, minHeight: 32, maxHeight: 32, alignment: .topLeading)
        }
    }

    private var runControls: some View {
        HStack(spacing: 14) {
            HStack(spacing: 4) {
                Text("Tempo").foregroundStyle(TrainingColor.muted)
                ForEach(TrainingSpeed.allCases, id: \.rawValue) { speed in
                    Button { session.setTrainingSpeed(speed) } label: {
                        Text("\(speed.rawValue)×")
                            .fontWeight(session.trainingSpeed == speed ? .semibold : .regular)
                            .foregroundStyle(session.trainingSpeed == speed ? TrainingColor.accent : TrainingColor.ink)
                            .padding(.horizontal, 9)
                            .frame(height: 27)
                            .background(
                                session.trainingSpeed == speed ? TrainingColor.accent.opacity(0.16) : TrainingColor.row,
                                in: RoundedRectangle(cornerRadius: 5)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(session.trainingSpeed == speed ? [.isSelected] : [])
                    .accessibilityLabel("Tempo \(speed.rawValue)×")
                }
            }
            Button("Nächste Generation", action: advanceGeneration)
                .buttonStyle(.bordered)
                .disabled(!session.canControlGeneration || session.selection != nil)
                .help("Die aktuelle Live-Generation auswerten")
            Spacer(minLength: 0)
            Text("Stoppen nach Generation")
                .foregroundStyle(TrainingColor.muted)
            TextField("Ohne Limit", text: $limitDraft)
                .labelsHidden()
                .frame(width: 79)
                .multilineTextAlignment(.trailing)
                .accessibilityLabel("Stoppen nach Generation")
                .focused($editingLimit)
                .onSubmit {
                    commitLimit()
                    editingLimit = false
                }
                .onChange(of: editingLimit) { if !$0 { commitLimit() } }
                .disabled(!session.canControlGeneration)
            if session.generationLimit != nil {
                Button {
                    limitDraft = ""
                    commitLimit()
                } label: {
                    Image(systemName: "xmark.circle")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Stoppgrenze entfernen")
                .disabled(!session.canControlGeneration)
            }
        }
        .font(.callout)
        .padding(.horizontal, 11)
        .frame(height: 38)
        .trainingPanel()
        .disabled(session.isStopping)
    }

    private func advanceGeneration() {
        let now = ProcessInfo.processInfo.systemUptime
        if let lastAdvanceClick, now - lastAdvanceClick < NSEvent.doubleClickInterval { return }
        lastAdvanceClick = now
        session.advanceGeneration()
    }

    private func commitLimit() {
        let input = limitDraft.trimmingCharacters(in: .whitespaces)
        let previous = session.generationLimit.map(String.init) ?? ""
        guard input != previous else { return }
        let minimum = session.live?.generation ?? 1
        if input.isEmpty {
            limitNotice = session.setGenerationLimit(nil) ? nil : "Stoppgrenze konnte gerade nicht geändert werden."
        } else if let limit = Int(input), limit >= minimum {
            limitNotice = session.setGenerationLimit(limit) ? nil : "Stoppgrenze konnte gerade nicht geändert werden."
        } else {
            limitNotice = "Die Stoppgrenze muss mindestens der laufenden Generation entsprechen."
        }
        limitDraft = session.generationLimit.map(String.init) ?? ""
    }

    private var historyRail: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Läufe").font(.headline)
            if let run = session.displayedRun {
                VStack(alignment: .leading, spacing: 4) {
                    Text(run.title).lineLimit(2)
                    if let count = run.driverCount {
                        Text("\(count) Fahrer")
                        if let mutation = run.mutation {
                            Text("Mutation \(mutation.formatted(.number.precision(.fractionLength(2...6)).locale(Locale(identifier: "de_DE"))))")
                        }
                    } else {
                        Text("Setup nicht gespeichert")
                    }
                }
                .font(.caption)
                .foregroundStyle(TrainingColor.muted)
            }
            if session.archiveRun == nil && (session.isActive || session.live != nil) {
                railButton("Live", selected: session.selection == nil, icon: "dot.radiowaves.left.and.right",
                           highlight: TrainingColor.live) {
                    session.showGeneration(nil)
                }
            }
            if let summary = session.archiveRun == nil && session.selection == nil ? session.latestSummary : session.selectedSummary {
                generationRecap(summary)
            } else {
                Color.clear.frame(height: 83)
                    .accessibilityHidden(true)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 5) {
                    ForEach(session.displayedRun?.generations ?? [], id: \.self) { id in
                        railButton("Generation \(id)", selected: session.selection == id) {
                            session.showGeneration(id)
                        }
                    }
                }
            }
        }
        .padding(12)
        .frame(width: 163)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .trainingPanel()
    }

    private func openArchive(_ id: String) {
        guard !session.isActive else { return }
        session.openArchive(id)
        screen = .monitor
        resetReplay()
    }

    private func generationRecap(_ summary: TrainingGenerationSummary) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Generation \(summary.generation)").font(.callout.weight(.semibold))
            Text("\(summary.finished)/\(summary.population) im Ziel")
            if let best = summary.bestTime {
                Text("Beste Runde · \(trainingTime(best))")
            } else if let progress = summary.farthestProgress {
                Text("Fortschritt · \(progress.formatted(.number.precision(.fractionLength(0))))")
                    .help("Weitester Fortschritt seit der Outlap in Streckeneinheiten")
            }
            if summary.endReason == .early {
                Text("Vorzeitig beendet").foregroundStyle(TrainingColor.warning)
            } else if summary.endReason == .timeLimit {
                Text("Zeitlimit erreicht")
            } else if summary.endReason == .allDone {
                Text("Alle Versuche beendet")
            }
        }
        .font(.caption)
        .foregroundStyle(TrainingColor.muted)
        .monospacedDigit()
        .lineLimit(1)
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 83, alignment: .top)
        .background(TrainingColor.row, in: RoundedRectangle(cornerRadius: 6))
        .accessibilityElement(children: .combine)
    }

    private var trackPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            trackHeader
            if session.selection != nil {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: replayStartedAt == nil)) { timeline in
                    let elapsed = replayElapsed(at: timeline.date)
                    VStack(spacing: 0) {
                        TrainingTrackCanvas(drivers: historicalCars(at: elapsed))
                        playback(elapsed)
                    }
                    .onChange(of: replayLength > 0 && elapsed >= replayLength) { atEnd in
                        if atEnd {
                            replayOffset = replayLength
                            replayStartedAt = nil
                        }
                    }
                }
            } else {
                TrainingTrackCanvas(drivers: liveCars)
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .trainingPanel()
    }

    private var trackHeader: some View {
        let live = session.selection == nil ? visibleLive : nil
        let generation = session.selection ?? live?.generation
        let best = session.selectedSummary?.bestTime ?? live?.drivers.compactMap(\.time).min()
        let runBest = session.runBest
        return HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Text(generation.map { "Generation \($0)" } ?? "Kieselring")
                    .font(.title3.weight(.semibold))
                Text(report?.endReason == .early ? "\(session.displayedModuleName) · Vorzeitig beendet" : session.displayedModuleName)
                    .font(.caption)
                    .foregroundStyle(TrainingColor.muted)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(runBest.map { trainingTime($0.time) } ?? "–,––– s")
                        .font(.headline.monospacedDigit())
                    if let best = runBest {
                        Text("Gen. \(best.generation)")
                            .font(.caption.weight(.semibold))
                            .accessibilityLabel("Generation \(best.generation)")
                    }
                }
                .foregroundStyle(TrainingColor.accent)
                Text("Laufbestzeit").font(.caption).foregroundStyle(TrainingColor.muted)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            if let live {
                VStack(alignment: .trailing, spacing: 3) {
                    Text(trainingTime(live.elapsed)).font(.headline.monospacedDigit())
                    Text("Simulationszeit").font(.caption).foregroundStyle(TrainingColor.muted)
                }
            }
            VStack(alignment: .trailing, spacing: 3) {
                Text(best.map(trainingTime) ?? "–,––– s").font(.headline.monospacedDigit())
                Text("Schnellste Runde").font(.caption).foregroundStyle(TrainingColor.muted)
            }
        }
        .frame(height: 48, alignment: .topLeading)
    }

    private var liveCars: [TrainingMapCar] {
        guard let live = visibleLive else { return [] }
        return live.drivers.filter { selectedDriver == nil || $0.id == selectedDriver }.map { driver in
            TrainingMapCar(id: driver.id, point: Point(driver.x, driver.y), heading: driver.heading,
                           failed: driver.done && driver.time == nil)
        }
    }

    private func historicalCars(at elapsed: Double) -> [TrainingMapCar] {
        shownCandidates.compactMap { candidate in
            guard let pose = candidate.pose(at: elapsed) else { return nil }
            return TrainingMapCar(id: candidate.id, point: pose.point, heading: pose.heading,
                                  failed: pose.finished && candidate.time == nil)
        }
    }

    private func playback(_ elapsed: Double) -> some View {
        HStack(spacing: 8) {
            Button {
                if replayStartedAt != nil {
                    replayOffset = elapsed
                    replayStartedAt = nil
                } else {
                    if elapsed >= replayLength { replayOffset = 0 }
                    replayStartedAt = Date()
                }
            } label: {
                Image(systemName: replayStartedAt == nil ? "play.fill" : "pause.fill")
                    .frame(width: 16)
            }
            .accessibilityLabel(replayStartedAt == nil ? "Replay abspielen" : "Replay pausieren")
            Button { resetPlayback() } label: { Image(systemName: "backward.end").frame(width: 16) }
                .accessibilityLabel("Replay von vorn")
            Slider(value: Binding(get: { elapsed }, set: { value in
                replayOffset = value
                if replayStartedAt != nil { replayStartedAt = Date() }
            }), in: 0...max(0.01, replayLength))
            .accessibilityLabel("Replay-Zeitleiste")
            Text(trainingTime(elapsed))
                .font(.caption.monospacedDigit())
                .foregroundStyle(TrainingColor.muted)
                .frame(width: 58, alignment: .trailing)
        }
        .buttonStyle(.bordered)
        .disabled(replayLength <= 0)
        .frame(height: 37)
    }

    private func replayElapsed(at date: Date) -> Double {
        min(replayLength, replayOffset + (replayStartedAt.map { max(0, date.timeIntervalSince($0)) } ?? 0))
    }

    private func resetPlayback() {
        replayOffset = 0
        replayStartedAt = replayLength > 0 ? Date() : nil
    }

    private func resetReplay() {
        selectedDriver = nil
        name = ""
        saveMessage = ""
        resetPlayback()
    }

    private var driverRail: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Fahrer").font(.headline)
                Spacer()
                Text(driverCountLabel)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(TrainingColor.muted)
            }
            railButton("Alle Fahrer", selected: selectedDriver == nil, icon: "person.2") {
                selectDriver(nil)
            }
            .disabled(session.selection == nil && visibleLive == nil)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    if session.selection != nil {
                        ForEach(rankedCandidates) { candidate in
                            Button { selectDriver(candidate.id) } label: {
                                driverRow(id: candidate.id, time: candidate.time, sector: candidate.sector,
                                          impacts: candidate.impacts, done: true, selected: selectedDriver == candidate.id)
                            }
                            .buttonStyle(.plain)
                        }
                    } else if let live = visibleLive {
                        ForEach(live.drivers.sorted { $0.id < $1.id }, id: \.id) { driver in
                            Button { selectDriver(driver.id) } label: {
                                driverRow(id: driver.id, time: driver.time, sector: driver.sector,
                                          impacts: driver.impacts, done: driver.done, selected: selectedDriver == driver.id)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            if let report, let candidate = candidates.first(where: { $0.id == selectedDriver }),
               candidate.verifiedRecord != nil {
                saveControls(report: report, candidate: candidate)
            }
        }
        .padding(12)
        .frame(width: 201)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .trainingPanel()
    }

    private var driverCountLabel: String {
        if let report { return "\(report.finished)/\(report.population) im Ziel" }
        if let live = visibleLive {
            return "\(live.drivers.filter { $0.time != nil }.count)/\(live.drivers.count) im Ziel"
        }
        return "–"
    }

    private func selectDriver(_ id: Int?) {
        selectedDriver = id
        saveMessage = ""
        name = ""
        resetPlayback()
    }

    private func saveControls(report: TrainingGeneration, candidate: TrainingCandidate) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Fahrername", text: $name)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Name des gespeicherten Fahrers")
            Button("Fahrer speichern") {
                let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                let inputs = candidate.shareInputs(generation: report.id, legacyWinner: session.legacyWinner)
                saveMessage = onSave(report, candidate, trimmed, inputs) ? "Fahrer gespeichert." : "Speichern fehlgeschlagen."
            }
            .buttonStyle(.borderedProminent)
            .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if !saveMessage.isEmpty {
                Text(saveMessage).font(.caption).foregroundStyle(TrainingColor.muted)
            }
        }
    }

    private func railButton(_ title: String, selected: Bool, icon: String? = nil, highlight: Color? = nil,
                            action: @escaping () -> Void) -> some View {
        let accent = highlight ?? TrainingColor.accent
        let background = selected ? accent.opacity(0.24) : highlight?.opacity(0.12) ?? TrainingColor.row
        return Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon).font(.caption) }
                Text(title).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .font(.callout.weight(selected ? .semibold : .regular))
            .padding(.horizontal, 8)
            .frame(height: 33)
            .background(background, in: RoundedRectangle(cornerRadius: 6))
            .foregroundStyle(selected || highlight != nil ? accent : TrainingColor.ink)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .help(title)
    }

    private func driverRow(id: Int, time: Double?, sector: Int, impacts: Int, done: Bool, selected: Bool) -> some View {
        let status = time.map(trainingTime) ?? (done ? "Aus · S\(max(0, sector))" : sector > 0 ? "S\(sector)" : "Einfahrt")
        return HStack(spacing: 7) {
            Circle().fill(trainingTint(id)).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text("Fahrer \(id)").font(.callout.weight(.medium)).lineLimit(1)
                Text("\(impacts) \(impacts == 1 ? "Kontakt" : "Kontakte")")
                    .font(.caption2)
                    .foregroundStyle(TrainingColor.muted)
                    .lineLimit(1)
            }
            Spacer(minLength: 1)
            Text(status)
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(done && time == nil ? TrainingColor.warning : TrainingColor.ink)
                .lineLimit(1)
        }
        .padding(.horizontal, 7)
        .frame(height: 40)
        .background(selected ? TrainingColor.accent.opacity(0.17) : TrainingColor.row, in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private func decimalPlaces(_ step: Double) -> Int {
        var shifted = step
        for count in 0..<8 {
            if abs(shifted - shifted.rounded()) < 0.000001 && shifted >= 1 { return count }
            shifted *= 10
        }
        return 8
    }
}

private struct TrainingParameterControl: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let fractionDigits: Int
    var detail: String? = nil

    @FocusState private var editing: Bool
    @State private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title).font(.system(size: 16, weight: .semibold))
                Spacer()
                TextField(title, text: $draft)
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 17, weight: .semibold, design: .monospaced))
                    .multilineTextAlignment(.trailing)
                    .frame(width: 106)
                    .focused($editing)
                    .accessibilityLabel("\(title), Zahlenwert")
                    .onSubmit {
                        commitDraft()
                        editing = false
                    }
            }
            if let detail {
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(TrainingColor.muted)
            }
            Slider(value: Binding(get: { normalized(value) }, set: {
                value = normalized($0)
                draft = formatted(value)
            }), in: range)
            .controlSize(.large)
            .accessibilityLabel(title)

            HStack {
                Text(formatted(range.lowerBound))
                Spacer()
                Text(formatted(range.upperBound))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(TrainingColor.muted)
        }
        .onAppear { draft = formatted(value) }
        .onChange(of: value) { if !editing { draft = formatted($0) } }
        .onChange(of: editing) { if !$0 { commitDraft() } }
        .onChange(of: draft) { _ in
            if editing, let number = parsedDraft, range.contains(number) { value = normalized(number) }
        }
    }

    private var parsedDraft: Double? {
        let input = draft.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard let number = Double(input), number.isFinite else { return nil }
        return number
    }

    private func commitDraft() {
        if let number = parsedDraft { value = normalized(number) }
        draft = formatted(value)
    }

    private func normalized(_ number: Double) -> Double {
        guard number.isFinite, step > 0 else { return range.lowerBound }
        let clamped = min(range.upperBound, max(range.lowerBound, number))
        let snapped = range.lowerBound + ((clamped - range.lowerBound) / step).rounded() * step
        return min(range.upperBound, max(range.lowerBound, snapped))
    }

    private func formatted(_ number: Double) -> String {
        number.formatted(.number.grouping(.never).precision(.fractionLength(fractionDigits))
            .locale(Locale(identifier: "de_DE")))
    }
}

private enum TrainingColor {
    static let background = Color(red: 0.04, green: 0.09, blue: 0.13)
    static let panel = Color(red: 0.07, green: 0.14, blue: 0.20)
    static let row = Color(red: 0.08, green: 0.17, blue: 0.23)
    static let accent = Color(red: 0.34, green: 0.87, blue: 0.87)
    static let live = Color(red: 1, green: 0.40, blue: 0.42)
    static let ink = Color(red: 1, green: 0.96, blue: 0.91)
    static let muted = Color(red: 0.65, green: 0.74, blue: 0.80)
    static let warning = Color(red: 1, green: 0.69, blue: 0.58)
}

private extension View {
    func trainingPanel() -> some View {
        background(TrainingColor.panel, in: RoundedRectangle(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(TrainingColor.muted.opacity(0.17)) }
    }
}

private let trainingPaints: [NSColor] = [
    NSColor(hex: 0x58DFDF), NSColor(hex: 0xFFCF68), NSColor(hex: 0xF8888D), NSColor(hex: 0xBCA3FF),
    NSColor(hex: 0x8DEB9F), NSColor(hex: 0x78B9F4), NSColor(hex: 0xFF9C6C), NSColor(hex: 0xF9B2E6)
]

private func trainingTint(_ id: Int) -> Color {
    Color(nsColor: trainingPaints[abs(id % trainingPaints.count)])
}

private func trainingTime(_ time: Double) -> String {
    String(format: "%.3f s", locale: Locale(identifier: "de_DE"), time)
}

private struct TrainingMapCar {
    let id: Int
    let point: Point
    let heading: Double
    let failed: Bool
}

private struct TrainingTrackCanvas: View {
    let drivers: [TrainingMapCar]

    private static let track = Track.northLoop
    private static let xs = track.points.map(\.x)
    private static let ys = track.points.map(\.y)
    private static let carLayers = trainingPaints.map { FormulaCarArt.layers(paint: $0, wings: NSColor(hex: 0xFFF4E6)) }

    var body: some View {
        Canvas { context, size in
            guard let minX = Self.xs.min(), let maxX = Self.xs.max(),
                  let minY = Self.ys.min(), let maxY = Self.ys.max() else { return }
            let track = Self.track
            let scale = min(size.width / (maxX - minX + 88), size.height / (maxY - minY + 88))
            guard scale > 0 else { return }
            func map(_ point: Point) -> CGPoint {
                CGPoint(x: size.width / 2 + (point.x - (minX + maxX) / 2) * scale,
                        y: size.height / 2 - (point.y - (minY + maxY) / 2) * scale)
            }
            var course = Path()
            course.addLines(track.points.map(map))
            context.stroke(course, with: .color(Color(nsColor: NSColor(hex: 0x477180))),
                           style: StrokeStyle(lineWidth: (track.roadHalfWidth * 2 + 5) * scale,
                                              lineCap: .round, lineJoin: .round))
            context.stroke(course, with: .color(Color(nsColor: NSColor(hex: 0x294A64))),
                           style: StrokeStyle(lineWidth: track.roadHalfWidth * 2 * scale,
                                              lineCap: .round, lineJoin: .round))
            let start = track.marker(at: track.startDistance)
            var gate = Path()
            gate.addLines([map(start.position - start.side * track.roadHalfWidth),
                           map(start.position + start.side * track.roadHalfWidth)])
            context.stroke(gate, with: .color(TrainingColor.ink.opacity(0.7)), lineWidth: 1.5)
            for driver in drivers {
                draw(driver, in: context, at: map(driver.point), scale: max(0.42, scale))
            }
        }
        .accessibilityLabel("Streckenkarte des Kieselrings mit \(drivers.count) Fahrern")
    }

    private func draw(_ driver: TrainingMapCar, in context: GraphicsContext, at point: CGPoint, scale: Double) {
        var car = context
        car.translateBy(x: point.x, y: point.y)
        car.rotate(by: .radians(-driver.heading))
        car.scaleBy(x: scale, y: -scale)
        car.opacity = driver.failed ? 0.42 : 1
        for layer in Self.carLayers[abs(driver.id % Self.carLayers.count)] {
            let path = Path(layer.path)
            car.fill(path, with: .color(Color(nsColor: layer.fill)))
            if layer.width > 0 {
                car.stroke(path, with: .color(Color(nsColor: layer.stroke)), lineWidth: layer.width)
            }
        }
        if driver.failed {
            let size = 3.5
            var cross = Path()
            cross.addLines([CGPoint(x: point.x - size, y: point.y - size), CGPoint(x: point.x + size, y: point.y + size)])
            cross.move(to: CGPoint(x: point.x - size, y: point.y + size))
            cross.addLine(to: CGPoint(x: point.x + size, y: point.y - size))
            context.stroke(cross, with: .color(TrainingColor.warning), lineWidth: 1.5)
        }
    }
}
