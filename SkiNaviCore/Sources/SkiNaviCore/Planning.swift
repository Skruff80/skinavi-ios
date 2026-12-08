import Foundation

/// Tourenfenster 07 bis 14 Uhr (Schweizer Zeit). Gleiche Regel wie `tourWindow` in web/js/core.js.
public enum TourWindow {
    public static let zurich = TimeZone(identifier: "Europe/Zurich") ?? .current

    /// dayOffset 0 = heute, 1 = morgen, nil = automatisch (nach 14 Uhr morgen).
    public static func make(dayOffset: Int?, now: Date = Date(), timeZone: TimeZone = zurich) -> (interval: DateInterval, dayOffset: Int) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let offset = dayOffset ?? (cal.component(.hour, from: now) >= 14 ? 1 : 0)
        let day = cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: now)) ?? now
        let start = cal.date(bySettingHour: 7, minute: 0, second: 0, of: day) ?? day
        let end = cal.date(bySettingHour: 14, minute: 0, second: 0, of: day) ?? start.addingTimeInterval(7 * 3600)
        return (DateInterval(start: start, end: end), offset)
    }

    /// Vor 17 Uhr gibt es noch kein Bulletin für morgen.
    public static func isPreview(dayOffset: Int, now: Date = Date(), timeZone: TimeZone = zurich) -> Bool {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        return dayOffset >= 1 && cal.component(.hour, from: now) < 17
    }
}

/// Schweizer Landeskoordinaten.
public enum SwissCoordinates {
    /// WGS84 nach LV95 (Näherungsformel swisstopo, etwa 1 m genau).
    public static func lv95(latitude: Double, longitude: Double) -> (e: Int, n: Int) {
        let p = (latitude * 3600 - 169_028.66) / 10_000
        let l = (longitude * 3600 - 26_782.5) / 10_000
        let e = 2_600_072.37 + 211_455.93 * l - 10_938.51 * l * p - 0.36 * l * p * p - 44.54 * l * l * l
        let n = 1_200_147.07 + 308_807.95 * p + 3745.25 * l * l + 76.63 * p * p - 194.56 * l * l * p + 119.79 * p * p * p
        return (Int(e.rounded()), Int(n.rounded()))
    }
}

public struct TileID: Hashable, Sendable {
    public var z: Int
    public var x: Int
    public var y: Int

    public init(z: Int, x: Int, y: Int) {
        self.z = z
        self.x = x
        self.y = y
    }
}

/// Kachelnummern im Web Mercator Raster.
public enum TileMath {
    public static func tiles(west: Double, east: Double, south: Double, north: Double, zMin: Int, zMax: Int) -> [TileID] {
        func tx(_ lon: Double, _ z: Int) -> Int { Int(floor((lon + 180) / 360 * pow(2, Double(z)))) }
        func ty(_ lat: Double, _ z: Int) -> Int {
            let r = lat * .pi / 180
            return Int(floor((1 - log(tan(r) + 1 / cos(r)) / .pi) / 2 * pow(2, Double(z))))
        }
        var out: [TileID] = []
        for z in zMin...zMax {
            for x in tx(west, z)...tx(east, z) {
                for y in ty(north, z)...ty(south, z) { out.append(TileID(z: z, x: x, y: y)) }
            }
        }
        return out
    }
}

// MARK: Tourenbuch

public struct TrackPoint: Codable, Sendable, Equatable {
    public var lat: Double
    public var lon: Double
    public var h: Int
    public var time: Date

    public init(lat: Double, lon: Double, h: Int, time: Date) {
        self.lat = lat
        self.lon = lon
        self.h = h
        self.time = time
    }
}

public struct LogEntry: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var tourID: String
    public var summit: String
    public var name: String
    public var simulated: Bool
    public var date: Date
    public var minutes: Int
    public var track: [TrackPoint]
    public var observations: [String]
    public var note: String
    public var verdict: Int

    public init(id: UUID = UUID(), tourID: String, summit: String, name: String, simulated: Bool, date: Date, minutes: Int,
                track: [TrackPoint], observations: [String], note: String, verdict: Int) {
        self.id = id; self.tourID = tourID; self.summit = summit; self.name = name; self.simulated = simulated
        self.date = date; self.minutes = minutes; self.track = track; self.observations = observations
        self.note = note; self.verdict = verdict
    }

    public static let observationChoices = ["Wummgeräusche", "Risse in der Schneedecke", "Frische Lawinen", "Triebschnee", "Nassschnee", "Gute Verhältnisse"]

    /// Länge des Tracks in Metern.
    public var lengthM: Double {
        zip(track, track.dropFirst()).reduce(0.0) { sum, pair in
            let (a, b) = pair
            let dLat = (b.lat - a.lat) * 111_320
            let dLon = (b.lon - a.lon) * 111_320 * cos(a.lat * .pi / 180)
            return sum + hypot(dLat, dLon)
        }
    }
}

public enum GPX {
    public static func document(name: String, points: [TrackPoint]) -> String {
        let iso = ISO8601DateFormatter()
        let pts = points.map {
            "<trkpt lat=\"\(String(format: "%.6f", $0.lat))\" lon=\"\(String(format: "%.6f", $0.lon))\"><ele>\($0.h)</ele><time>\(iso.string(from: $0.time))</time></trkpt>"
        }.joined()
        return "<?xml version=\"1.0\" encoding=\"UTF-8\"?><gpx version=\"1.1\" creator=\"SkiNavi\" xmlns=\"http://www.topografix.com/GPX/1/1\"><trk><name>\(escape(name))</name><trkseg>\(pts)</trkseg></trk></gpx>"
    }

    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
}

/// Wann Bulletin und Wetter neu geladen werden. Gleiche Regel wie `needsRefresh` in web/js/core.js.
public enum RefreshPolicy {
    /// Ausgabezeiten des SLF Bulletins (Ortszeit): 08 Uhr (Aktualisierung) und 17 Uhr (Hauptausgabe).
    public static let issueHours = [8, 17]
    public static let refreshAfter: TimeInterval = 30 * 60

    /// Letzte Ausgabezeit vor `now`.
    public static func latestIssue(now: Date, timeZone: TimeZone = TourWindow.zurich) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        var best = Date.distantPast
        for dayBack in [0, 1] {
            guard let day = cal.date(byAdding: .day, value: -dayBack, to: cal.startOfDay(for: now)) else { continue }
            for h in issueHours {
                if let d = cal.date(bySettingHour: h, minute: 0, second: 0, of: day), d <= now, d > best { best = d }
            }
        }
        return best
    }

    /// Neu laden, wenn noch nie geladen, älter als 30 Minuten oder seitdem eine Ausgabezeit verstrichen ist.
    public static func needsRefresh(lastLoad: Date?, now: Date = Date(), timeZone: TimeZone = TourWindow.zurich) -> Bool {
        guard let lastLoad else { return true }
        if now.timeIntervalSince(lastLoad) > refreshAfter { return true }
        return lastLoad < latestIssue(now: now, timeZone: timeZone)
    }

    /// Hinweis zur Aktualität für die Kopfzeile, nil wenn alles aktuell ist.
    public static func staleness(bulletin: AvalancheBulletin?, dataTime: Date?, now: Date = Date()) -> String? {
        if let bulletin, now > bulletin.validUntil { return "Bulletin abgelaufen, bitte aktualisieren" }
        if let dataTime, now.timeIntervalSince(dataTime) > 3 * 3600 {
            return "Stand vor \(Int(now.timeIntervalSince(dataTime) / 3600)) Stunden, bitte aktualisieren"
        }
        return nil
    }
}
