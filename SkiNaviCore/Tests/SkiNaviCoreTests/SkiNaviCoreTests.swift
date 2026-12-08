import XCTest
@testable import SkiNaviCore

final class CAAMLParserTests: XCTestCase {
    func testParsesStoosBulletin() throws {
        let data = try Fixtures.data("bulletin-stoos.json")
        let b = try XCTUnwrap(CAAMLParser.bulletin(for: "CH-2133", in: data))
        XCTAssertEqual(b.regionName, "Stoos")
        XCTAssertEqual(b.maxRating.level, .low)
        XCTAssertEqual(b.problems.first?.type, .noDistinctProblem)
        XCTAssertEqual(b.coreAspects, [.n, .ne, .e, .w, .nw])
        XCTAssertEqual(b.coreLowerBound, 1600)
        XCTAssertTrue(b.isInCoreZone(aspect: .ne, elevation: 1900))
        XCTAssertFalse(b.isInCoreZone(aspect: .s, elevation: 1900))
        XCTAssertFalse(b.isInCoreZone(aspect: .n, elevation: 1500))
    }

    func testSubdivisionAndElevationBands() throws {
        let json = """
        {"bulletins":[{"bulletinID":"x","validTime":{"startTime":"2026-12-07T16:00:00Z","endTime":"2026-12-08T16:00:00Z"},
        "regions":[{"regionID":"CH-9999","name":"Test"}],
        "dangerRatings":[{"mainValue":"considerable","elevation":{"lowerBound":"2000"},"customData":{"CH":{"subdivision":"plus"}}},
                         {"mainValue":"moderate","elevation":{"upperBound":"2000"}}],
        "avalancheProblems":[{"problemType":"wind_slab","aspects":["N","NE"],"elevation":{"lowerBound":"treeline"}}]}]}
        """
        let b = try XCTUnwrap(CAAMLParser.parse(Data(json.utf8)).first)
        XCTAssertEqual(b.rating(at: 2400).level, .considerable)
        XCTAssertEqual(b.rating(at: 2400).subdivision, .plus)
        XCTAssertEqual(b.rating(at: 1500).level, .moderate)
        XCTAssertNil(b.problems.first?.lowerBound, "«treeline» ist keine Zahl")
    }
}

final class TourCatalogTests: XCTestCase {
    func testLoadsStoosTours() throws {
        let catalog = try TourCatalog.load(from: Fixtures.data("tours-stoos.json"))
        XCTAssertEqual(catalog.tours.count, 11)
        let huser = try XCTUnwrap(catalog.tours.first { $0.summit == "Huser Stock" })
        XCTAssertEqual(huser.difficulty, "WS")
        XCTAssertGreaterThan(huser.lengthM, 1500)
        XCTAssertTrue(catalog.tours.allSatisfy { $0.samples.allSatisfy { $0.h > 400 && $0.h < 3000 } })
    }
}

final class AssessmentEngineTests: XCTestCase {
    let engine = AssessmentEngine()
    let now = Date(timeIntervalSince1970: 1_796_731_000)

    func tour(slopes: [Double], aspect: Aspect = .ne, h: Int = 2300) -> Tour {
        let samples = slopes.enumerated().map { i, s in
            TourSample(lon: 8.6, lat: 47.0 + Double(i) * 0.0005, e: 2_691_000, n: 1_203_000 + Double(i) * 60, h: h, slope: s, aspect: aspect)
        }
        return Tour(id: "t", summit: "Test", summitAltitude: h, name: "Test", parts: [samples])
    }

    func bulletin(_ level: DangerLevel, aspects: Set<Aspect> = [.n, .ne, .e], above: Int = 2000, sub: Subdivision? = nil) -> AvalancheBulletin {
        AvalancheBulletin(regionID: "CH-1", regionName: "Test", validFrom: now.addingTimeInterval(-3600), validUntil: now.addingTimeInterval(3600),
                          ratings: [DangerRating(level: level, subdivision: sub)],
                          problems: [AvalancheProblem(type: .windSlab, aspects: aspects, lowerBound: above)])
    }

