import Foundation

/// Exposition eines Hanges (Richtung, in die der Hang abfällt). Rohwerte entsprechen den CAAML Codes des SLF.
public enum Aspect: String, Codable, CaseIterable, Sendable, Hashable {
    case n = "N", ne = "NE", e = "E", se = "SE", s = "S", sw = "SW", w = "W", nw = "NW"

    /// Deutsche Kurzform (N, NO, O, SO, S, SW, W, NW).
    public var shortGerman: String {
        switch self {
        case .n: return "N"
        case .ne: return "NO"
        case .e: return "O"
        case .se: return "SO"
        case .s: return "S"
        case .sw: return "SW"
        case .w: return "W"
        case .nw: return "NW"
        }
    }

    /// Ausgeschrieben für Sprachansagen.
    public var spokenGerman: String {
        switch self {
        case .n: return "Nord"
        case .ne: return "Nordost"
        case .e: return "Ost"
        case .se: return "Südost"
        case .s: return "Süd"
        case .sw: return "Südwest"
        case .w: return "West"
        case .nw: return "Nordwest"
        }
    }

    /// Hänge, die tagsüber stark besonnt werden (relevant für Nassschnee).
    public var isSunExposed: Bool {
        switch self {
        case .e, .se, .s, .sw, .w: return true
        default: return false
        }
    }
}
