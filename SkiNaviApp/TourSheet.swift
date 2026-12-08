import SwiftUI
import SkiNaviCore

/// Untere Fläche: Tourenliste und Beurteilung der gewählten Tour.
struct TourSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(NavigationController.self) private var nav

    var body: some View {
        NavigationStack {
            List {
                if let tour = model.selectedTour {
                    let a = model.assessment(for: tour)
                    Section {
                        VerdictCard(tour: tour, assessment: a)
                            .listRowInsets(EdgeInsets())
                        ForEach(Array(a.reasons.enumerated()), id: \.offset) { _, r in
                            HStack(alignment: .top, spacing: 10) {
                                Circle().fill(r.verdict.color).frame(width: 10, height: 10).padding(.top, 5)
                                Text(r.text).font(.subheadline)
                            }
                        }
                        if let advice = StartAdvisor.advice(tour: tour, weather: model.weather(for: tour)) {
                            Label(advice.text, systemImage: "clock")
                                .font(.subheadline)
                                .foregroundStyle(advice.verdict == .good ? Color.primary : Verdict.caution.color)
                        }
                        stats(tour, a)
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
                Section(area) {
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
                                }
                                Spacer()
                                Text(tour.difficulty ?? "").font(.caption.monospaced()).foregroundStyle(.secondary)
                                if tour.id == model.selectedTourID { Image(systemName: "checkmark").foregroundStyle(.tint) }
                            }
                        }
                        .foregroundStyle(.primary)
                        .accessibilityLabel("\(tour.summit), \(tour.name), \(v.german)")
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
                Button { Task { await model.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                    .disabled(model.isLoading)
                    .accessibilityLabel("Bulletin und Wetter aktualisieren")
            }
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
            Text(assessment.verdict.advice).font(.subheadline)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(assessment.verdict.color)
    }
}