    let calm = WeatherConditions(maxGustKmh: 20, newSnow72hCm: 0, minVisibilityM: 20_000, maxFreezingLevelM: 1000)

    func testSlopeLimits() {
        XCTAssertEqual(AssessmentEngine.slopeLimit(level: .low, inCoreZone: true, subdivision: nil), 40)
        XCTAssertEqual(AssessmentEngine.slopeLimit(level: .moderate, inCoreZone: true, subdivision: nil), 35)
        XCTAssertEqual(AssessmentEngine.slopeLimit(level: .considerable, inCoreZone: false, subdivision: nil), 35)
        XCTAssertEqual(AssessmentEngine.slopeLimit(level: .considerable, inCoreZone: true, subdivision: .plus), 28)
        XCTAssertEqual(AssessmentEngine.slopeLimit(level: .veryHigh, inCoreZone: false, subdivision: nil), 0)
    }

    func testSteepCoreSlopeAtModerateIsAvoid() {
        let a = engine.assess(tour: tour(slopes: [25, 36, 37, 36, 25]), bulletin: bulletin(.moderate), weather: calm, at: now)
        XCTAssertEqual(a.verdict, .avoid)
        XCTAssertTrue(a.reasons.first?.text.contains("Kernzone") ?? false)
    }

    func testSameSlopeOutsideCoreZoneIsCaution() {
        // Südhang ausserhalb der Kernzone: Stufe 2 zählt als 1, Grenze 40°, 38° liegt im gelben Band (über 37°)
        let a = engine.assess(tour: tour(slopes: [25, 38, 38, 38, 25], aspect: .s), bulletin: bulletin(.moderate), weather: calm, at: now)
        XCTAssertEqual(a.verdict, .caution)
    }

    func testGentleTourIsGood() {
        let a = engine.assess(tour: tour(slopes: [15, 20, 22, 18]), bulletin: bulletin(.considerable), weather: calm, at: now)
        XCTAssertEqual(a.verdict, .good)
    }

    func testSingleOutlierIsSmoothed() {
        // Ein einzelner Felspunkt mit 60° soll die Tour nicht rot machen.
        let a = engine.assess(tour: tour(slopes: [20, 22, 60, 21, 20]), bulletin: bulletin(.moderate), weather: calm, at: now)
        XCTAssertEqual(a.verdict, .good)
    }

    func testStormMakesHighTourAvoid() {
        let storm = WeatherConditions(maxGustKmh: 90, newSnow72hCm: 0, minVisibilityM: 20_000, maxFreezingLevelM: 1000)
        let a = engine.assess(tour: tour(slopes: [15, 20]), bulletin: bulletin(.low), weather: storm, at: now)
        XCTAssertEqual(a.verdict, .avoid)
    }

    func testWarmSunnySlopeIsCaution() {
        let warm = WeatherConditions(maxGustKmh: 10, newSnow72hCm: 0, minVisibilityM: 30_000, maxFreezingLevelM: 3200)
        let a = engine.assess(tour: tour(slopes: [30, 31, 30], aspect: .s), bulletin: bulletin(.low), weather: warm, at: now)
        XCTAssertEqual(a.verdict, .caution)
        XCTAssertTrue(a.reasons.contains { $0.text.contains("Nullgradgrenze") })
        XCTAssertTrue(a.reasons.contains { $0.text.hasPrefix("Nassschnee möglich") })
    }

    func testExpiredBulletinWarns() {
        let a = engine.assess(tour: tour(slopes: [15]), bulletin: bulletin(.low), weather: calm, at: now.addingTimeInterval(86_400))
        XCTAssertEqual(a.verdict, .caution)
    }

    func testStoosToursAgainstRealBulletin() throws {
        let catalog = try TourCatalog.load(from: Fixtures.data("tours-stoos.json"))
        let b = try XCTUnwrap(CAAMLParser.bulletin(for: "CH-2133", in: Fixtures.data("bulletin-stoos.json")))
        let at = b.validFrom.addingTimeInterval(3600)
        let huser = try XCTUnwrap(catalog.tours.first { $0.summit == "Huser Stock" })
        XCTAssertEqual(engine.assess(tour: huser, bulletin: b, weather: calm, at: at).verdict, .good)
        for t in catalog.tours {
            let a = engine.assess(tour: t, bulletin: b, weather: calm, at: at)
            XCTAssertEqual(a.samples.count, t.samples.count)
        }
    }
}

