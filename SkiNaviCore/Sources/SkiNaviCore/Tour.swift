import Foundation

/// Stichprobe entlang einer Tour (alle ~60 m) mit Gelände aus dem swisstopo Höhenmodell.
public struct TourSample: Codable, Sendable, Equatable {
    public var lon: Double
    public var lat: Double
    /// LV95 Koordinaten (Meter), praktisch für Distanzen.
    public var e: Double
    public var n: Double
    /// Höhe in m ü. M.
    public var h: Int
    /// Geländeneigung in Grad.
    public var slope: Double
    /// Exposition, nil bei flachem Gelände (< 5°).
    public var aspect: Aspect?

    public init(lon: Double, lat: Double, e: Double, n: Double, h: Int, slope: Double, aspect: Aspect?) {
        self.lon = lon; self.lat = lat; self.e = e; self.n = n; self.h = h; self.slope = slope; self.aspect = aspect
    }
}

public struct Tour: Codable, Sendable, Identifiable, Equatable {
    public var id: String
    /// Gebiet, z.B. «Mythen».
    public var area: String?
    /// SLF Warnregion, in der der grösste Teil der Tour liegt.
    public var regionID: String?
    public var regionName: String?
    public var summit: String
    public var summitAltitude: Int
    public var name: String
    /// SAC Skitourenskala (L, WS, ZS, S, ...).
    public var difficulty: String?
    public var ascentTime: String?
    public var ascent: Int?
    public var descent: Int?
    public var sacUrl: URL?
    /// Linienteile der Route, jeweils als Folge von Stichproben.
    public var parts: [[TourSample]]

    public init(id: String, area: String? = nil, regionID: String? = nil, regionName: String? = nil,
                summit: String, summitAltitude: Int, name: String, difficulty: String? = nil,
                ascentTime: String? = nil, ascent: Int? = nil, descent: Int? = nil, sacUrl: URL? = nil, parts: [[TourSample]]) {
        self.id = id; self.area = area; self.regionID = regionID; self.regionName = regionName; self.summit = summit; self.summitAltitude = summitAltitude; self.name = name
        self.difficulty = difficulty; self.ascentTime = ascentTime; self.ascent = ascent; self.descent = descent
        self.sacUrl = sacUrl; self.parts = parts
    }

    public var title: String { "\(summit): \(name)" }

    /// Alle Stichproben in Reihenfolge.
    public var samples: [TourSample] { parts.flatMap { $0 } }

    public var lengthM: Double {
        parts.reduce(0.0) { total, part in
            total + zip(part, part.dropFirst()).reduce(0.0) { $0 + hypot($1.1.e - $1.0.e, $1.1.n - $1.0.n) }
        }
    }

    public var lowestPoint: Int { samples.map(\.h).min() ?? 0 }
    public var highestPoint: Int { samples.map(\.h).max() ?? summitAltitude }
}

public struct TourCatalog: Codable, Sendable {
    public struct Meta: Codable, Sendable {
        public var source: String
        public var areas: [String]?
    }

    public var meta: Meta
    public var tours: [Tour]

    public static func load(from data: Data) throws -> TourCatalog {
        try JSONDecoder().decode(TourCatalog.self, from: data)
    }
}
