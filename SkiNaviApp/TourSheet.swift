import SwiftUI
import SkiNaviCore

/// Untere Fläche: Tourenliste und Beurteilung der gewählten Tour.
struct TourSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(NavigationController.self) private var nav
    @State private var showSOS = false
    @State private var showLogbook = false
    @State private var offline = OfflineManager.shared

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Tag", selection: Binding(get: { model.window.dayOffset }, set: { model.setDay($0) })) {
                        Text("Heute").tag(0)
                        Text("Morgen").tag(1)
                    }
                    .pickerStyle(.segmented)
                    if model.isPreview {
                        Text("Das Bulletin für morgen erscheint um 17 Uhr. Bis dahin gilt die Bewertung mit dem heutigen Bulletin nur als Vorschau.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                if let tour = model.selectedTour {
                    let a = model.assessment(for: tour)
                    Section {
                        VerdictCard(tour: tour, assessment: a)
                            .listRowInsets(EdgeInsets())
                        ForEach(Array(a.reasons.enumerated()), id: \.offset) { _, r in
                            HStack(alignment: .top, spacing: 10) {
                                Circle().fill(r.verdict.color).frame(width: 10, height: 10).padding(.top, 5)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(r.text).font(.subheadline)
                                    if let from = r.from, let to = r.to {
                                        Button("Auf der Karte zeigen") { model.focus(tour: tour.id, from: from, to: to) }
                                            .font(.footnote.weight(.semibold))
                                            .buttonStyle(.borderless)
                                    }
                                }
                            }
                        }
                        if let advice = StartAdvisor.advice(tour: tour, weather: model.weather(for: tour)) {
                            Label(advice.text, systemImage: "clock")
                                .font(.subheadline)
                                .foregroundStyle(advice.verdict == .good ? Color.primary : Verdict.caution.color)
                        }
                        ElevationProfileView(tour: tour, assessment: a)
                        stats(tour, a)
                        WeatherDaysView(tour: tour)
                        HStack {
                            Button {
                                nav.start(tour: tour, assessment: a, simulate: false)
                            } label: {
                                Label("Tour starten", systemImage: "location.fill").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent).tint(Brand.signal)
                            Button {
                                nav.start(tour: tour, assessment: a, simulate: true)
                            } label: {
                                Label("Simulieren", systemImage: "play.fill").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                        }
                        .controlSize(.large)
                        if let url = tour.sacUrl {
                            Link(destination: url) { Label("Beschreibung im SAC Tourenportal", systemImage: "book") }
                        }
                    }
                }
                ForEach(model.areas, id: \.self) { area in
                Section {
                    ForEach(model.tours.filter { $0.area == area }) { tour in
                        let v = model.assessment(for: tour).verdict
                        Button {
                            model.selectedTourID = tour.id
                        } label: {
                            HStack(spacing: 10) {
                                Circle().fill(v.color).frame(width: 12, height: 12)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(tour.summit) \(tour.summitAltitude) m").font(.body.weight(.semibold))
                                    Text("\(tour.name) · \(tour.regionName ?? "")").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    if v != .good {
                                        Text(AssessmentEngine.mainReason(model.assessment(for: tour)))
                                            .font(.caption).foregroundStyle(Verdict.caution.color)
                                    }
                                }
                                Spacer()
                                Text(tour.difficulty ?? "").font(.caption.monospaced()).foregroundStyle(.secondary)
                                if tour.id == model.selectedTourID { Image(systemName: "checkmark").foregroundStyle(.tint) }
                            }
                        }
                        .foregroundStyle(.primary)
                        .accessibilityLabel("\(tour.summit), \(tour.name), \(v.german)")
                    }
                } header: {
                    HStack {
                        Text(area)
                        Spacer()
                        offlineButton(area)
                    }
                }
                }
                Section {
                    Text("Die Ampel ist eine Planungshilfe und ersetzt weder das vollständige Lawinenbulletin noch die Beurteilung vor Ort, Ausbildung und Notfallausrüstung (LVS, Schaufel, Sonde).")
                        .font(.footnote).foregroundStyle(.secondary)
                    Text("\(AppInfo.privateNotice)").font(.footnote).foregroundStyle(.secondary)
                    Text(model.dataSource).font(.caption2).foregroundStyle(.secondary)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("SkiNavi")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showSOS = true } label: { Text("SOS").fontWeight(.heavy).foregroundStyle(Verdict.avoid.color) }
                        .accessibilityLabel("Notfall")
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { showLogbook = true } label: { Image(systemName: "book") }
                        .accessibilityLabel("Tourenbuch")
                    Button { Task { await model.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                        .disabled(model.isLoading)
                        .accessibilityLabel("Bulletin und Wetter aktualisieren")
                }
            }
            .sheet(isPresented: $showSOS) { EmergencyView(fallback: nil) }
        }
        .sheet(isPresented: $showLogbook) { LogbookView() }
        .background(
            EmptyView().sheet(item: Binding(get: { nav.finishedTrip }, set: { nav.finishedTrip = $0 })) { trip in
                LogEntrySheet(trip: trip)
            }
        )
    }

    @ViewBuilder
    private func offlineButton(_ area: String) -> some View {
        if let p = offline.progress[area] {
            Text("\(Int(p * 100)) %").font(.caption.monospacedDigit())
        } else {
            Button {
                let tours = model.tours.filter { $0.area == area }
                Task { await offline.download(area: area, tours: tours) }
            } label: {
                if let d = offline.savedDate(area: area) {
                    Label("Offline \(d.formatted(date: .numeric, time: .omitted))", systemImage: "checkmark.icloud")
                } else {
                    Label("Offline speichern", systemImage: "icloud.and.arrow.down")
                }
            }
            .font(.caption.weight(.semibold))
            .textCase(nil)
        }
    }

    private func stats(_ tour: Tour, _ a: TourAssessment) -> some View {
        HStack {
            stat(tour.ascent.map { "\($0)" } ?? "–", "Hm Aufstieg")
            stat(tour.ascentTime ?? "–", "Aufstieg")
            stat("\(Int((a.samples.map(\.slope).max() ?? 0).rounded()))°", "steilste Stelle")
            stat(String(format: "%.1f km", tour.lengthM / 1000), "Länge")
        }
    }

    private func stat(_ v: String, _ l: String) -> some View {
        VStack(spacing: 2) {
            Text(v).font(.headline)
            Text(l).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

struct VerdictCard: View {
    var tour: Tour
    var assessment: TourAssessment

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(assessment.verdict.german): \(tour.summit)")
                .font(.title2.weight(.bold))
            Text(tour.name).font(.subheadline.weight(.medium))
            if assessment.verdict == .good {
                Text(assessment.verdict.advice).font(.subheadline)
            } else {
                let main = AssessmentEngine.mainReason(assessment)
                (Text("Grund: ").bold() + Text(main)).font(.subheadline).padding(.top, 2)
                let others = assessment.reasons.filter { $0.verdict != .good && !$0.short.isEmpty && $0.short != main }.prefix(2).map(\.short)
                if !others.isEmpty {
                    Text("Ausserdem: " + others.joined(separator: " · ")).font(.footnote)
                }
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(assessment.verdict.color)
    }
}
