import Foundation

/// Liest das Lawinenbulletin des SLF im CAAML v6 JSON Format
/// (https://aws.slf.ch/api/bulletin/caaml/de/json). Daten: SLF, Lizenz CC BY 4.0.
public enum CAAMLParser {
    public static let bulletinURL = URL(string: "https://aws.slf.ch/api/bulletin/caaml/de/json")!

    public enum ParseError: Error, Equatable {
        case invalidDate(String)
        case missingDangerRating(bulletinID: String)
    }

    /// Ein Eintrag pro Warnregion.
    public static func parse(_ data: Data) throws -> [AvalancheBulletin] {
        let doc = try JSONDecoder().decode(Document.self, from: data)
        var result: [AvalancheBulletin] = []
        for b in doc.bulletins {
            let from = try date(b.validTime.startTime)
            let until = try date(b.validTime.endTime)
            let ratings = b.dangerRatings.compactMap { r -> DangerRating? in
                guard let level = DangerLevel(caaml: r.mainValue) else { return nil }
                return DangerRating(
                    level: level,
                    subdivision: r.customData?.CH?.subdivision.flatMap(Subdivision.init(rawValue:)),
                    lowerBound: r.elevation?.lowerBound.flatMap(Int.init),
                    upperBound: r.elevation?.upperBound.flatMap(Int.init)
                )
            }
            guard !ratings.isEmpty else { throw ParseError.missingDangerRating(bulletinID: b.bulletinID) }
            let problems = (b.avalancheProblems ?? []).map { p in
                AvalancheProblem(
                    type: AvalancheProblemType(rawValue: p.problemType) ?? .unknown,
                    aspects: Set((p.aspects ?? []).compactMap(Aspect.init(rawValue:))),
                    lowerBound: p.elevation?.lowerBound.flatMap(Int.init),
                    upperBound: p.elevation?.upperBound.flatMap(Int.init),
                    comment: p.comment
                )
            }
            for region in b.regions {
                result.append(AvalancheBulletin(
                    regionID: region.regionID, regionName: region.name,
                    validFrom: from, validUntil: until, ratings: ratings, problems: problems
                ))
            }
        }
        return result
    }

    public static func bulletin(for regionID: String, in data: Data) throws -> AvalancheBulletin? {
        try parse(data).first { $0.regionID == regionID }
    }

    static func date(_ s: String) throws -> Date {
        let f = ISO8601DateFormatter()
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        throw ParseError.invalidDate(s)
    }

    // MARK: CAAML Struktur (nur benötigte Felder)

    struct Document: Decodable { let bulletins: [Bulletin] }

    struct Bulletin: Decodable {
        let bulletinID: String
        let validTime: ValidTime
        let regions: [Region]
        let dangerRatings: [Rating]
        let avalancheProblems: [Problem]?
    }

    struct ValidTime: Decodable { let startTime: String; let endTime: String }
    struct Region: Decodable { let regionID: String; let name: String }
    struct Elevation: Decodable { let lowerBound: String?; let upperBound: String? }

    struct Rating: Decodable {
        let mainValue: String
        let elevation: Elevation?
        let customData: RatingCustom?
    }

    struct RatingCustom: Decodable {
        // swiftlint:disable:next identifier_name
        let CH: CHRating?
    }

    struct CHRating: Decodable { let subdivision: String? }

    struct Problem: Decodable {
        let problemType: String
        let elevation: Elevation?
        let aspects: [String]?
        let comment: String?
    }
}
