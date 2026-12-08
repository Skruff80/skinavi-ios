import AVFoundation
import CoreLocation
import Foundation
import Observation
import SkiNaviCore
import UIKit

/// Führt entlang einer Tour: echte Position über GPS oder Simulation entlang der Route.
/// Warnt per Sprachansage vor gelben und roten Abschnitten.
@MainActor
@Observable
final class NavigationController: NSObject, CLLocationManagerDelegate {
    struct Warning: Equatable {
        var verdict: Verdict
        var slope: Int
        var aspect: Aspect?
        var inCoreZone: Bool
        var limit: Int
        var distanceM: Int
    }

    private(set) var isActive = false
    private(set) var isSimulation = false
    private(set) var tour: Tour?
    private(set) var assessment: TourAssessment?
    private(set) var progress: RouteProgress?
    private(set) var current: TourSample?
    private(set) var currentVerdict: Verdict = .good
    private(set) var warning: Warning?
    private(set) var simulatedPosition: CLLocationCoordinate2D?
    var voiceEnabled = true
    var simulationSpeed = 1.0
    /// Nach dem Beenden: Angebot fürs Tourenbuch.
    var finishedTrip: FinishedTrip?
    private(set) var lastCoordinate: CLLocationCoordinate2D?
    @ObservationIgnored private var track: [TrackPoint] = []
    @ObservationIgnored private var started = Date()

    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private let speech = AVSpeechSynthesizer()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var simIndex = 0
    @ObservationIgnored private var lastWarnedIndex = -1
    @ObservationIgnored private var offRouteAnnounced = false

    func start(tour: Tour, assessment: TourAssessment, simulate: Bool) {
        stop(offerLog: false)
        track = []
        started = Date()
        self.tour = tour
        self.assessment = assessment
        isSimulation = simulate
        isActive = true
        lastWarnedIndex = -1
        say("Tour gestartet. \(tour.summit), Empfehlung: \(assessment.verdict.german).")
        if simulate {
            simIndex = 0
            timer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.stepSimulation() }
            }
        } else {
            manager.delegate = self
            manager.desiredAccuracy = kCLLocationAccuracyBest
            manager.activityType = .fitness
            manager.requestWhenInUseAuthorization()
            manager.startUpdatingLocation()
        }
    }

    func stop(offerLog: Bool = true) {
        if offerLog, isActive, let tour, let assessment, track.count > 2 {
            let trip = FinishedTrip(tour: tour, verdict: assessment.verdict, simulated: isSimulation, started: started, track: track)
            // kurz warten, bis die Tourenliste wieder eingeblendet ist
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 700_000_000)
                self.finishedTrip = trip
            }
        }
        timer?.invalidate()
        timer = nil
        manager.stopUpdatingLocation()
        speech.stopSpeaking(at: .immediate)
        isActive = false
        simulatedPosition = nil
        progress = nil
        current = nil
        warning = nil
    }

    private func stepSimulation() {
        guard let tour else { return }
        let samples = tour.samples
        simIndex += max(1, Int(simulationSpeed))
        guard simIndex < samples.count else {
            say("Ende der Route erreicht.")
            stop()
            return
        }
        let s = samples[simIndex]
        simulatedPosition = CLLocationCoordinate2D(latitude: s.lat, longitude: s.lon)
        update(latitude: s.lat, longitude: s.lon)
    }

    private func update(latitude: Double, longitude: Double) {
        guard let tour, let assessment else { return }
        guard let p = RouteProgress.locate(latitude: latitude, longitude: longitude, on: tour, hint: progress?.index) else { return }
        progress = p
        current = tour.samples[p.index]
        lastCoordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        let last = track.last
        if last == nil || hypot((last!.lat - latitude) * 111_320, (last!.lon - longitude) * 75_800) > 20 {
            track.append(TrackPoint(lat: latitude, lon: longitude, h: tour.samples[p.index].h, time: Date()))
        }
        currentVerdict = assessment.samples[safe: p.index]?.verdict ?? .good

        if p.isOffRoute {
            if !offRouteAnnounced { say("Route verlassen. Abstand \(Int(p.distanceToRouteM)) Meter.") }
            offRouteAnnounced = true
        } else {
            offRouteAnnounced = false
        }

        if let next = RouteProgress.upcomingWarning(from: p.index, in: tour, assessment: assessment) {
            let a = next.sample, d = next.distanceM
            let s = tour.samples[a.index]
            warning = Warning(verdict: a.verdict, slope: Int(a.slope.rounded()), aspect: s.aspect,
                              inCoreZone: a.inCoreZone, limit: a.limit, distanceM: Int(d))
            // Pro zusammenhängendem Abschnitt nur einmal ansagen
            if a.index > lastWarnedIndex + 1 {
                UINotificationFeedbackGenerator().notificationOccurred(a.verdict == .avoid ? .error : .warning)
                let dir = s.aspect.map { ", \($0.spokenGerman)" } ?? ""
                let distance = d < 30 ? "Jetzt" : "In \(Int(d / 10) * 10) Metern"
                if a.verdict == .avoid {
                    say("Achtung. \(distance) kritischer Hang, \(Int(a.slope.rounded())) Grad\(dir). Gemäss Bulletin meiden oder umkehren.")
                } else {
                    say("Vorsicht. \(distance) steiler Hang, \(Int(a.slope.rounded())) Grad\(dir). Einzeln gehen, Abstände einhalten.")
                }
            }
            lastWarnedIndex = a.index
        } else {
            warning = nil
        }
    }

    private func say(_ text: String) {
        guard voiceEnabled else { return }
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: "de-CH") ?? AVSpeechSynthesisVoice(language: "de-DE")
        speech.speak(u)
    }

    // MARK: CLLocationManagerDelegate

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let l = locations.last, l.horizontalAccuracy >= 0, l.horizontalAccuracy < 100 else { return }
        let lat = l.coordinate.latitude, lon = l.coordinate.longitude
        Task { @MainActor in self.update(latitude: lat, longitude: lon) }
    }
}
