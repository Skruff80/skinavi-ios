import SwiftUI
import UIKit
import SkiNaviCore

extension Verdict {
    var uiColor: UIColor {
        switch self {
        case .good: return UIColor(red: 0.18, green: 0.62, blue: 0.36, alpha: 1)
        case .caution: return UIColor(red: 0.91, green: 0.65, blue: 0.0, alpha: 1)
        case .avoid: return UIColor(red: 0.88, green: 0.15, blue: 0.18, alpha: 1)
        }
    }

    var color: Color { Color(uiColor: uiColor) }

    var advice: String {
        switch self {
        case .good: return "Nach aktueller Datenlage gut machbar."
        case .caution: return "Machbar mit sorgfältiger Beurteilung vor Ort und angepasster Spur."
        case .avoid: return "Nach aktueller Datenlage nicht empfohlen. Alternative wählen."
        }
    }
}

extension DangerLevel {
    /// Farben der europäischen Gefahrenskala.
    var color: Color {
        switch self {
        case .low: return Color(red: 0.80, green: 1.0, blue: 0.40)
        case .moderate: return Color(red: 1.0, green: 1.0, blue: 0.0)
        case .considerable: return Color(red: 1.0, green: 0.60, blue: 0.0)
        case .high: return Color(red: 1.0, green: 0.0, blue: 0.0)
        case .veryHigh: return Color(red: 0.63, green: 0.0, blue: 0.0)
        }
    }
}

enum Brand {
    static let navy = Color(red: 0.06, green: 0.16, blue: 0.27)
    static let signal = Color(red: 1.0, green: 0.30, blue: 0.18)
}

enum AppInfo {
    static let privateNotice = "SkiNavi ist ein privates Projekt von skruff80. Hinter der App steht kein kommerzieller Gedanke. Ich, skruff80, habe keinerlei Rechte an den Datenquellen dieser App. Alle Rechte an Karten, Geländedaten, Skitourenrouten, Lawinenbulletin, Wetterdaten und Tourenbeschreibungen liegen bei den jeweiligen Anbietern (swisstopo, SLF, Open Meteo, SAC). Die Daten werden gemäss deren Nutzungsbedingungen mit Quellenangabe verwendet."
}
