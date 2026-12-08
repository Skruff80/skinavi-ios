import Foundation

/// Ampel einer Tour oder eines Abschnitts.
public enum Verdict: Int, Comparable, Sendable {
    case good = 0, caution, avoid

    public var german: String {
        switch self {
        case .good: return "Gut"
        case .caution: return "Mit Vorsicht"
        case .avoid: return "Abraten"
        }
    }

    public static func < (lhs: Verdict, rhs: Verdict) -> Bool { lhs.rawValue < rhs.rawValue }
}

public struct SampleAssessment: Sendable, Equatable {
    /// Index in `tour.samples`.
    public var index: Int
    public var verdict: Verdict
    /// Geglättete Neigung (Median aus drei Stichproben).
    public var slope: Double
    /// Neigungsgrenze, die für diesen Punkt gilt (0 = keine Touren).
    public var limit: Int
    public var inCoreZone: Bool
    public var level: DangerLevel?
    /// Für die SAC Schwierigkeit unüblich steil, vermutlich Messfehler: gelb mit Prüfhinweis statt rot.
    public var uncertain: Bool = false
    /// Stufe 1 und über der Grenze: extremes Steilgelände, gelb.
    public var extreme: Bool = false
    /// Gelb wegen Nassschnee (besonnt, ab 28°, unter der Nullgradgrenze).
    public var wet: Bool = false
    /// In den obersten 100 Höhenmetern unter dem Gipfel.
    public var nearSummit: Bool = false
}

public struct Reason: Sendable, Equatable {
    public var verdict: Verdict
    public var text: String
    /// Kurzform für Ampelkarte, Listen und Karte.
    public var short: String = ""
    /// Hinweis zur Datenlage (Bulletin oder Prognose fehlt), nicht zur Tour selbst.
    public var isData: Bool = false
    /// Lage des Abschnitts als Index in `tour.samples`, falls der Grund eine Stelle betrifft.
    public var from: Int?
    public var to: Int?
}

public struct WeatherRisk: Sendable, Equatable {
    public var verdict: Verdict
    public var reasons: [Reason]
    public var summary: String
}

public struct TourAssessment: Sendable, Equatable {
    public var verdict: Verdict
    public var samples: [SampleAssessment]
    public var reasons: [Reason]
}

/// Beurteilt eine Tour anhand von Lawinenbulletin, Wetter und Gelände.
///
/// Neigungsgrenzen in Anlehnung an die Grafische Reduktionsmethode:
/// Stufe 1: 40°, Stufe 2: 40° (Kernzone 35°), Stufe 3: 35° (30°), Stufe 4: 30° (25°), Stufe 5: keine Touren.
/// Oberer Bereich einer Stufe: Grenze 2° tiefer. Gelb ab 3° unter der Grenze.
/// Liegt das Bulletin Kernzonen fest, gilt ausserhalb davon eine Stufe tiefer.
/// Das Ergebnis ist eine Planungshilfe und ersetzt keine Beurteilung vor Ort.
public struct AssessmentEngine: Sendable {
    public var cautionMargin: Double = 3

    public init() {}

    /// Ab so viel Grad über der SAC Erwartung gilt ein Wert als unsicher.
    public static let plausibilityMargin = 5.0

    /// Grobe obere Neigung pro SAC Skitourenskala (L 30°, WS 35°, ZS 40°, S 45°, SS 50°, AS 55°, EX 60°).
    public static func sacMaxSlope(_ difficulty: String?) -> Double? {
        guard let d = difficulty else { return nil }
        for (prefix, value) in [("EX", 60.0), ("AS", 55), ("SS", 50), ("ZS", 40), ("WS", 35), ("S", 45), ("L", 30)] where d.hasPrefix(prefix) {
            return value
        }
        return nil
    }

    public static func slopeLimit(level: DangerLevel, inCoreZone: Bool, subdivision: Subdivision?) -> Int {
        if level == .veryHigh { return 0 }
        let base: Int
        switch level {
        case .low, .moderate: base = 40
        case .considerable: base = 35
        case .high: base = 30
        case .veryHigh: base = 0
        }
        var limit = base
        if inCoreZone && level >= .moderate { limit -= 5 }
        if subdivision == .plus { limit -= 2 }
        return limit
    }

