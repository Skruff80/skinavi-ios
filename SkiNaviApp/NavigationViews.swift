import SwiftUI
import SkiNaviCore

/// Oberer Banner während der Tour: aktueller Hang und nächste Warnung.
struct NavigationBanner: View {
    @Environment(NavigationController.self) private var nav

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let p = nav.progress, p.isOffRoute {
                Text("Route verlassen").font(.title2.weight(.bold))
                Text("Abstand \(Int(p.distanceToRouteM)) m zur geplanten Spur").font(.subheadline)
            } else if let s = nav.current {
                Text("\(nav.isSimulation ? "Simulation · " : "")\(nav.currentVerdict.german)")
                    .font(.caption).opacity(0.8)
                Text("Hang \(Int(s.slope.rounded()))° · \(s.aspect?.shortGerman ?? "flach") · \(s.h) m")
                    .font(.title2.weight(.bold))
                if let w = nav.warning {
                    let core = w.inCoreZone ? ", Kernzone" : ""
                    let limit = w.limit == 0 ? "keine Touren" : "Grenze \(w.limit)°"
                    Text("\(w.distanceM < 30 ? "Jetzt" : "In \(w.distanceM) m"): \(w.slope)° \(w.aspect?.shortGerman ?? "")\(core), \(limit)")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(w.verdict.color, in: RoundedRectangle(cornerRadius: 8))
                } else {
                    Text("Keine kritischen Hänge in den nächsten 150 m").font(.subheadline)
                }
            } else {
                Text("Position wird gesucht …").font(.title3.weight(.semibold))
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Brand.navy, in: RoundedRectangle(cornerRadius: 18))
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 3).fill(nav.currentVerdict.color).frame(width: 6).padding(.vertical, 10)
        }
        .padding(.top, 4)
    }
}

/// Untere Leiste während der Tour.
struct NavigationPanel: View {
    @Environment(NavigationController.self) private var nav
    @State private var showSOS = false

    var body: some View {
        @Bindable var nav = nav
        VStack(spacing: 12) {
            HStack {
                stat(nav.current.map { "\($0.h) m" } ?? "–", "Höhe")
                stat(nav.tour.map { t in nav.current.map { "\(max(0, t.summitAltitude - $0.h))" } ?? "–" } ?? "–", "Hm bis Gipfel")
                stat(nav.tour?.difficulty ?? "–", "SAC")
            }
            HStack {
                Button(role: .destructive) { nav.stop() } label: { Text("Beenden").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent).tint(Brand.signal)
                Toggle(isOn: $nav.voiceEnabled) { Label("Ton", systemImage: "speaker.wave.2.fill") }
                    .toggleStyle(.button).tint(.white)
                Button { showSOS = true } label: { Text("SOS").fontWeight(.heavy) }
                    .buttonStyle(.borderedProminent).tint(Verdict.avoid.color)
                    .accessibilityLabel("Notfall")
                if nav.isSimulation {
                    Button { nav.simulationSpeed = nav.simulationSpeed >= 4 ? 1 : nav.simulationSpeed * 2 } label: {
                        Text("Tempo \(Int(nav.simulationSpeed))×")
                    }
                    .buttonStyle(.bordered).tint(.white)
                }
            }
            .controlSize(.large)
        }
        .foregroundStyle(.white)
        .padding(16)
        .background(Brand.navy, in: UnevenRoundedRectangle(topLeadingRadius: 22, topTrailingRadius: 22))
        .ignoresSafeArea(edges: .bottom)
        .sheet(isPresented: $showSOS) { EmergencyView(fallback: nav.lastCoordinate) }
    }

    private func stat(_ v: String, _ l: String) -> some View {
        VStack(spacing: 2) {
            Text(v).font(.title3.weight(.bold))
            Text(l).font(.caption).opacity(0.7)
        }
        .frame(maxWidth: .infinity)
    }
}