final class OpenMeteoTests: XCTestCase {
    func testCondensesTourWindow() throws {
        let json = """
        {"timezone":"Europe/Zurich","hourly":{"time":["2026-12-07T06:00","2026-12-07T18:00","2026-12-08T07:00","2026-12-08T10:00","2026-12-08T13:00","2026-12-08T20:00"],
        "wind_gusts_10m":[10,80,30,55,40,99],"snowfall":[5,7,0,1,0,20],"visibility":[24000,1000,20000,800,15000,100],
        "freezing_level_height":[1500,1400,1800,2100,2600,900]}}
        """
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        f.timeZone = TimeZone(identifier: "Europe/Zurich")
        let window = DateInterval(start: f.date(from: "2026-12-08 07:00")!, end: f.date(from: "2026-12-08 14:00")!)
        let w = try OpenMeteo.conditions(from: Data(json.utf8), tourWindow: window)
        XCTAssertEqual(w.maxGustKmh, 55)
        XCTAssertEqual(w.newSnow72hCm, 12)
        XCTAssertEqual(w.minVisibilityM, 800)
        XCTAssertEqual(w.maxFreezingLevelM, 2600)
    }
}

final class RouteProgressTests: XCTestCase {
    func testLocatesNearestSampleAndWarning() throws {
        let catalog = try TourCatalog.load(from: Fixtures.data("tours-stoos.json"))
        let t = catalog.tours[0]
        let s = t.samples[10]
        let p = try XCTUnwrap(RouteProgress.locate(latitude: s.lat, longitude: s.lon, on: t))
        XCTAssertEqual(p.index, 10)
        XCTAssertFalse(p.isOffRoute)
        let far = try XCTUnwrap(RouteProgress.locate(latitude: s.lat, longitude: s.lon + 0.2, on: t))
        XCTAssertTrue(far.isOffRoute)
    }
}

enum Fixtures {
    static func data(_ name: String) throws -> Data {
        let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }
}

final class StartAdviceTests: XCTestCase {
    func testLatestStartBeforeWetSnow() throws {
        let samples = [1500, 1650, 1800, 1900].enumerated().map { i, h in
            TourSample(lon: 8.6, lat: 47 + Double(i) * 0.0005, e: 0, n: Double(i) * 60, h: h, slope: h == 1800 ? 31 : 20, aspect: .s)
        }
        let tour = Tour(id: "s", summit: "S", summitAltitude: 1900, name: "S", ascentTime: "02:00 h", parts: [samples])
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let hours = (0..<7).map { i in
            HourValue(date: cal.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: 5 + i))!, value: 1400 + Double(i) * 100)
        }
        let w = WeatherConditions(maxGustKmh: 10, newSnow72hCm: 0, minVisibilityM: 20_000, maxFreezingLevelM: 2000, freezingHours: hours)
        let a = try XCTUnwrap(StartAdvisor.advice(tour: tour, weather: w))
        XCTAssertEqual(a.height, 1800)
        XCTAssertEqual(a.deadline, cal.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: 9)))
        XCTAssertTrue(a.text.contains("Start spätestens 07:30"), a.text)
        XCTAssertEqual(a.verdict, .good)

        let warm = WeatherConditions(maxGustKmh: 10, newSnow72hCm: 0, minVisibilityM: 20_000, maxFreezingLevelM: 3000,
                                     freezingHours: hours.map { HourValue(date: $0.date, value: 2500) })
        let early = try XCTUnwrap(StartAdvisor.advice(tour: tour, weather: warm))
        XCTAssertEqual(early.verdict, .caution)
        XCTAssertNil(early.latestStart)

        var shady = tour
        shady.parts = [samples.map { var s = $0; s.aspect = .n; return s }]
        XCTAssertNil(StartAdvisor.advice(tour: shady, weather: w))
    }
}

