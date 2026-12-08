import SwiftUI
import SkiNaviCore

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(NavigationController.self) private var nav
    @Environment(\.scenePhase) private var scenePhase
    @State private var showSlopes = true

    var body: some View {
        @Bindable var model = model
        ZStack(alignment: .top) {
            TourMapView(
                tours: model.tours,
                selectedID: model.selectedTourID,
                assessment: model.selectedTour.map { model.assessment(for: $0) },
                verdicts: Dictionary(model.tours.map { ($0.id, model.assessment(for: $0).verdict) }, uniquingKeysWith: { a, _ in a }),
                simulatedPosition: nav.simulatedPosition,
                focus: model.focusRange.map { f in (from: f.from, to: f.to, token: f.token) },
                showSlopes: showSlopes,
                onSelect: { id in if !nav.isActive { model.selectedTourID = id } }
            )
            .ignoresSafeArea()

            VStack(spacing: 8) {
                if nav.isActive {
                    NavigationBanner()
                } else {
                    ConditionsHeader()
                }
                HStack {
                    Spacer()
                    Button {
                        showSlopes.toggle()
                    } label: {
                        Label("Hangneigung", systemImage: showSlopes ? "triangle.fill" : "triangle")
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 10).padding(.vertical, 8)
                            .background(.regularMaterial, in: Capsule())
                    }
                    .accessibilityLabel(showSlopes ? "Hangneigung ausblenden" : "Hangneigung einblenden")
                }
                Spacer()
                Text("©swisstopo · SLF · Open Meteo")
                    .font(.caption2).foregroundStyle(.secondary)
                    .padding(4).background(.thinMaterial, in: RoundedRectangle(cornerRadius: 4))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, nav.isActive ? 150 : 8)
            }
            .padding(.horizontal, 12)

            if nav.isActive {
                VStack { Spacer(); NavigationPanel() }
            }
        }
        .sheet(isPresented: .constant(!nav.isActive)) {
            TourSheet()
                .presentationDetents([.fraction(0.33), .medium, .large])
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                .interactiveDismissDisabled()
        }
        .task { await model.refresh() }
        .task {
            // alle 5 Minuten prüfen, ob ein neues Bulletin fällig ist
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 300_000_000_000)
                await model.refreshIfNeeded()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await model.refreshIfNeeded() } }
        }
    }
}

/// Kopf mit Lawinengefahr und Wetter.
struct ConditionsHeader: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                let bulletin = model.bulletin(for: model.selectedTour)
                let rating = bulletin?.maxRating
                Text(rating.map { "\($0.level.rawValue)" } ?? "?")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .frame(width: 46, height: 46)
                    .background(rating?.level.color ?? .gray, in: RoundedRectangle(cornerRadius: 10))
                    .foregroundStyle(.black)
                VStack(alignment: .leading, spacing: 2) {
                    if let b = bulletin, let r = rating {
                        Text("Lawinengefahr \(r.level.german)\(r.subdivision.map { ", \($0.german)" } ?? "")")
                            .font(.subheadline.weight(.semibold))
                        Text(coreText(b)).font(.caption).foregroundStyle(.white.opacity(0.8))
                    } else {
                        Text(model.bulletinError ?? "Bulletin wird geladen …").font(.subheadline.weight(.semibold))
                    }
                }
                Spacer(minLength: 0)
                if model.isLoading { ProgressView().tint(.white) }
            }
            HStack(spacing: 6) {
                if let w = model.weather(for: model.selectedTour) {
                    stat("\(Int(w.maxGustKmh))", "Böen km/h", w.maxGustKmh >= 70 ? .avoid : w.maxGustKmh >= 45 ? .caution : nil)
                    stat("\(Int(w.newSnow72hCm)) cm", "Neuschnee 72 h", w.newSnow72hCm >= 50 ? .avoid : w.newSnow72hCm >= 20 ? .caution : nil)
                    stat(w.minVisibilityM >= 1000 ? "\(Int(w.minVisibilityM / 1000)) km" : "\(Int(w.minVisibilityM)) m", "Sicht",
                         w.minVisibilityM < 500 ? .avoid : w.minVisibilityM < 2000 ? .caution : nil)
                    stat("\(Int(w.maxFreezingLevelM))", "0° Grenze m", nil)
                } else {
                    Text(model.weatherError ?? "Wetter wird geladen …").font(.caption)
                }
            }
            if let note = model.staleNote {
                Label(note, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Verdict.caution.color)
            }
            if let b = model.bulletin(for: model.selectedTour) {
                Text("SLF Region \(b.regionName), gültig bis \(b.validUntil.formatted(date: .omitted, time: .shortened))")
                    .font(.caption2).foregroundStyle(.white.opacity(0.6))
            }
        }
        .foregroundStyle(.white)
        .padding(12)
        .background(Brand.navy, in: RoundedRectangle(cornerRadius: 18))
        .padding(.top, 4)
    }

    private func coreText(_ b: AvalancheBulletin) -> String {
        let problems = b.problems.map(\.type.german).joined(separator: ", ")
        let aspects = Aspect.allCases.filter { b.coreAspects.contains($0) }.map(\.shortGerman).joined(separator: " ")
        let height = b.coreLowerBound.map { " über \($0) m" } ?? ""
        return aspects.isEmpty ? problems : "\(problems) · \(aspects)\(height)"
    }

    private func stat(_ value: String, _ label: String, _ flag: Verdict?) -> some View {
        VStack(spacing: 1) {
            Text(value).font(.headline)
            Text(label).font(.caption2).opacity(0.75)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        .overlay(alignment: .bottom) {
            if let flag { Rectangle().fill(flag.color).frame(height: 3) }
        }
    }
}
