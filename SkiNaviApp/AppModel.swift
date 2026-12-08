import Foundation
import Observation
import SkiNaviCore

/// Zentraler Zustand: Touren, Lawinenbulletin, Wetter und Auswahl.
@MainActor
@Observable
final class AppModel {
    struct WeatherPoint: Sendable {
        var lat: Double
        var lon: Double
        var elevation: Int
        var label: String
    }

    /// Prognosepunkt pro Gebiet.
    static let weatherPoints: [String: WeatherPoint] = [
        "Stoos und Fronalpstock": WeatherPoint(lat: 46.969, lon: 8.638, elevation: 1900, label: "Fronalpstock 1900 m"),
        "Mythen": WeatherPoint(lat: 47.031, lon: 8.687, elevation: 1700, label: "Mythen 1700 m")
    ]

    private(set) var tours: [Tour] = []
    private(set) var areas: [String] = []
    private(set) var dataSource = ""
    /// Bulletins nach SLF Region.
    private(set) var bulletins: [String: AvalancheBulletin] = [:]
    private(set) var bulletinError: String?
    /// Wetter nach Gebiet.
    private(set) var weather: [String: WeatherConditions] = [:]
    private(set) var weatherError: String?
    private(set) var isLoading = false
    private(set) var lastRefresh: Date?
    var selectedTourID: String?

    private let engine = AssessmentEngine()

    init() {
        loadCatalog()
    }

    var selectedTour: Tour? { tours.first { $0.id == selectedTourID } }

    func bulletin(for tour: Tour?) -> AvalancheBulletin? { tour?.regionID.flatMap { bulletins[$0] } }
    func weather(for tour: Tour?) -> WeatherConditions? { tour?.area.flatMap { weather[$0] } }

    func assessment(for tour: Tour) -> TourAssessment {
        engine.assess(tour: tour, bulletin: bulletin(for: tour), weather: weather(for: tour))
    }

    /// Heute 07:00 bis 14:00, nach 14 Uhr der nächste Tag.
    var tourWindow: DateInterval {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Zurich") ?? .current
        let now = Date()
        var day = cal.startOfDay(for: now)
        if cal.component(.hour, from: now) >= 14, let next = cal.date(byAdding: .day, value: 1, to: day) { day = next }
        let start = cal.date(bySettingHour: 7, minute: 0, second: 0, of: day) ?? now
        let end = cal.date(bySettingHour: 14, minute: 0, second: 0, of: day) ?? now.addingTimeInterval(7 * 3600)
        return DateInterval(start: start, end: end)
    }

    func refresh() async {
        isLoading = true
        defer { isLoading = false; lastRefresh = Date() }
        let window = tourWindow
        let regions = Set(tours.compactMap(\.regionID))
        do {
            let all = try await Self.fetchBulletins()
            bulletins = Dictionary(all.filter { regions.contains($0.regionID) }.map { ($0.regionID, $0) }, uniquingKeysWith: { a, _ in a })
            bulletinError = bulletins.isEmpty ? "Regionen nicht im Bulletin" : nil
        } catch {
            bulletinError = "Bulletin nicht verfügbar"
        }
        var failed = false
        for area in areas {
            guard let p = Self.weatherPoints[area] else { continue }
            do {
                weather[area] = try await Self.fetchWeather(lat: p.lat, lon: p.lon, elevation: p.elevation, window: window)
            } catch {
                failed = true
            }
        }
        weatherError = failed ? "Wetter nicht vollständig verfügbar" : nil
    }

    private func loadCatalog() {
        guard let url = Bundle.main.url(forResource: "tours", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let catalog = try? TourCatalog.load(from: data) else { return }
        tours = catalog.tours
        areas = catalog.meta.areas ?? Array(Set(tours.compactMap(\.area))).sorted()
        dataSource = catalog.meta.source
        selectedTourID = tours.first { $0.summit == "Huser Stock" }?.id ?? tours.first?.id
    }

    nonisolated static func fetchBulletins() async throws -> [AvalancheBulletin] {
        let (data, _) = try await URLSession.shared.data(from: CAAMLParser.bulletinURL)
        return try CAAMLParser.parse(data)
    }

    nonisolated static func fetchWeather(lat: Double, lon: Double, elevation: Int, window: DateInterval) async throws -> WeatherConditions {
        let url = OpenMeteo.forecastURL(latitude: lat, longitude: lon, elevation: elevation)
        let (data, _) = try await URLSession.shared.data(from: url)
        return try OpenMeteo.conditions(from: data, tourWindow: window)
    }
}