final class PlanningTests: XCTestCase {
    let zurich = TimeZone(identifier: "Europe/Zurich")!

    func date(_ d: Int, _ h: Int) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zurich
        return cal.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h))!
    }

    func testTourWindowTodayTomorrow() {
        XCTAssertEqual(TourWindow.make(dayOffset: nil, now: date(8, 9)).interval.start, date(8, 7))
        XCTAssertEqual(TourWindow.make(dayOffset: nil, now: date(8, 15)).dayOffset, 1)
        XCTAssertEqual(TourWindow.make(dayOffset: 1, now: date(8, 9)).interval.end, date(9, 14))
        XCTAssertTrue(TourWindow.isPreview(dayOffset: 1, now: date(8, 9)))
        XCTAssertFalse(TourWindow.isPreview(dayOffset: 1, now: date(8, 18)))
    }

    func testLV95MatchesTourData() throws {
        let catalog = try TourCatalog.load(from: Fixtures.data("tours-stoos.json"))
        let s = catalog.tours[0].parts[0][5]
        let c = SwissCoordinates.lv95(latitude: s.lat, longitude: s.lon)
        XCTAssertLessThan(abs(Double(c.e) - s.e), 3)
        XCTAssertLessThan(abs(Double(c.n) - s.n), 3)
    }

    func testTilesForArea() {
        let t = TileMath.tiles(west: 8.6, east: 8.7, south: 46.95, north: 47.05, zMin: 12, zMax: 13)
        XCTAssertGreaterThan(t.count, 4)
        XCTAssertLessThan(t.count, 40)
        XCTAssertTrue(t.allSatisfy { $0.z == 12 || $0.z == 13 })
    }

    func testGPXAndTrackLength() {
        let pts = (0..<3).map { TrackPoint(lat: 47 + Double($0) * 0.001, lon: 8.6, h: 1500 + $0 * 10, time: date(8, 9 + $0)) }
        let gpx = GPX.document(name: "Huser & Stock", points: pts)
        XCTAssertTrue(gpx.contains("Huser &amp; Stock"))
        XCTAssertEqual(gpx.components(separatedBy: "<trkpt").count - 1, 3)
        let entry = LogEntry(tourID: "t", summit: "S", name: "N", simulated: false, date: date(8, 9), minutes: 60,
                             track: pts, observations: [], note: "", verdict: 0)
        XCTAssertEqual(entry.lengthM, 222.6, accuracy: 1)
    }
}

final class PlausibilityTests: XCTestCase {
    let engine = AssessmentEngine()
    let now = Date(timeIntervalSince1970: 1_796_731_000)
    let calm = WeatherConditions(maxGustKmh: 20, newSnow72hCm: 0, minVisibilityM: 20_000, maxFreezingLevelM: 1000)

    func tour(_ slopes: [Double], difficulty: String) -> Tour {
        let samples = slopes.enumerated().map { i, s in
            TourSample(lon: 8.6, lat: 47 + Double(i) * 0.0005, e: 2_691_000, n: 1_203_000 + Double(i) * 60, h: 2300, slope: s, aspect: .n)
        }
        return Tour(id: "t", summit: "T", summitAltitude: 2600, name: "T", difficulty: difficulty, parts: [samples])
    }

    func bulletin(_ level: DangerLevel) -> AvalancheBulletin {
        AvalancheBulletin(regionID: "X", regionName: "X", validFrom: now.addingTimeInterval(-3600), validUntil: now.addingTimeInterval(3600),
                          ratings: [DangerRating(level: level)],
                          problems: [AvalancheProblem(type: .windSlab, aspects: [.n, .ne, .e], lowerBound: 2000)])
    }

    func testSacMaxSlope() {
        XCTAssertEqual(AssessmentEngine.sacMaxSlope("WS-"), 35)
        XCTAssertEqual(AssessmentEngine.sacMaxSlope("ZS+"), 40)
        XCTAssertEqual(AssessmentEngine.sacMaxSlope("S-"), 45)
        XCTAssertEqual(AssessmentEngine.sacMaxSlope("SS"), 50)
        XCTAssertNil(AssessmentEngine.sacMaxSlope(nil))
    }

