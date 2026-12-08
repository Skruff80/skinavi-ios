import CoreTransferable
import Foundation
import Observation
import SwiftUI
import UniformTypeIdentifiers
import SkiNaviCore

/// Tourenbuch, gespeichert nur auf dem Gerät (Documents/logbook.json).
@MainActor
@Observable
final class LogStore {
    static let shared = LogStore()

    private(set) var entries: [LogEntry] = []

    private var file: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("logbook.json")
    }

    init() {
        if let data = try? Data(contentsOf: file) {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            entries = (try? decoder.decode([LogEntry].self, from: data)) ?? []
        }
    }

    func add(_ e: LogEntry) {
        entries.insert(e, at: 0)
        save()
    }

    func delete(at offsets: IndexSet) {
        entries.remove(atOffsets: offsets)
        save()
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(entries) { try? data.write(to: file, options: .atomic) }
    }
}

/// Abgeschlossene Tour, die ins Tourenbuch übernommen werden kann.
struct FinishedTrip: Identifiable {
    let id = UUID()
    var tour: Tour
    var verdict: Verdict
    var simulated: Bool
    var started: Date
    var track: [TrackPoint]
}

struct LogEntrySheet: View {
    var trip: FinishedTrip
    @State private var selected: Set<String> = []
    @State private var note = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    let minutes = Int(Date().timeIntervalSince(trip.started) / 60)
                    let probe = LogEntry(tourID: "", summit: "", name: "", simulated: false, date: trip.started, minutes: 0,
                                         track: trip.track, observations: [], note: "", verdict: 0)
                    Text("\(trip.tour.summit)\(trip.simulated ? " (Simulation)" : "") · \(String(format: "%.1f", probe.lengthM / 1000)) km · \(minutes) min")
                }
                Section("Was hast du beobachtet?") {
                    ForEach(LogEntry.observationChoices, id: \.self) { o in
                        Toggle(o, isOn: Binding(
                            get: { selected.contains(o) },
                            set: { if $0 { selected.insert(o) } else { selected.remove(o) } }
                        ))
                    }
                }
                Section("Notizen") {
                    TextField("Zum Beispiel Schneequalität oder Spuranlage", text: $note, axis: .vertical)
                        .lineLimit(3...8)
                }
            }
            .navigationTitle("Ins Tourenbuch?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Verwerfen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") {
                        LogStore.shared.add(LogEntry(
                            tourID: trip.tour.id, summit: trip.tour.summit, name: trip.tour.name, simulated: trip.simulated,
                            date: trip.started, minutes: Int(Date().timeIntervalSince(trip.started) / 60), track: trip.track,
                            observations: LogEntry.observationChoices.filter { selected.contains($0) },
                            note: note.trimmingCharacters(in: .whitespacesAndNewlines), verdict: trip.verdict.rawValue))
                        dismiss()
                    }
                }
            }
        }
    }
}

/// GPX Datei zum Teilen oder Speichern in Dateien.
struct GPXFile: Transferable {
    var entry: LogEntry

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .xml) { file in
            let day = ISO8601DateFormatter.string(from: file.entry.date, timeZone: .current, formatOptions: [.withFullDate])
            let name = "SkiNavi \(file.entry.summit) \(day)".filter { $0.isLetter || $0.isNumber || " ._-".contains($0) }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).gpx")
            try GPX.document(name: file.entry.summit, points: file.entry.track).write(to: url, atomically: true, encoding: .utf8)
            return SentTransferredFile(url)
        }
    }
}

struct LogbookView: View {
    @State private var store = LogStore.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if store.entries.isEmpty {
                    Text("Noch keine Einträge. Nach jeder Tour oder Simulation kannst du den Track mit deinen Beobachtungen speichern. Die Einträge bleiben nur auf diesem Gerät.")
                        .foregroundStyle(.secondary)
                }
                ForEach(store.entries) { e in
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(e.summit)\(e.simulated ? " · Simulation" : "")").font(.headline)
                        Text("\(e.date.formatted(date: .abbreviated, time: .shortened)) · \(String(format: "%.1f", e.lengthM / 1000)) km · \(e.minutes) min · Ampel \(Verdict(rawValue: e.verdict)?.german ?? "")")
                            .font(.caption).foregroundStyle(.secondary)
                        Text(e.name).font(.subheadline)
                        if !e.observations.isEmpty {
                            Text(e.observations.joined(separator: " · ")).font(.caption.weight(.semibold))
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(Verdict.caution.color.opacity(0.2), in: Capsule())
                        }
                        if !e.note.isEmpty { Text(e.note).font(.subheadline) }
                        ShareLink(item: GPXFile(entry: e), preview: SharePreview("\(e.summit).gpx")) {
                            Label("GPX teilen", systemImage: "square.and.arrow.up").font(.subheadline)
                        }
                        .buttonStyle(.borderless)
                    }
                    .padding(.vertical, 4)
                }
                .onDelete { store.delete(at: $0) }
            }
            .navigationTitle("Tourenbuch")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Fertig") { dismiss() } }
        }
    }
}
