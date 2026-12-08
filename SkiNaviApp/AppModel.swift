import Foundation
import Observation
import SkiNaviCore

/// Zentraler Zustand: Touren, Lawinenbulletin, Wetter und Auswahl.
@MainActor
@Observable
final class AppModel {
    /// SLF Warnregion «Stoos».
    let regionID = "CH-2133"
    /// Referenzpunkt für die Wetterprognose (Fronalpstock).
    let weatherPoint = (lat: 46.969, lon: 8.638, elevation: 1900)

    private(set) var tours: [Tour] = []
    private(set) var dataSource = ""
    private(set) var bulletin: AvalancheBulletin?
    private(set) var bulletinError: String?
    private(set) var weather: WeatherConditions?
    private(set) var weatherError: String?
    private(set) var isLoading = false
    private(set) var lastRefresh: Date?
    var selectedTourID: String?

    private let engine = AssessmentEngine()

    init() {
        loadCatalog()
    }

    var selectedTour: Tour? { tours.first { $0.id == selectedTourID } }

    func assessment(for tour: Tour) -> TourAssessment {
        engine.assess(tour: tour, bulletin: bulletin, weather: weather)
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
        async let b = Self.fetchBulletin(regionID: regionID)
        async let w = Self.fetchWeather(lat: weatherPoint.lat, lon: weatherPoint.lon, elevation: weatherPoint.elevation, window: window)
        do {
            bulletin = try await b
            bulletinError = bulletin == nil ? "Region \(regionID) nicht im Bulletin" : nil
        } catch {
            bulletinError = "Bulletin nicht verfügbar"
        }
        do {
            weather = try await w
            weatherError = nil
        } catch {
            weatherError = "Wetter nicht verfügbar"
        }
    }

    private func loadCatalog() {
        guard let url = Bundle.main.url(forResource: "tours-stoos", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let catalog = try? TourCatalog.load(from: data) else { return }
        tours = catalog.tours
        dataSource = catalog.meta.source
        selectedTourID = tours.first { $0.summit == "Huser Stock" }?.id ?? tours.first?.id
    }

    nonisolated static func fetchBulletin(regionID: String) async throws -> AvalancheBulletin? {
        let (data, _) = try await URLSession.shared.data(from: CAAMLParser.bulletinURL)
        return try CAAMLParser.bulletin(for: regionID, in: data)
    }

    nonisolated static func fetchWeather(lat: Double, lon: Double, elevation: Int, window: DateInterval) async throws -> WeatherConditions {
        let url = OpenMeteo.forecastURL(latitude: lat, longitude: lon, elevation: elevation)
        let (data, _) = try await URLSession.shared.data(from: url)
        return try OpenMeteo.conditions(from: data, tourWindow: window)
    }
}