    func testLevelOneExtremeTerrainIsCaution() {
        let a = engine.assess(tour: tour([20, 45, 46, 45, 20], difficulty: "S"), bulletin: bulletin(.low), weather: calm, at: now)
        XCTAssertEqual(a.verdict, .caution)
        XCTAssertTrue(a.reasons.contains { $0.text.hasPrefix("Extremes Steilgelände") })
    }

    func testImplausibleSlopeIsCautionWithHint() {
        let a = engine.assess(tour: tour([20, 51, 51, 51, 20], difficulty: "WS-"), bulletin: bulletin(.moderate), weather: calm, at: now)
        XCTAssertEqual(a.verdict, .caution)
        XCTAssertTrue(a.reasons.contains { $0.text.contains("unüblich steil") })
    }

    func testPlausibleSteepAtModerateStaysAvoid() {
        let a = engine.assess(tour: tour([20, 38, 38, 38, 20], difficulty: "ZS"), bulletin: bulletin(.moderate), weather: calm, at: now)
        XCTAssertEqual(a.verdict, .avoid)
    }
}

final class RefreshPolicyTests: XCTestCase {
    let zurich = TimeZone(identifier: "Europe/Zurich")!

    func at(_ d: Int, _ h: Int, _ m: Int = 0) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zurich
        return cal.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h, minute: m))!
    }

    func testNeedsRefresh() {
        XCTAssertTrue(RefreshPolicy.needsRefresh(lastLoad: nil, now: at(8, 10), timeZone: zurich))
        XCTAssertFalse(RefreshPolicy.needsRefresh(lastLoad: at(8, 10), now: at(8, 10, 20), timeZone: zurich))
        XCTAssertTrue(RefreshPolicy.needsRefresh(lastLoad: at(8, 10), now: at(8, 10, 45), timeZone: zurich))
        XCTAssertTrue(RefreshPolicy.needsRefresh(lastLoad: at(8, 16, 50), now: at(8, 17, 5), timeZone: zurich))
        XCTAssertFalse(RefreshPolicy.needsRefresh(lastLoad: at(8, 17, 2), now: at(8, 17, 20), timeZone: zurich))
        XCTAssertEqual(RefreshPolicy.latestIssue(now: at(9, 7), timeZone: zurich), at(8, 17))
        XCTAssertEqual(RefreshPolicy.latestIssue(now: at(9, 9), timeZone: zurich), at(9, 8))
    }

    func testStaleness() {
        let b = AvalancheBulletin(regionID: "X", regionName: "X", validFrom: at(8, 17), validUntil: at(9, 17), ratings: [DangerRating(level: .low)], problems: [])
        XCTAssertNil(RefreshPolicy.staleness(bulletin: b, dataTime: at(9, 10), now: at(9, 10, 10)))
        XCTAssertEqual(RefreshPolicy.staleness(bulletin: b, dataTime: at(9, 10), now: at(9, 18)), "Bulletin abgelaufen, bitte aktualisieren")
        XCTAssertEqual(RefreshPolicy.staleness(bulletin: nil, dataTime: at(9, 6), now: at(9, 10)), "Stand vor 4 Stunden, bitte aktualisieren")
    }
}

