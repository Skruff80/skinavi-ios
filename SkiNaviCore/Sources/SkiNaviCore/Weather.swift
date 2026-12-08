import Foundation

/// Ein Stundenwert einer Prognose.
public struct HourValue: Sendable, Equatable {
    public var date: Date
    public var value: Double

    public init(date: Date, value: Double) {
        self.date = date
        self.value = value
    }
}

/// Stundenwerte für den Verlauf in der App.
public struct WeatherHour: Sendable, Equatable {
    public var date: Date
    public var gustKmh: Double?
    public var windFromDeg: Double?
    public var snowCm: Double?
    public var freezingLevelM: Double?
    public var temperatureC: Double?

    public init(date: Date, gustKmh: Double? = nil, windFromDeg: Double? = nil, snowCm: Double? = nil,
                freezingLevelM: Double? = nil, temperatureC: Double? = nil) {
        self.date = date; self.gustKmh = gustKmh; self.windFromDeg = windFromDeg; self.snowCm = snowCm
        self.freezingLevelM = freezingLevelM; self.temperatureC = temperatureC
    }
}

/// Für die Tourenbeurteilung verdichtete Wetterlage im Tourenzeitfenster.
public struct WeatherConditions: Sendable, Equatable {
    /// Stärkste Böe im Zeitfenster (km/h).
    public var maxGustKmh: Double
    /// Neuschnee der letzten 72 Stunden vor Tourenbeginn (cm).
    public var newSnow72hCm: Double
    /// Schlechteste Sicht im Zeitfenster (m).
    public var minVisibilityM: Double
    /// Höchste Nullgradgrenze im Zeitfenster (m ü. M.).
    public var maxFreezingLevelM: Double
    /// Nullgradgrenze pro Stunde von 2 h vor bis 4 h nach dem Tourenfenster.
    public var freezingHours: [HourValue]
    public var minTemperatureC: Double?
    public var maxTemperatureC: Double?
    /// Windrichtung (woher, Grad) bei der stärksten Böe.
    public var windFromDeg: Double?
    /// Stundenwerte im Tourenfenster.
    public var hours: [WeatherHour]

    public init(maxGustKmh: Double, newSnow72hCm: Double, minVisibilityM: Double, maxFreezingLevelM: Double,
                freezingHours: [HourValue] = [], minTemperatureC: Double? = nil, maxTemperatureC: Double? = nil,
                windFromDeg: Double? = nil, hours: [WeatherHour] = []) {
        self.minTemperatureC = minTemperatureC
        self.maxTemperatureC = maxTemperatureC
        self.windFromDeg = windFromDeg
        self.hours = hours
        self.maxGustKmh = maxGustKmh
        self.newSnow72hCm = newSnow72hCm
        self.minVisibilityM = minVisibilityM
        self.maxFreezingLevelM = maxFreezingLevelM
        self.freezingHours = freezingHours
    }
}

/// Punktprognose von Open Meteo (https://open-meteo.com, Lizenz CC BY 4.0).
public enum OpenMeteo {
    public static func forecastURL(latitude: Double, longitude: Double, elevation: Int? = nil) -> URL {
        var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        c.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.4f", latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.4f", longitude)),
            URLQueryItem(name: "hourly", value: "wind_gusts_10m,wind_direction_10m,snowfall,visibility,freezing_level_height,temperature_2m"),
            URLQueryItem(name: "past_days", value: "3"),
            URLQueryItem(name: "forecast_days", value: "2"),
            URLQueryItem(name: "timezone", value: "Europe/Zurich")
        ]
        if let elevation { c.queryItems?.append(URLQueryItem(name: "elevation", value: String(elevation))) }
        return c.url!
    }

    public enum ParseError: Error { case noData }

    /// Verdichtet die Stundenwerte auf das Zeitfenster der Tour.
    public static func conditions(from data: Data, tourWindow: DateInterval) throws -> WeatherConditions {
        let r = try JSONDecoder().decode(Response.self, from: data)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: r.timezone ?? "Europe/Zurich")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm"
        let times = r.hourly.time.map { f.date(from: $0) }

        var gust = 0.0, snow = 0.0, vis = Double.infinity, freeze = 0.0, any = false
        var hours: [HourValue] = []
        var detail: [WeatherHour] = []
        var tMin = Double.infinity, tMax = -Double.infinity
        var windFrom: Double?
        let snowStart = tourWindow.start.addingTimeInterval(-72 * 3600)
        let hoursFrom = tourWindow.start.addingTimeInterval(-2 * 3600), hoursTo = tourWindow.end.addingTimeInterval(4 * 3600)
        for (i, t) in times.enumerated() {
            guard let t else { continue }
            if t >= snowStart && t < tourWindow.start, let s = r.hourly.snowfall?[safe: i] ?? nil { snow += s }
            if t >= hoursFrom && t <= hoursTo, let z = r.hourly.freezing_level_height?[safe: i] ?? nil {
                hours.append(HourValue(date: t, value: z))
            }
            guard tourWindow.contains(t) else { continue }
            any = true
            let dir = r.hourly.wind_direction_10m?[safe: i] ?? nil
            let temp = r.hourly.temperature_2m?[safe: i] ?? nil
            detail.append(WeatherHour(date: t, gustKmh: r.hourly.wind_gusts_10m?[safe: i] ?? nil, windFromDeg: dir,
                                      snowCm: r.hourly.snowfall?[safe: i] ?? nil,
                                      freezingLevelM: r.hourly.freezing_level_height?[safe: i] ?? nil, temperatureC: temp))
            if let temp { tMin = min(tMin, temp); tMax = max(tMax, temp) }
            if let g = r.hourly.wind_gusts_10m?[safe: i] ?? nil, g >= gust {
                gust = g
                if let dir { windFrom = dir } // Richtung bei der stärksten Böe
            }
            if let v = r.hourly.visibility?[safe: i] ?? nil { vis = min(vis, v) }
            if let z = r.hourly.freezing_level_height?[safe: i] ?? nil { freeze = max(freeze, z) }
        }
        guard any else { throw ParseError.noData }
        return WeatherConditions(maxGustKmh: gust, newSnow72hCm: snow,
                                 minVisibilityM: vis.isFinite ? vis : 50_000, maxFreezingLevelM: freeze, freezingHours: hours,
                                 minTemperatureC: tMin.isFinite ? tMin : nil, maxTemperatureC: tMax.isFinite ? tMax : nil,
                                 windFromDeg: windFrom, hours: detail)
    }

    struct Response: Decodable {
        let timezone: String?
        let hourly: Hourly
    }

    // swiftlint:disable identifier_name
    struct Hourly: Decodable {
        let time: [String]
        let wind_gusts_10m: [Double?]?
        let wind_direction_10m: [Double?]?
        let temperature_2m: [Double?]?
        let snowfall: [Double?]?
        let visibility: [Double?]?
        let freezing_level_height: [Double?]?
    }
    // swiftlint:enable identifier_name
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
