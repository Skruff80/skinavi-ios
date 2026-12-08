import CoreLocation
import Observation
import SwiftUI
import SkiNaviCore

/// Einmalige Positionsabfrage für den Notfall.
@MainActor
@Observable
final class LocationProvider: NSObject, CLLocationManagerDelegate {
    private(set) var location: CLLocation?
    private(set) var failed = false
    @ObservationIgnored private let manager = CLLocationManager()

    func request() {
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.requestWhenInUseAuthorization()
        manager.requestLocation()
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let l = locations.last else { return }
        Task { @MainActor in self.location = l }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.failed = true }
    }
}

/// Notfall: Koordinaten, Anruf Rega und 112, Position teilen.
struct EmergencyView: View {
    var fallback: CLLocationCoordinate2D?
    @State private var provider = LocationProvider()
    @Environment(\.dismiss) private var dismiss

    private var coordinate: CLLocationCoordinate2D? { provider.location?.coordinate ?? fallback }

    private var shareText: String? {
        guard let c = coordinate else { return nil }
        let lv = SwissCoordinates.lv95(latitude: c.latitude, longitude: c.longitude)
        return "Notfall Skitour. Position: \(String(format: "%.5f, %.5f", c.latitude, c.longitude)) (LV95 \(lv.e) / \(lv.n)). https://map.geo.admin.ch/?lang=de&center=\(lv.e),\(lv.n)&z=10&crosshair=marker"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Group {
                        if let c = coordinate {
                            let lv = SwissCoordinates.lv95(latitude: c.latitude, longitude: c.longitude)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(String(format: "%.5f N, %.5f O", c.latitude, c.longitude))
                                Text("LV95 \(String(lv.e)) / \(String(lv.n))")
                                if let acc = provider.location?.horizontalAccuracy, acc >= 0 {
                                    Text("Genauigkeit \(Int(acc)) m").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        } else {
                            Text(provider.failed ? "Position nicht verfügbar" : "Position wird bestimmt …")
                        }
                    }
                    .font(.system(.title3, design: .monospaced).weight(.semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))

                    callButton("Rega anrufen: 1414", number: "1414")
                    callButton("Notruf 112", number: "112")
                    if let text = shareText {
                        ShareLink(item: text) {
                            Label("Position teilen", systemImage: "square.and.arrow.up")
                                .font(.headline)
                                .frame(maxWidth: .infinity, minHeight: 50)
                                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                    Text("Ruhig bleiben, Unfallort sichern, Verschüttete sofort mit LVS suchen. Ohne Netz: Notruf 112 versuchen, er nutzt jedes verfügbare Netz.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding()
            }
            .navigationTitle("Notfall")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Schliessen") { dismiss() } }
        }
        .task { provider.request() }
    }

    private func callButton(_ title: String, number: String) -> some View {
        Link(destination: URL(string: "tel:\(number)")!) {
            Text(title)
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(Verdict.avoid.color, in: RoundedRectangle(cornerRadius: 12))
        }
    }
}
