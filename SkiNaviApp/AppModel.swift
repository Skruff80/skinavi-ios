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
        "Mythen": WeatherPoint(lat: 47.031, lon: 8.687, elevation: 1700, label: "Mythen 1700 m"),
        "Muotathal": WeatherPoint(lat: 46.93, lon: 8.824, elevation: 1800, label: "Bisistal 1800 m")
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
    /// nil = automatisch, 0 = heute, 1 = morgen
    private(set) var dayOffset: Int?
    @ObservationIgnored private var weatherData: [String: Data] = [:]

    private let engine = AssessmentEngine()

    init() {
        loadCatalog()
    }

    var selectedTour: Tour? { tours.first { $0.id == selectedTourID } }

    func bulletin(for tour: Tour?) -> AvalancheBulletin? { tour?.regionID.flatMap { bulletins[$0] } }
    func weather(for tour: Tour?) -> WeatherConditions? { tour?.area.flatMap { weather[$0] } }

    func assessment(for tour: Tour) -> TourAssessment {
        // Gültigkeit des Bulletins zum Start des gewählten Tourenfensters prüfen
        let at = max(Date(), window.interval.start)
        return engine.assess(tour: tour, bulletin: bulletin(for: tour), weather: weather(for: tour), at: at)
    }

    /// Tourenfenster 07 bis 14 Uhr des gewählten Tages.
    var window: (interval: DateInterval, dayOffset: Int) { TourWindow.make(dayOffset: dayOffset) }
    var tourWindow: DateInterval { window.interval }
    var isPreview: Bool { TourWindow.isPreview(dayOffset: window.dayOffset) }

    func setDay(_ offset: Int) {
        dayOffset = offset
        computeWeather()
    }

    private func computeWeather() {
        var result: [String: WeatherConditions] = [:]
        for (area, data) in weatherData {
            if let w = try? OpenMeteo.conditions(from: data, tourWindow: tourWindow) { result[area] = w }
        }
        weather = result
    }

    func refresh() async {
        isLoading = true
        defer { isLoading = false; lastRefresh = Date() }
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
                weatherData[area] = try await Self.fetchWeatherData(lat: p.lat, lon: p.lon, elevation: p.elevation)
            } catch {
                failed = true
            }
        }
        computeWeather()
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

    nonisolated static func fetchWeatherData(lat: Double, lon: Double, elevation: Int) async throws -> Data {
        let url = OpenMeteo.forecastURL(latitude: lat, longitude: lon, elevation: elevation)
        let (data, _) = try await URLSession.shared.data(from: url)
        return data
    }
}