    public func assess(tour: Tour, bulletin: AvalancheBulletin?, weather: WeatherConditions?, at date: Date = Date()) -> TourAssessment {
        let all = tour.samples
        let expected = Self.sacMaxSlope(tour.difficulty)
        var samples: [SampleAssessment] = []
        var reasons: [Reason] = []
        var offset = 0

        for part in tour.parts {
            let smoothed = Self.medianSmoothed(part.map(\.slope))
            for (i, s) in part.enumerated() {
                let slope = smoothed[i]
                var verdict = Verdict.good
                var limit = 40
                var inCore = false
                var level: DangerLevel?
                var ratingLevel: DangerLevel?
                var uncertain = false, extreme = false, wet = false
                if let bulletin {
                    let rating = bulletin.rating(at: s.h)
                    ratingLevel = rating.level
                    inCore = bulletin.isInCoreZone(aspect: s.aspect, elevation: s.h)
                    // Ausserhalb der Kernzone ist die Gefahr in der Regel tiefer als die Regionalstufe.
                    let effective = (!bulletin.problems.isEmpty && !inCore) ? rating.level.lowered : rating.level
                    level = effective
                    limit = Self.slopeLimit(level: effective, inCoreZone: inCore,
                                            subdivision: inCore ? rating.subdivision : nil)
                }
                if slope > Double(limit) {
                    verdict = .avoid
                    if let expected, slope > expected + Self.plausibilityMargin {
                        // Für die SAC Schwierigkeit unüblich steil: eher Messfehler der schematischen Linie
                        verdict = .caution
                        uncertain = true
                    } else if ratingLevel == .low {
                        // Stufe 1: extremes Steilgelände mit Vorsicht, keine harte Grenze
                        verdict = .caution
                        extreme = true
                    }
                } else if slope > Double(limit) - cautionMargin {
                    verdict = .caution
                }
                if let weather {
                    if weather.newSnow72hCm >= 30 && slope >= 30 { verdict = .avoid }
                    if verdict == .good, let a = s.aspect, a.isSunExposed, slope >= 28,
                       weather.maxFreezingLevelM > Double(s.h) {
                        verdict = .caution
                        wet = true
                    }
                }
                samples.append(SampleAssessment(index: offset + i, verdict: verdict, slope: slope,
                                                limit: limit, inCoreZone: inCore, level: level,
                                                uncertain: uncertain, extreme: extreme, wet: wet,
                                                nearSummit: s.h >= tour.summitAltitude - 100))
            }
            offset += part.count
        }

        // Bulletin
        if let bulletin {
            if bulletin.maxRating.level == .veryHigh {
                reasons.append(Reason(verdict: .avoid, text: "Gefahrenstufe 5 (sehr gross): auf Skitouren verzichten.", short: "Gefahrenstufe 5"))
            }
            if !bulletin.isValid(at: date) {
                reasons.append(Reason(verdict: .caution, text: "Das geladene Bulletin gilt nicht für diesen Zeitpunkt. Aktuelles Bulletin laden, das neue erscheint täglich um 17 Uhr.",
                                      short: date > bulletin.validUntil ? "Bulletin für diesen Tag fehlt noch" : "Bulletin nicht gültig", isData: true))
            }
        } else {
            reasons.append(Reason(verdict: .caution, text: "Kein Lawinenbulletin geladen. Beurteilung nur nach Gelände.", short: "Kein Lawinenbulletin", isData: true))
        }

        // Kritische Abschnitte
        reasons += stretches(samples: samples, tour: tour)

        // Wetter
        if let w = weather {
            reasons += Self.weatherReasons(tour: tour, slopes: samples.map(\.slope), weather: w)
        } else {
            reasons.append(Reason(verdict: .caution, text: "Keine Wetterprognose geladen.", short: "Keine Wetterprognose", isData: true))
        }

        let worst = max(samples.map(\.verdict).max() ?? .good, reasons.map(\.verdict).max() ?? .good)
        if reasons.isEmpty {
            reasons.append(Reason(verdict: .good, text: "Alle Abschnitte liegen unter der Neigungsgrenze, das Wetter ist unkritisch. Trotzdem vor Ort beurteilen.", short: "Keine kritischen Stellen"))
        }
        return TourAssessment(verdict: worst, samples: samples, reasons: reasons.sorted { $0.verdict > $1.verdict })
    }