final class WeatherRiskTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_796_731_000)

    func tour(_ slopes: [Double], aspect: Aspect) -> Tour {
        let samples = slopes.enumerated().map { i, s in
            TourSample(lon: 8.6, lat: 47 + Double(i) * 0.0005, e: 2_691_000, n: 1_203_000 + Double(i) * 60, h: 2300, slope: s, aspect: aspect)
        }
        return Tour(id: "t", summit: "T", summitAltitude: 2300, name: "T", parts: [samples])
    }

    func testTemperatureAndWindDirection() throws {
        let json = """
        {"timezone":"GMT","hourly":{"time":["2026-12-08T06:00","2026-12-08T09:00","2026-12-08T12:00"],
        "wind_gusts_10m":[20,60,30],"wind_direction_10m":[200,315,90],"snowfall":[0,0,0],"visibility":[9000,9000,9000],
        "freezing_level_height":[1000,1200,1500],"temperature_2m":[-6,-3,-1]}}
        """
        let iso = ISO8601DateFormatter()
        let window = DateInterval(start: iso.date(from: "2026-12-08T06:00:00Z")!, end: iso.date(from: "2026-12-08T13:00:00Z")!)
        let w = try OpenMeteo.conditions(from: Data(json.utf8), tourWindow: window)
        XCTAssertEqual(w.minTemperatureC, -6)
        XCTAssertEqual(w.maxTemperatureC, -1)
        XCTAssertEqual(w.windFromDeg, 315)
        XCTAssertEqual(w.hours.count, 3)
        XCTAssertEqual(AssessmentEngine.compass(315), .nw)
        XCTAssertEqual(AssessmentEngine.leeAspects(315), [.e, .se, .s])
    }

    func testWindSlabOnLeeSlopes() throws {
        let windy = WeatherConditions(maxGustKmh: 50, newSnow72hCm: 10, minVisibilityM: 20_000, maxFreezingLevelM: 1000, windFromDeg: 315)
        let r = try XCTUnwrap(AssessmentEngine.weatherRisk(tour: tour([20, 34, 35, 34, 20], aspect: .se), weather: windy))
        XCTAssertEqual(r.verdict, .caution)
        XCTAssertTrue(r.reasons.contains { $0.text.hasPrefix("Wind aus NW") })
        let luv = try XCTUnwrap(AssessmentEngine.weatherRisk(tour: tour([20, 34, 35, 34, 20], aspect: .nw), weather: windy))
        XCTAssertFalse(luv.reasons.contains { $0.text.hasPrefix("Wind aus") })
        let calm = WeatherConditions(maxGustKmh: 20, newSnow72hCm: 0, minVisibilityM: 20_000, maxFreezingLevelM: 1000)
        let ok = try XCTUnwrap(AssessmentEngine.weatherRisk(tour: tour([20, 22], aspect: .n), weather: calm))
        XCTAssertEqual(ok.verdict, .good)
        XCTAssertEqual(ok.summary, "Wetter unkritisch für diese Tour.")
    }
}

final class ReasonTextTests: XCTestCase {
    func testShortReasonsAndLocation() {
        let now = Date(timeIntervalSince1970: 1_796_731_000)
        let samples = [25.0, 36, 37, 36, 25].enumerated().map { i, s in
            TourSample(lon: 8.6, lat: 47 + Double(i) * 0.0005, e: 2_691_000, n: 1_203_000 + Double(i) * 60, h: 2300, slope: s, aspect: .ne)
        }
        let tour = Tour(id: "t", summit: "T", summitAltitude: 2600, name: "T", parts: [samples])
        let b = AvalancheBulletin(regionID: "X", regionName: "X", validFrom: now.addingTimeInterval(-3600), validUntil: now.addingTimeInterval(3600),
                                  ratings: [DangerRating(level: .moderate)],
                                  problems: [AvalancheProblem(type: .windSlab, aspects: [.n, .ne, .e], lowerBound: 2000)])
        let w = WeatherConditions(maxGustKmh: 50, newSnow72hCm: 0, minVisibilityM: 20_000, maxFreezingLevelM: 1000)
        let a = AssessmentEngine().assess(tour: tour, bulletin: b, weather: w, at: now)
        XCTAssertTrue(a.reasons.allSatisfy { $0.short.count > 3 })
        XCTAssertEqual(AssessmentEngine.mainReason(a), "Kritischer Hang 36° NO auf 2300 m, Kernzone")
        let stretch = a.reasons.first { $0.from != nil }
        XCTAssertEqual(stretch?.from, 1)
        XCTAssertEqual(stretch?.to, 3)
        // abgelaufenes Bulletin verdeckt den Grund am Hang nicht
        let late = AssessmentEngine().assess(tour: tour, bulletin: b, weather: w, at: now.addingTimeInterval(86_400))
        XCTAssertTrue(AssessmentEngine.mainReason(late).hasPrefix("Kritischer Hang"))
    }
}
