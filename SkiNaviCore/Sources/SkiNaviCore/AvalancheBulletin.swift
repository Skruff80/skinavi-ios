import Foundation

/// Gefahrenstufe gemäss europäischer Lawinengefahrenskala.
public enum DangerLevel: Int, Codable, Comparable, CaseIterable, Sendable {
    case low = 1, moderate, considerable, high, veryHigh

    public init?(caaml: String) {
        switch caaml {
        case "low": self = .low
        case "moderate": self = .moderate
        case "considerable": self = .considerable
        case "high": self = .high
        case "very_high": self = .veryHigh
        default: return nil
        }
    }

    public var german: String {
        switch self {
        case .low: return "gering"
        case .moderate: return "mässig"
        case .considerable: return "erheblich"
        case .high: return "gross"
        case .veryHigh: return "sehr gross"
        }
    }

    /// Eine Stufe tiefer, mindestens «gering».
    public var lowered: DangerLevel { DangerLevel(rawValue: max(1, rawValue - 1)) ?? .low }

    public static func < (lhs: DangerLevel, rhs: DangerLevel) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Schweizer Unterstufe innerhalb einer Gefahrenstufe.
public enum Subdivision: String, Codable, Sendable {
    case minus, neutral, plus

    public var german: String {
        switch self {
        case .minus: return "unterer Bereich"
        case .neutral: return "mittlerer Bereich"
        case .plus: return "oberer Bereich"
        }
    }
}

public enum AvalancheProblemType: String, Codable, Sendable {
    case newSnow = "new_snow"
    case windSlab = "wind_slab"
    case persistentWeakLayers = "persistent_weak_layers"
    case wetSnow = "wet_snow"
    case glidingSnow = "gliding_snow"
    case favourableSituation = "favourable_situation"
    case noDistinctProblem = "no_distinct_avalanche_problem"
    case unknown

    public var german: String {
        switch self {
        case .newSnow: return "Neuschnee"
        case .windSlab: return "Triebschnee"
        case .persistentWeakLayers: return "Altschnee"
        case .wetSnow: return "Nassschnee"
        case .glidingSnow: return "Gleitschnee"
        case .favourableSituation: return "Günstige Situation"
        case .noDistinctProblem: return "Kein ausgeprägtes Lawinenproblem"
        case .unknown: return "Unbekannt"
        }
    }
}

public struct AvalancheProblem: Sendable, Equatable {
    public var type: AvalancheProblemType
    public var aspects: Set<Aspect>
    /// Untere Höhengrenze in Metern (nil = ohne Grenze oder «Waldgrenze»).
    public var lowerBound: Int?
    public var upperBound: Int?
    public var comment: String?

    public init(type: AvalancheProblemType, aspects: Set<Aspect>, lowerBound: Int? = nil, upperBound: Int? = nil, comment: String? = nil) {
        self.type = type
        self.aspects = aspects
        self.lowerBound = lowerBound
        self.upperBound = upperBound
        self.comment = comment
    }

    /// Liegt ein Hang mit dieser Exposition und Höhe in der Kernzone dieses Problems?
    public func covers(aspect: Aspect?, elevation: Int) -> Bool {
        guard let aspect, aspects.contains(aspect) else { return false }
        if let lowerBound, elevation < lowerBound { return false }
        if let upperBound, elevation > upperBound { return false }
        return true
    }
}

/// Gefahrenstufe, eventuell auf ein Höhenband beschränkt (z.B. «mässig über 2000 m»).
public struct DangerRating: Sendable, Equatable {
    public var level: DangerLevel
    public var subdivision: Subdivision?
    public var lowerBound: Int?
    public var upperBound: Int?

    public init(level: DangerLevel, subdivision: Subdivision? = nil, lowerBound: Int? = nil, upperBound: Int? = nil) {
        self.level = level
        self.subdivision = subdivision
        self.lowerBound = lowerBound
        self.upperBound = upperBound
    }

    func applies(to elevation: Int) -> Bool {
        if let lowerBound, elevation < lowerBound { return false }
        if let upperBound, elevation > upperBound { return false }
        return true
    }
}

/// Lawinenbulletin für eine Warnregion des SLF.
public struct AvalancheBulletin: Sendable, Equatable {
    public var regionID: String
    public var regionName: String
    public var validFrom: Date
    public var validUntil: Date
    public var ratings: [DangerRating]
    public var problems: [AvalancheProblem]

    public init(regionID: String, regionName: String, validFrom: Date, validUntil: Date, ratings: [DangerRating], problems: [AvalancheProblem]) {
        self.regionID = regionID
        self.regionName = regionName
        self.validFrom = validFrom
        self.validUntil = validUntil
        self.ratings = ratings
        self.problems = problems
    }

    /// Höchste Gefahrenstufe des Bulletins (für die Anzeige).
    public var maxRating: DangerRating {
        ratings.max { $0.level < $1.level } ?? DangerRating(level: .low)
    }

    /// Gefahrenstufe für eine bestimmte Höhe.
    public func rating(at elevation: Int) -> DangerRating {
        let matching = ratings.filter { $0.applies(to: elevation) }
        return matching.max { $0.level < $1.level } ?? maxRating
    }

    /// Alle kritischen Expositionen über alle Probleme.
    public var coreAspects: Set<Aspect> {
        problems.reduce(into: Set<Aspect>()) { $0.formUnion($1.aspects) }
    }

    /// Tiefste untere Höhengrenze der Kernzone.
    public var coreLowerBound: Int? {
        problems.compactMap(\.lowerBound).min()
    }

    public func isInCoreZone(aspect: Aspect?, elevation: Int) -> Bool {
        problems.contains { $0.covers(aspect: aspect, elevation: elevation) }
    }

    public func isValid(at date: Date) -> Bool {
        date >= validFrom && date <= validUntil
    }
}