    /// Fasst zusammenhängende gelbe und rote Stichproben zu Abschnitten zusammen (höchstens drei, kritischste zuerst).
    func stretches(samples: [SampleAssessment], tour: Tour) -> [Reason] {
        let all = tour.samples
        var groups: [[SampleAssessment]] = []
        var current: [SampleAssessment] = []
        for s in samples {
            if s.verdict != .good, let last = current.last, last.index + 1 == s.index {
                current.append(s)
            } else {
                if !current.isEmpty { groups.append(current) }
                current = s.verdict != .good ? [s] : []
            }
        }
        if !current.isEmpty { groups.append(current) }

        return groups
            .sorted { ($0.map(\.verdict).max()!, $0.map(\.slope).max()!) > ($1.map(\.verdict).max()!, $1.map(\.slope).max()!) }
            .prefix(3)
            .map { g in
                let steepest = g.max { $0.slope < $1.slope }!
                let heights = g.map { all[$0.index].h }
                let verdict = g.map(\.verdict).max()!
                let aspect = all[steepest.index].aspect?.shortGerman ?? ""
                let range = heights.min() == heights.max() ? "auf \(heights[0]) m" : "\(heights.min()!) bis \(heights.max()!) m"
                let core = steepest.inCoreZone ? ", Kernzone" : ""
                let summit = g.contains { $0.nearSummit } ? " Gipfelaufschwung, eventuell Skidepot." : ""
                let deg = Int(steepest.slope.rounded())
                let from = g.first!.index, to = g.last!.index
                let whereText = heights.min() == heights.max() ? "\(heights[0]) m" : "\(heights.min()!) bis \(heights.max()!) m"
                if verdict == .caution && g.contains(where: { $0.uncertain }) {
                    return Reason(verdict: verdict, text: "Unsichere Stelle \(range): berechnet bis \(deg)° \(aspect), für \(tour.difficulty ?? "diese Schwierigkeit") unüblich steil. Stelle auf der Karte prüfen.\(summit)",
                                  short: "Unsichere Neigung \(deg)° auf \(whereText) prüfen", from: from, to: to)
                }
                if verdict == .caution && g.allSatisfy({ $0.wet }) {
                    return Reason(verdict: verdict, text: "Nassschnee möglich \(range): \(deg)° \(aspect), besonnt und unter der Nullgradgrenze. Früh begehen.",
                                  short: "Nassschnee \(deg)° \(aspect) auf \(whereText)", from: from, to: to)
                }
                if verdict == .caution && g.contains(where: { $0.extreme }) {
                    return Reason(verdict: verdict, text: "Extremes Steilgelände \(range): bis \(deg)° \(aspect). Bei Stufe 1 einzeln begehen, Absturzgefahr beachten.\(summit)",
                                  short: "Extremes Steilgelände \(deg)° \(aspect) auf \(whereText)", from: from, to: to)
                }
                let what = verdict == .avoid ? "Kritischer Abschnitt" : "Heikler Abschnitt"
                let limitText = steepest.limit == 0 ? "keine Touren" : "Grenze \(steepest.limit)°"
                return Reason(verdict: verdict, text: "\(what) \(range): bis \(deg)° \(aspect)\(core), \(limitText).\(summit)",
                              short: "\(verdict == .avoid ? "Kritischer Hang" : "Steiler Hang nahe der Grenze") \(deg)° \(aspect) auf \(whereText)\(core)",
                              from: from, to: to)
            }
    }

    /// Neigung jeder Stichprobe, über drei Nachbarn geglättet, in Reihenfolge von `tour.samples`.
    public static func smoothedSlopes(_ tour: Tour) -> [Double] {
        tour.parts.flatMap { medianSmoothed($0.map(\.slope)) }
    }

