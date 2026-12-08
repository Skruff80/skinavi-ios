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
    /// Abschnitt, auf den die Karte zoomen soll (Token ändert sich bei jedem Antippen).
    private(set) var focusRange: (tourID: String, from: Int, to: Int, token: UUID)?

    func focus(tour: String, from: Int, to: Int) {
        focusRange = (tour, from, to, UUID())
    }
    /// nil = automatisch, 0 = heute, 1 = morgen
    private(set) var dayOffset: Int?
    @ObservationIgnored private var weatherData: [String: Data] = [:]

    private let engine = AssessmentEngine()

    /// Zeitpunkt, zu dem das angezeigte Bulletin geladen wurde (auch aus dem Gerätespeicher).
    private(set) var bulletinTime: Date?
    /// Letzter Ladeversuch, Grundlage für das automatische Neuladen.
    @ObservationIgnored private(set) var lastAttempt: Date?

    init() {
        loadCatalog()
        loadCached()
    }

    /// Hinweis, wenn das Bulletin abgelaufen oder der Stand älter als drei Stunden ist.
    var staleNote: String? {
        RefreshPolicy.staleness(bulletin: bulletin(for: selectedTour), dataTime: bulletinTime)
    }

    /// Neu laden, wenn der Stand veraltet ist (30 Minuten oder neue Bulletin Ausgabe um 08 und 17 Uhr).
    func refreshIfNeeded() async {
        if RefreshPolicy.needsRefresh(lastLoad: lastAttempt) { await refresh() }
    }

    // MARK: Gerätespeicher für Bulletin und Wetter

    private static var cacheDir: URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("conditions", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func cacheFile(_ name: String) -> URL {
        cacheDir.appendingPathComponent(name.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "." })
    }

    private func applyBulletins(_ data: Data) throws {
        let regions = Set(tours.compactMap(\.regionID))
        let all = try CAAMLParser.parse(data)
        bulletins = Dictionary(all.filter { regions.contains($0.regionID) }.map { ($0.regionID, $0) }, uniquingKeysWith: { a, _ in a })
    }

    private func loadCached() {
        if let data = try? Data(contentsOf: Self.cacheFile("bulletin.json")), (try? applyBulletins(data)) != nil {
            bulletinTime = UserDefaults.standard.object(forKey: "bulletinTime") as? Date
            bulletinError = "gespeicherter Stand"
        }
        for area in areas {
            if let data = try? Data(contentsOf: Self.cacheFile("weather-\(area).json")) { weatherData[area] = data }
        }
        computeWeather()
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

    /// Wetter eines Gebiets im Tourenfenster von heute (0) oder morgen (1), unabhängig von der Tagwahl.
    func weather(area: String?, dayOffset: Int) -> (window: DateInterval, conditions: WeatherConditions?) {
        let window = TourWindow.make(dayOffset: dayOffset).interval
        guard let area, let data = weatherData[area] else { return (window, nil) }
        return (window, try? OpenMeteo.conditions(from: data, tourWindow: window))
    }

    private func computeWeather() {
        var result: [String: WeatherConditions] = [:]
        for (area, data) in weatherData {
            if let w = try? OpenMeteo.conditions(from: data, tourWindow: tourWindow) { result[area] = w }
        }
        weather = result
    }

    func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        lastAttempt = Date()
        defer { isLoading = false; lastRefresh = Date() }
        do {
            let data = try await Self.fetchBulletinData()
            try applyBulletins(data)
            try? data.write(to: Self.cacheFile("bulletin.json"), options: .atomic)
            bulletinTime = Date()
            UserDefaults.standard.set(bulletinTime, forKey: "bulletinTime")
            bulletinError = bulletins.isEmpty ? "Regionen nicht im Bulletin" : nil
        } catch {
            // ohne Netz: gespeicherter Stand bleibt sichtbar
            bulletinError = bulletins.isEmpty ? "Bulletin nicht verfügbar" : "offline, gespeicherter Stand"
        }
        var failed = false
        for area in areas {
            guard let p = Self.weatherPoints[area] else { continue }
            do {
                let data = try await Self.fetchWeatherData(lat: p.lat, lon: p.lon, elevation: p.elevation)
                weatherData[area] = data
                try? data.write(to: Self.cacheFile("weather-\(area).json"), options: .atomic)
            } catch {
                failed = true
            }
        }
        computeWeather()
        weatherError = failed ? (weather.isEmpty ? "Wetter nicht verfügbar" : "Wetter teilweise offline, gespeicherter Stand") : nil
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

    nonisolated static func fetchBulletinData() async throws -> Data {
        var request = URLRequest(url: CAAMLParser.bulletinURL)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, _) = try await URLSession.shared.data(for: request)
        return data
    }

    nonisolated static func fetchWeatherData(lat: Double, lon: Double, elevation: Int) async throws -> Data {
        let url = OpenMeteo.forecastURL(latitude: lat, longitude: lon, elevation: elevation)
        let (data, _) = try await URLSession.shared.data(from: url)
        return data
    }
}
