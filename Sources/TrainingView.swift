import AppKit
import SwiftUI

@MainActor
struct TrainingView: View {
    @ObservedObject var session: TrainingSession
    let onBack: @MainActor () -> Void
    let onSave: @MainActor (TrainingGeneration, TrainingCandidate, String) -> Bool

    @State private var selectedGeneration: Int?
    @State private var candidateID: Int?
    @State private var name = ""
    @State private var saveMessage = ""
    @State private var playbackStart: Date?
    @State private var playbackBase = 0.0

    private let background = Color(red: 0.04, green: 0.09, blue: 0.13)
    private let panel = Color(red: 0.07, green: 0.14, blue: 0.20)
    private let accent = Color(red: 0.34, green: 0.87, blue: 0.87)
    private let candidateColors: [Color] = [.mint, .orange, .pink, .cyan, .yellow, .purple]

    private var generation: TrainingGeneration? {
        session.generations.first { $0.id == selectedGeneration } ?? session.generations.last
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if let generation {
                HStack(alignment: .top, spacing: 16) {
                    playback(generation)
                    results(generation)
                }
            } else {
                preparation
            }
            footer
        }
        .padding(24)
        .frame(minWidth: 780, minHeight: 510)
        .foregroundStyle(.white)
        .background(background)
        .preferredColorScheme(.dark)
        .onExitCommand(perform: onBack)
        .onChange(of: session.generations.last?.id) { _ in
            if selectedGeneration == nil { resetPlayback() }
        }
    }

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                Text("KIESELRING").font(.caption.weight(.semibold)).foregroundStyle(accent)
                Text("Max Training").font(.system(size: 32, weight: .bold))
            }
            Spacer()
            if let latest = session.generations.last {
                metric("GENERATION", "\(latest.id) / \(TrainingSession.generationCount)")
                metric("IM ZIEL", "\(latest.finished) / \(latest.population)")
                metric("BESTE RUNDE", seconds(latest.bestTime))
                metric("MAX-REFERENZ", seconds(session.referenceTime))
            }
        }
    }

    private var preparation: some View {
        HStack(spacing: 24) {
            VStack(alignment: .leading, spacing: 20) {
                metric("MAX-REFERENZ", seconds(session.referenceTime))
                metric("GENERATIONEN", "\(TrainingSession.generationCount)")
                metric("FAHRER PRO GENERATION", "32")
                Text("Auto-Gas · 250/50").font(.callout).foregroundStyle(.secondary)
            }
            .frame(width: 195, alignment: .leading)
            Rectangle().fill(.white.opacity(0.12)).frame(width: 1)
            TrainingTrack(candidates: [], colors: candidateColors, elapsed: 0)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(panel, in: RoundedRectangle(cornerRadius: 12))
    }

    private func playback(_ generation: TrainingGeneration) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                ScrollView(.horizontal) {
                    HStack(spacing: 5) {
                        generationChip("Neueste", id: nil)
                        ForEach(session.generations) { row in generationChip("\(row.id)", id: row.id) }
                    }
                }
                .frame(maxWidth: .infinity)
                .accessibilityLabel("Generation auswählen")
                Spacer()
                Button(playbackStart == nil ? "Abspielen" : "Wiedergabe pausieren") { togglePlayback(generation) }
                    .buttonStyle(TrainingButtonStyle(prominent: false, accent: accent))
                Button("Von vorn") {
                    selectedGeneration = generation.id
                    playbackBase = 0
                    playbackStart = .now
                }
                .buttonStyle(TrainingButtonStyle(prominent: false, accent: accent))
            }
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: playbackStart == nil)) { context in
                let elapsed = min(length(of: generation), playbackElapsed(at: context.date))
                VStack(spacing: 6) {
                    TrainingTrack(candidates: generation.candidates, colors: candidateColors, elapsed: elapsed)
                    HStack {
                        Text("Replay ab Outlap")
                        Spacer()
                        Text(seconds(elapsed)).monospacedDigit()
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .onChange(of: elapsed >= length(of: generation)) { ended in
                    guard ended, playbackStart != nil else { return }
                    playbackBase = length(of: generation)
                    playbackStart = nil
                }
            }
            Text("Generation \(generation.id) · \(generation.finished) von \(generation.population) im Ziel")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .padding(15)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(panel, in: RoundedRectangle(cornerRadius: 12))
    }

    private func generationChip(_ title: String, id: Int?) -> some View {
        Button {
            selectedGeneration = id
            resetPlayback()
        } label: {
            Text(title).font(.callout.weight(.semibold))
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(selectedGeneration == id ? accent.opacity(0.26) : .white.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(id.map { "Generation \($0)" } ?? "Neueste Generation")
    }

    private func results(_ generation: TrainingGeneration) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Kandidaten").font(.headline)
            ScrollView {
                VStack(spacing: 5) {
                    ForEach(Array(generation.candidates.enumerated()), id: \.element.id) { index, candidate in
                        Button {
                            selectedGeneration = generation.id
                            candidateID = candidate.id
                            saveMessage = ""
                        } label: {
                            HStack(spacing: 8) {
                                Circle().fill(candidateColors[index % candidateColors.count]).frame(width: 9, height: 9)
                                Text("#\(candidate.id)").font(.body.weight(.semibold))
                                Spacer()
                                VStack(alignment: .trailing, spacing: 1) {
                                    Text(candidate.time.map { seconds($0) }
                                         ?? (candidate.sector == 6 ? "Nicht bestätigt" : "Nicht im Ziel"))
                                    Text("\(candidate.impacts) Kontakte · Sektor \(candidate.sector) / 6")
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            .padding(8)
                            .contentShape(Rectangle())
                            .background(candidateID == candidate.id ? accent.opacity(0.17) : .clear,
                                        in: RoundedRectangle(cornerRadius: 5))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            TextField("Name des Fahrers", text: $name).textFieldStyle(.roundedBorder)
            Button("Fahrer speichern") {
                guard let candidate = selectedCandidate(in: generation) else { return }
                if onSave(generation, candidate, name) {
                    saveMessage = "Fahrer in der Liste gespeichert."
                    name = ""
                } else {
                    saveMessage = "Der Fahrer konnte nicht gespeichert werden."
                }
            }
            .buttonStyle(TrainingButtonStyle(prominent: true, accent: accent))
            .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                      || selectedCandidate(in: generation)?.verifiedRecord == nil)
            if !saveMessage.isEmpty { Text(saveMessage).font(.caption) }
        }
        .padding(15)
        .frame(width: 252)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(panel, in: RoundedRectangle(cornerRadius: 12))
    }

    private var footer: some View {
        HStack {
            Button("Zurück", action: onBack)
                .buttonStyle(TrainingButtonStyle(prominent: false, accent: accent))
            Text(session.message)
                .font(.callout)
                .foregroundStyle(session.phase == .failed ? Color.orange : .secondary)
                .lineLimit(2)
            Spacer(minLength: 6)
            if session.isActive {
                Button("Beenden") { session.stop() }.disabled(session.isStopping)
                    .buttonStyle(TrainingButtonStyle(prominent: false, accent: accent))
                Button(session.phase == .paused ? "Fortsetzen" : "Pause") { session.togglePause() }
                    .buttonStyle(TrainingButtonStyle(prominent: true, accent: accent))
                    .disabled(session.isStopping)
            } else {
                Button(session.phase == .ready ? "Training starten" : "Neuen Lauf starten") {
                    selectedGeneration = nil
                    candidateID = nil
                    name = ""
                    resetPlayback()
                    session.start()
                }
                .buttonStyle(TrainingButtonStyle(prominent: true, accent: accent))
            }
        }
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(value).font(.system(.title3, design: .monospaced).weight(.semibold))
        }
        .padding(.leading, 9)
    }

    private struct TrainingButtonStyle: ButtonStyle {
        let prominent: Bool
        let accent: Color
        @Environment(\.isEnabled) private var enabled

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font(.callout.weight(.semibold))
                .foregroundStyle(prominent && enabled ? Color(red: 0.04, green: 0.12, blue: 0.16) : .white)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(prominent && enabled ? accent : .white.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                .overlay {
                    RoundedRectangle(cornerRadius: 6).stroke(.white.opacity(0.13), lineWidth: 1)
                }
                .opacity(configuration.isPressed ? 0.72 : enabled ? 1 : 0.5)
        }
    }

    private func selectedCandidate(in generation: TrainingGeneration) -> TrainingCandidate? {
        generation.candidates.first { $0.id == candidateID }
    }

    private func resetPlayback() {
        playbackStart = nil
        playbackBase = 0
        candidateID = nil
        saveMessage = ""
    }

    private func playbackElapsed(at date: Date) -> Double {
        playbackBase + (playbackStart.map { max(0, date.timeIntervalSince($0)) } ?? 0)
    }

    private func length(of generation: TrainingGeneration) -> Double {
        generation.candidates.map(\.duration).max() ?? 0
    }

    private func togglePlayback(_ generation: TrainingGeneration) {
        if playbackStart != nil {
            playbackBase = min(length(of: generation), playbackElapsed(at: .now))
            playbackStart = nil
        } else {
            if playbackBase >= length(of: generation) { playbackBase = 0 }
            selectedGeneration = generation.id
            playbackStart = .now
        }
    }

    private func seconds(_ time: Double?) -> String {
        time.map { String(format: "%.3f s", locale: Locale(identifier: "de_DE"), $0) } ?? "–"
    }
}

private struct TrainingTrack: View {
    let candidates: [TrainingCandidate]
    let colors: [Color]
    let elapsed: Double
    private let track = Track.northLoop

    var body: some View {
        Canvas { context, size in
            let xs = track.points.map(\.x)
            let ys = track.points.map(\.y)
            guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return }
            let scale = min(size.width / (maxX - minX + 82), size.height / (maxY - minY + 82))
            func map(_ point: Point) -> CGPoint {
                CGPoint(x: size.width / 2 + (point.x - (minX + maxX) / 2) * scale,
                        y: size.height / 2 - (point.y - (minY + maxY) / 2) * scale)
            }
            var course = Path()
            course.addLines(track.points.map(map))
            context.stroke(course, with: .color(.blue.opacity(0.44)),
                           style: StrokeStyle(lineWidth: (track.roadHalfWidth * 2 + 4) * scale,
                                              lineCap: .round, lineJoin: .round))
            context.stroke(course, with: .color(Color(red: 0.11, green: 0.22, blue: 0.30)),
                           style: StrokeStyle(lineWidth: track.roadHalfWidth * 2 * scale,
                                              lineCap: .round, lineJoin: .round))
            let start = track.marker(at: track.startDistance)
            var gate = Path()
            gate.addLines([map(start.position - start.side * track.roadHalfWidth),
                           map(start.position + start.side * track.roadHalfWidth)])
            context.stroke(gate, with: .color(.white.opacity(0.65)), lineWidth: 1.5)
            for (index, candidate) in candidates.enumerated() {
                guard let pose = candidate.pose(at: elapsed) else { continue }
                let color = colors[index % colors.count]
                let point = map(pose.point)
                let failed = pose.finished && candidate.time == nil
                let carScale = max(0.83, scale * 1.23)
                var carContext = context
                carContext.translateBy(x: point.x, y: point.y)
                carContext.rotate(by: .radians(-pose.heading))
                carContext.scaleBy(x: carScale, y: -carScale)
                carContext.opacity = failed ? 0.52 : 1
                for layer in FormulaCarArt.layers(paint: NSColor(color), wings: NSColor(hex: 0xFFF4E6)) {
                    let outline = Path(layer.path)
                    carContext.fill(outline, with: .color(Color(nsColor: layer.fill)))
                    if layer.width > 0 {
                        carContext.stroke(outline, with: .color(Color(nsColor: layer.stroke)),
                                          style: StrokeStyle(lineWidth: layer.width, lineJoin: .round))
                    }
                }
                if failed {
                    let badge = CGPoint(x: point.x + 13 * carScale, y: point.y - 8 * carScale)
                    var cross = Path()
                    cross.move(to: CGPoint(x: badge.x - 3, y: badge.y - 3))
                    cross.addLine(to: CGPoint(x: badge.x + 3, y: badge.y + 3))
                    cross.move(to: CGPoint(x: badge.x + 3, y: badge.y - 3))
                    cross.addLine(to: CGPoint(x: badge.x - 3, y: badge.y + 3))
                    context.stroke(cross, with: .color(color), lineWidth: 2)
                }
                let offset = CGFloat(index % 3 - 1) * 9
                context.draw(Text("#\(candidate.id)").font(.system(size: 9, weight: .bold)).foregroundColor(color),
                             at: CGPoint(x: point.x + offset, y: point.y - 14 * carScale - CGFloat(index / 3) * 9))
            }
        }
        .accessibilityLabel("Kieselring mit den aufgezeichneten Kandidaten")
    }
}