    /// Windrichtung in Grad (woher) als Himmelsrichtung.
    public static func compass(_ deg: Double) -> Aspect {
        let norm = (deg.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        return Aspect.allCases[Int((norm / 45).rounded()) % 8]
    }

    /// Hänge, in die Wind aus `deg` Schnee verfrachtet: Gegenrichtung und ihre Nachbarn (Lee).
    public static func leeAspects(_ deg: Double) -> Set<Aspect> {
        let all = Aspect.allCases
        let i = all.firstIndex(of: compass(deg)) ?? 0
        return [all[(i + 3) % 8], all[(i + 4) % 8], all[(i + 5) % 8]]
    }

    /// Wetterbedingte Gründe für eine Tour. Gleiche Regeln wie `weatherReasons` in web/js/core.js.
    public static func weatherReasons(tour: Tour, slopes: [Double], weather w: WeatherConditions) -> [Reason] {
        let all = tour.samples
        var reasons: [Reason] = []
        let high = tour.highestPoint >= 2000
        if w.maxGustKmh >= 70 {
            reasons.append(Reason(verdict: high ? .avoid : .caution,
                                  text: "Sturmböen bis \(Int(w.maxGustKmh)) km/h: Grat und Gipfel gefährlich, Triebschnee wird laufend aufgebaut.",
                                  short: "Sturmböen bis \(Int(w.maxGustKmh)) km/h"))
        } else if w.maxGustKmh >= 45 {
            reasons.append(Reason(verdict: .caution, text: "Starke Böen bis \(Int(w.maxGustKmh)) km/h am Grat.", short: "Starke Böen bis \(Int(w.maxGustKmh)) km/h"))
        }
        if w.newSnow72hCm >= 50 {
            reasons.append(Reason(verdict: .avoid, text: "\(Int(w.newSnow72hCm)) cm Neuschnee in 72 h: Hänge über 30° meiden.", short: "\(Int(w.newSnow72hCm)) cm Neuschnee"))
        } else if w.newSnow72hCm >= 20 {
            reasons.append(Reason(verdict: .caution, text: "\(Int(w.newSnow72hCm)) cm Neuschnee in 72 h: frische Triebschneeansammlungen beachten.", short: "\(Int(w.newSnow72hCm)) cm Neuschnee"))
        }
        // Triebschnee: Wind mit lockerem Schnee verfrachtet in Leehänge
        if let from = w.windFromDeg, w.maxGustKmh >= 40, w.newSnow72hCm >= 5 {
            let lee = leeAspects(from)
            if all.indices.contains(where: { i in slopes.indices.contains(i) && slopes[i] >= 30 && all[i].aspect.map { lee.contains($0) } == true }) {
                let names = Aspect.allCases.filter { lee.contains($0) }.map(\.shortGerman).joined(separator: ", ")
                reasons.append(Reason(verdict: .caution,
                                      text: "Wind aus \(compass(from).shortGerman) mit Böen bis \(Int(w.maxGustKmh)) km/h verfrachtet Neuschnee in \(names) Hänge. Die Tour hat steile Hänge in diesen Expositionen.",
                                      short: "Triebschnee in \(names) Hängen"))
            }
        }
        let maxSlope = slopes.max() ?? 0
        if w.minVisibilityM < 500 {
            reasons.append(Reason(verdict: (maxSlope > 30 || high) ? .avoid : .caution,
                                  text: "Sicht unter 500 m: Gelände und Hänge kaum beurteilbar.", short: "Sicht unter 500 m"))
        } else if w.minVisibilityM < 2000 {
            reasons.append(Reason(verdict: .caution, text: "Eingeschränkte Sicht (\(Int(w.minVisibilityM)) m).", short: "Eingeschränkte Sicht"))
        }
        if w.maxFreezingLevelM > Double(tour.highestPoint),
           all.indices.contains(where: { i in slopes.indices.contains(i) && slopes[i] >= 28 && (all[i].aspect?.isSunExposed ?? false) }) {
            reasons.append(Reason(verdict: .caution,
                                  text: "Nullgradgrenze \(Int(w.maxFreezingLevelM)) m über dem Gipfel: früh starten, besonnte Hänge vor Mittag abfahren.",
                                  short: "Nassschnee, Nullgradgrenze über dem Gipfel"))
        }
        return reasons
    }

    /// Einschätzung, ob das Wetter eines Tages ein Risiko für diese Tour bedeutet (Wetterkacheln).
    public static func weatherRisk(tour: Tour, weather: WeatherConditions?) -> WeatherRisk? {
        guard let weather else { return nil }
        let slopes = smoothedSlopes(tour)
        let all = tour.samples
        var reasons = weatherReasons(tour: tour, slopes: slopes, weather: weather)
        let wet = all.indices.contains { i in
            slopes[i] >= 28 && (all[i].aspect?.isSunExposed ?? false) && weather.maxFreezingLevelM > Double(all[i].h)
        }
        if wet && weather.maxFreezingLevelM <= Double(tour.highestPoint) {
            reasons.append(Reason(verdict: .caution, text: "Nassschnee: besonnte Hänge ab 28° liegen zeitweise unter der Nullgradgrenze. Früh begehen.", short: "Nassschnee an besonnten Hängen"))
        }
        reasons.sort { $0.verdict > $1.verdict }
        let verdict = reasons.map(\.verdict).max() ?? .good
        return WeatherRisk(verdict: verdict, reasons: reasons, summary: reasons.first?.text ?? "Wetter unkritisch für diese Tour.")
    }

    /// Hauptgrund in wenigen Worten: Gründe der Tour selbst vor Hinweisen zur Datenlage.
    public static func mainReason(_ a: TourAssessment) -> String {
        let top = a.reasons.filter { $0.verdict == a.verdict }
        return (top.first { !$0.isData } ?? top.first ?? a.reasons.first)?.short ?? ""
    }

    /// Median über drei Nachbarn, glättet einzelne Ausreisser im Höhenmodell (Felsstufen neben der Spur).
    static func medianSmoothed(_ v: [Double]) -> [Double] {
        guard v.count >= 3 else { return v }
        return v.indices.map { i in
            guard i > 0 && i < v.count - 1 else { return v[i] }
            let w = [v[i - 1], v[i], v[i + 1]].sorted()
            return w[1]
        }
    }
}
