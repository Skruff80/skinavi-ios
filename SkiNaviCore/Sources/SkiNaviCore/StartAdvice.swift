import Foundation

/// Empfehlung zur Startzeit gegen Nassschnee an besonnten Steilhängen.
public struct StartAdvice: Sendable, Equatable {
    /// Ab hier liegt die Nullgradgrenze über den höchsten besonnten Steilhängen.
    public var deadline: Date
    /// nil, wenn die Nullgradgrenze schon am frühen Morgen über den Hängen liegt.
    public var latestStart: Date?
    public var height: Int
    public var verdict: Verdict
    public var text: String
}

public enum StartAdvisor {
    /// Aufstiegszeit in Stunden aus «03:00 h», sonst aus Höhenmetern (400 Hm pro Stunde).
    public static func ascentHours(_ tour: Tour) -> Double {
        let label = tour.ascentTime ?? ""
        let parts = label.prefix(5).split(separator: ":")
        if parts.count == 2, let h = Double(parts[0]), let m = Double(parts[1]) { return h + m / 60 }
        let lowest = tour.samples.map(\.h).min() ?? tour.summitAltitude
        return max(0.5, Double(tour.ascent ?? (tour.highestPoint - lowest)) / 400)
    }

    /// Spätester Start = Zeitpunkt, ab dem die Nullgradgrenze über den besonnten Steilhängen (ab 28°) liegt,
    /// minus Aufstieg minus 30 Minuten. Gleiche Regel wie `startAdvice` in web/js/core.js.
    public static func advice(tour: Tour, weather: WeatherConditions?) -> StartAdvice? {
        guard let weather, !weather.freezingHours.isEmpty else { return nil }
        let sunny = tour.samples.filter { ($0.aspect?.isSunExposed ?? false) && $0.slope >= 28 }
        guard let height = sunny.map(\.h).max() else { return nil }
        guard let hit = weather.freezingHours.first(where: { $0.value >= Double(height) }) else { return nil }
        if hit == weather.freezingHours[0] {
            return StartAdvice(deadline: hit.date, latestStart: nil, height: height, verdict: .caution,
                               text: "Nullgradgrenze liegt schon frühmorgens über \(height) m, den höchsten besonnten Steilhängen. Diese Hänge weichen früh auf: Tour mit Schattenhängen wählen oder verschieben.")
        }
        let asc = ascentHours(tour)
        let latest = hit.date.addingTimeInterval(-(asc + 0.5) * 3600)

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zurich
        let early = cal.component(.hour, from: latest) < 5
        let ascText = String(format: "%ld:%02ld h", Int(asc), Int(((asc - floor(asc)) * 60).rounded()))
        let text = early
            ? "Nullgradgrenze steigt um \(hhmm(hit.date)) über \(height) m, die höchsten besonnten Steilhänge. Mit \(ascText) Aufstieg kaum rechtzeitig machbar: Tour mit Schattenhängen wählen oder verschieben."
            : "Nullgradgrenze steigt um \(hhmm(hit.date)) über \(height) m, die höchsten besonnten Steilhänge. Start spätestens \(hhmm(latest)), damit diese Hänge vorher hinter dir liegen."
        return StartAdvice(deadline: hit.date, latestStart: latest, height: height, verdict: early ? .caution : .good, text: text)
    }

    static let zurich = TimeZone(identifier: "Europe/Zurich") ?? .current

    static func hhmm(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_CH")
        f.timeZone = zurich
        f.dateFormat = "HH:mm"
        return f.string(from: d)
    }
}
