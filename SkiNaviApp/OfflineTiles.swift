import Foundation
import MapKit
import Observation
import SkiNaviCore

/// Kartenebenen von swisstopo (OGD, Quelle ©swisstopo).
enum TileLayer: String, CaseIterable, Sendable {
    case winter, slope

    var template: String {
        switch self {
        case .winter: return "https://wmts.geo.admin.ch/1.0.0/ch.swisstopo.pixelkarte-farbe-winter/default/current/3857/{z}/{x}/{y}.jpeg"
        case .slope: return "https://wmts.geo.admin.ch/1.0.0/ch.swisstopo.hangneigung-ueber_30/default/current/3857/{z}/{x}/{y}.png"
        }
    }

    var fileExtension: String { self == .winter ? "jpeg" : "png" }
}

/// Kacheln auf dem Gerät: einmal geladen, danach auch ohne Netz verfügbar.
enum TileStore {
    static var directory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("tiles", isDirectory: true)
    }

    static func fileURL(_ layer: TileLayer, _ t: TileID) -> URL {
        directory.appendingPathComponent("\(layer.rawValue)/\(t.z)/\(t.x)/\(t.y).\(layer.fileExtension)")
    }

    static func remoteURL(_ layer: TileLayer, _ t: TileID) -> URL {
        URL(string: layer.template
            .replacingOccurrences(of: "{z}", with: String(t.z))
            .replacingOccurrences(of: "{x}", with: String(t.x))
            .replacingOccurrences(of: "{y}", with: String(t.y)))!
    }

    static func data(_ layer: TileLayer, _ t: TileID) async throws -> Data {
        let file = fileURL(layer, t)
        if let cached = try? Data(contentsOf: file) { return cached }
        let (data, response) = try await URLSession.shared.data(from: remoteURL(layer, t))
        if let http = response as? HTTPURLResponse, http.statusCode == 200 {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }
        return data
    }
}

/// MapKit Kachelebene, die zuerst den Gerätespeicher fragt.
final class CachedTileOverlay: MKTileOverlay {
    let layer: TileLayer

    init(layer: TileLayer) {
        self.layer = layer
        super.init(urlTemplate: layer.template)
        maximumZ = 18
    }

    override func loadTile(at path: MKTileOverlayPath, result: @escaping (Data?, Error?) -> Void) {
        let layer = self.layer
        let tile = TileID(z: path.z, x: path.x, y: path.y)
        Task {
            do {
                result(try await TileStore.data(layer, tile), nil)
            } catch {
                result(nil, error)
            }
        }
    }
}

/// Lädt ganze Gebiete für unterwegs ohne Netz.
@MainActor
@Observable
final class OfflineManager {
    static let shared = OfflineManager()

    private(set) var progress: [String: Double] = [:]

    func savedDate(area: String) -> Date? {
        UserDefaults.standard.object(forKey: "offline.\(area)") as? Date
    }

    func download(area: String, tours: [Tour]) async {
        let pts = tours.flatMap(\.samples)
        guard let west = pts.map(\.lon).min(), let east = pts.map(\.lon).max(),
              let south = pts.map(\.lat).min(), let north = pts.map(\.lat).max() else { return }
        let pad = 0.01
        let tiles = TileMath.tiles(west: west - pad, east: east + pad, south: south - pad, north: north + pad, zMin: 11, zMax: 15)
        let jobs: [(TileLayer, TileID)] = tiles.flatMap { t in TileLayer.allCases.map { ($0, t) } }
        guard !jobs.isEmpty else { return }
        progress[area] = 0
        var done = 0
        var iterator = jobs.makeIterator()
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<6 {
                if let job = iterator.next() { group.addTask { _ = try? await TileStore.data(job.0, job.1) } }
            }
            while await group.next() != nil {
                done += 1
                progress[area] = Double(done) / Double(jobs.count)
                if let job = iterator.next() { group.addTask { _ = try? await TileStore.data(job.0, job.1) } }
            }
        }
        UserDefaults.standard.set(Date(), forKey: "offline.\(area)")
        progress[area] = nil
    }
}
