import SwiftUI

@MainActor
struct SharedDriversView: View {
    let client: SharedDriversClient?
    let driverToPublish: TrainedDriver?
    let onBack: @MainActor () -> Void
    let onReplay: @MainActor (TrainedDriver) -> Void
    let onDrive: @MainActor (TrainedDriver) -> Bool

    @State private var entries: [SharedDriverEntry] = []
    @State private var busy = false
    @State private var published = false
    @State private var message = "Klicke auf Aktualisieren, um geteilte Fahrer zu laden."
    @State private var actionTask: Task<Void, Never>?

    private let accent = Color(red: 0.34, green: 0.87, blue: 0.87)

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Button("Zurück", action: leave)
                .controlSize(.large)
            HStack {
                Text("Geteilte Fahrer").font(.system(size: 38, weight: .bold))
                Spacer()
                if client != nil {
                    Button("Aktualisieren") { actionTask = Task { await refresh() } }
                        .controlSize(.large)
                        .disabled(busy)
                }
            }
            if let driverToPublish, client != nil, !published {
                HStack {
                    Text(driverToPublish.name)
                    Spacer()
                    Button("Für Freunde freigeben") { actionTask = Task { await publish(driverToPublish) } }
                        .buttonStyle(.borderedProminent)
                        .disabled(busy)
                }
            }
            if entries.isEmpty {
                Text(client == nil ? "Die Fahrerfreigabe ist noch nicht verfügbar." : message)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(entries) { entry in
                            HStack(spacing: 12) {
                                Text(entry.name).font(.headline)
                                Spacer()
                                Text(String(format: "%.3f s", locale: Locale(identifier: "de_DE"), entry.time))
                                    .monospacedDigit()
                                Button("Replay ansehen") { actionTask = Task { await use(entry, drive: false) } }
                                Button("Als Ghost fahren") { actionTask = Task { await use(entry, drive: true) } }
                            }
                            .padding(14)
                            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
                .disabled(busy)
                if !message.isEmpty {
                    Text(message).font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        .padding(28)
        .frame(minWidth: 760, minHeight: 460)
        .foregroundStyle(.white)
        .background(Color(red: 0.04, green: 0.09, blue: 0.13))
        .tint(accent)
        .preferredColorScheme(.dark)
        .onExitCommand(perform: leave)
        .onDisappear { actionTask?.cancel() }
        .task {
            if client != nil, let driverToPublish { await publish(driverToPublish) }
        }
    }

    private func leave() {
        actionTask?.cancel()
        onBack()
    }

    private func refresh() async {
        await perform { client in
            entries = try await client.list()
            message = entries.isEmpty ? "Noch keine Fahrer freigegeben." : ""
        }
    }

    private func publish(_ driver: TrainedDriver) async {
        await perform { client in
            let entry = try await client.publish(driver)
            published = true
            entries.removeAll { $0.id == entry.id }
            entries.append(entry)
            entries.sort { $0.time < $1.time }
            message = "\(entry.name) ist für Freunde freigegeben."
        }
    }

    private func use(_ entry: SharedDriverEntry, drive: Bool) async {
        await perform { client in
            let driver = try await client.download(entry)
            try Task.checkCancellation()
            if drive {
                if !onDrive(driver) { message = "Der Ghost konnte nicht gespeichert werden." }
            } else {
                onReplay(driver)
            }
        }
    }

    private func perform(_ action: (SharedDriversClient) async throws -> Void) async {
        guard !busy, let client else { return }
        busy = true
        if entries.isEmpty { message = "Lädt …" }
        defer { busy = false }
        do {
            try await action(client)
        } catch {
            guard !Task.isCancelled else { return }
            message = error.localizedDescription
        }
    }
}
