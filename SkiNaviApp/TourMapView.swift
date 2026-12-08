import MapKit
import SwiftUI
import SkiNaviCore

/// Karte mit swisstopo Landeskarte Winter, Hangneigung ab 30° und den Touren.
/// Geodaten: ©swisstopo (OGD), Quellenangabe ist Pflicht.
struct TourMapView: UIViewRepresentable {
    var tours: [Tour]
    var selectedID: String?
    var assessment: TourAssessment?
    var simulatedPosition: CLLocationCoordinate2D?
    var showSlopes: Bool
    var onSelect: (String) -> Void

    static let winterMap = "https://wmts.geo.admin.ch/1.0.0/ch.swisstopo.pixelkarte-farbe-winter/default/current/3857/{z}/{x}/{y}.jpeg"
    static let slopes = "https://wmts.geo.admin.ch/1.0.0/ch.swisstopo.hangneigung-ueber_30/default/current/3857/{z}/{x}/{y}.png"

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.showsUserLocation = true
        map.pointOfInterestFilter = .excludingAll

        let base = MKTileOverlay(urlTemplate: Self.winterMap)
        base.canReplaceMapContent = true
        base.maximumZ = 18
        map.addOverlay(base, level: .aboveLabels)

        map.setRegion(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 46.975, longitude: 8.665),
                                         span: MKCoordinateSpan(latitudeDelta: 0.09, longitudeDelta: 0.09)), animated: false)
        map.addGestureRecognizer(UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped(_:))))
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let c = context.coordinator
        c.parent = self

        // Hangneigungsebene ein oder aus
        let slopeOverlay = map.overlays.first { ($0 as? MKTileOverlay)?.urlTemplate == Self.slopes }
        if showSlopes, slopeOverlay == nil {
            let o = MKTileOverlay(urlTemplate: Self.slopes)
            map.addOverlay(o, level: .aboveLabels)
        } else if !showSlopes, let slopeOverlay {
            map.removeOverlay(slopeOverlay)
        }

        // Routen neu zeichnen
        map.removeOverlays(map.overlays.filter { $0 is ColoredPolyline })
        var selectedLines: [ColoredPolyline] = []
        for tour in tours where tour.id != selectedID {
            for part in tour.parts where part.count > 1 {
                let line = ColoredPolyline(coordinates: part.map(\.coordinate), count: part.count)
                line.color = UIColor.darkGray.withAlphaComponent(0.7)
                line.width = 2.5
                line.dashed = true
                map.addOverlay(line, level: .aboveLabels)
            }
        }
        if let tour = tours.first(where: { $0.id == selectedID }) {
            let verdicts = assessment?.samples.map(\.verdict) ?? Array(repeating: .good, count: tour.samples.count)
            var offset = 0
            for part in tour.parts {
                // Abschnitte gleicher Ampelfarbe zu einer Linie zusammenfassen
                var start = 0
                while start < part.count - 1 {
                    let v = verdicts[safe: offset + start] ?? .good
                    var end = start + 1
                    while end < part.count - 1, (verdicts[safe: offset + end] ?? .good) == v { end += 1 }
                    let coords = part[start...end].map(\.coordinate)
                    let casing = ColoredPolyline(coordinates: coords, count: coords.count)
                    casing.color = .white
                    casing.width = 9
                    let line = ColoredPolyline(coordinates: coords, count: coords.count)
                    line.color = v.uiColor
                    line.width = 5
                    map.addOverlay(casing, level: .aboveLabels)
                    map.addOverlay(line, level: .aboveLabels)
                    selectedLines.append(line)
                    start = end
                }
                offset += part.count
            }
        }

        if c.lastFittedID != selectedID, !selectedLines.isEmpty {
            c.lastFittedID = selectedID
            let rect = selectedLines.reduce(MKMapRect.null) { $0.union($1.boundingMapRect) }
            map.setVisibleMapRect(rect, edgePadding: UIEdgeInsets(top: 180, left: 40, bottom: 320, right: 40), animated: true)
        }

        // Simulierte Position
        if let pos = simulatedPosition {
            c.simAnnotation.coordinate = pos
            if !map.annotations.contains(where: { $0 === c.simAnnotation }) { map.addAnnotation(c.simAnnotation) }
            map.setCenter(pos, animated: true)
        } else if map.annotations.contains(where: { $0 === c.simAnnotation }) {
            map.removeAnnotation(c.simAnnotation)
        }
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var parent: TourMapView
        var lastFittedID: String?
        let simAnnotation = MKPointAnnotation()

        init(parent: TourMapView) { self.parent = parent }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let tiles = overlay as? MKTileOverlay {
                let r = MKTileOverlayRenderer(tileOverlay: tiles)
                if tiles.urlTemplate == TourMapView.slopes { r.alpha = 0.45 }
                return r
            }
            if let line = overlay as? ColoredPolyline {
                let r = MKPolylineRenderer(polyline: line)
                r.strokeColor = line.color
                r.lineWidth = line.width
                r.lineCap = .round
                r.lineJoin = .round
                if line.dashed { r.lineDashPattern = [6, 5] }
                return r
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard annotation === simAnnotation else { return nil }
            let v = MKMarkerAnnotationView(annotation: annotation, reuseIdentifier: "sim")
            v.markerTintColor = .systemBlue
            v.glyphImage = UIImage(systemName: "figure.skiing.crosscountry")
            return v
        }

        /// Tippen auf eine Tour wählt sie aus (Abstand unter 30 Bildpunkten).
        @objc func tapped(_ g: UITapGestureRecognizer) {
            guard let map = g.view as? MKMapView else { return }
            let point = g.location(in: map)
            let coord = map.convert(point, toCoordinateFrom: map)
            let metersPerPoint = map.visibleMapRect.width / Double(map.bounds.width) * MKMapPointsPerMeterAtLatitude(coord.latitude).reciprocal
            var best: (String, Double)?
            for tour in parent.tours {
                guard let p = RouteProgress.locate(latitude: coord.latitude, longitude: coord.longitude, on: tour) else { continue }
                if best == nil || p.distanceToRouteM < best!.1 { best = (tour.id, p.distanceToRouteM) }
            }
            if let best, best.1 < 30 * metersPerPoint { parent.onSelect(best.0) }
        }
    }
}

final class ColoredPolyline: MKPolyline {
    var color: UIColor = .gray
    var width: CGFloat = 3
    var dashed = false
}

extension TourSample {
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
}

extension Double {
    fileprivate var reciprocal: Double { 1 / self }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
