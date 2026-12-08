import Foundation

/// Position eines Nutzers relativ zu einer Tour, Grundlage für die Navigation.
public struct RouteProgress: Sendable, Equatable {
    /// Index der nächstgelegenen Stichprobe.
    public var index: Int
    /// Abstand zur Route in Metern.
    public var distanceToRouteM: Double
    /// Zurückgelegte Distanz entlang der Route bis zur nächsten Stichprobe.
    public var distanceAlongM: Double

    /// Ab diesem Abstand gilt die Route als verlassen.
    public static let offRouteThresholdM: Double = 80

    public var isOffRoute: Bool { distanceToRouteM > Self.offRouteThresholdM }

    /// Sucht die nächste Stichprobe. Bei `hint` wird zuerst in der Umgebung des letzten Index gesucht.
    public static func locate(latitude: Double, longitude: Double, on tour: Tour, hint: Int? = nil) -> RouteProgress? {
        let samples = tour.samples
        guard !samples.isEmpty else { return nil }
        let cumulative = cumulativeDistances(samples)
        func dist(_ s: TourSample) -> Double {
            let dLat = (s.lat - latitude) * 111_320
            let dLon = (s.lon - longitude) * 111_320 * cos(latitude * .pi / 180)
            return hypot(dLat, dLon)
        }
        var range = samples.indices
        if let hint, samples.indices.contains(hint) {
            range = max(0, hint - 10)..<min(samples.count, hint + 30)
        }
        var best = range.lowerBound
        for i in range where dist(samples[i]) < dist(samples[best]) { best = i }
        if hint != nil && dist(samples[best]) > offRouteThresholdM {
            return locate(latitude: latitude, longitude: longitude, on: tour, hint: nil)
        }
        return RouteProgress(index: best, distanceToRouteM: dist(samples[best]), distanceAlongM: cumulative[best])
    }

    /// Nächster gelber oder roter Punkt innerhalb von `lookaheadM` Metern vor dem aktuellen Index.
    public static func upcomingWarning(from index: Int, in tour: Tour, assessment: TourAssessment,
                                       lookaheadM: Double = 150) -> (sample: SampleAssessment, distanceM: Double)? {
        let samples = tour.samples
        let cumulative = cumulativeDistances(samples)
        guard samples.indices.contains(index) else { return nil }
        for a in assessment.samples where a.index >= index && a.verdict != .good {
            let d = cumulative[a.index] - cumulative[index]
            if d > lookaheadM { break }
            return (a, d)
        }
        return nil
    }

    public static func cumulativeDistances(_ s: [TourSample]) -> [Double] {
        var out = [0.0]
        out.reserveCapacity(s.count)
        for i in s.indices.dropFirst() {
            let step = hypot(s[i].e - s[i - 1].e, s[i].n - s[i - 1].n)
            // Sprünge zwischen Linienteilen nicht als Wegstrecke zählen.
            out.append(out[i - 1] + (step > 200 ? 0 : step))
        }
        return out
    }
}
