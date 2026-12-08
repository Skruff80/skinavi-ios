# SkiNavi

iOS App für Skitourengänger in der Region Stoos und Fronalpstock. Sie zeigt echte Skitourenrouten auf der swisstopo Winterkarte, bewertet jede Tour mit einer Ampel anhand von SLF Lawinenbulletin, Wetterprognose und Hangneigung und warnt während der Tour per Sprachansage vor kritischen Hängen.

> Die Ampel ist eine Planungshilfe. Sie ersetzt weder das vollständige Lawinenbulletin noch die Beurteilung vor Ort, Ausbildung und Notfallausrüstung.

## Aufbau

| Ordner | Inhalt |
|---|---|
| `SkiNaviCore/` | Swift Paket ohne UI: Datenmodelle, SLF CAAML Parser, Open Meteo, Bewertungslogik, Routenfortschritt. Mit Tests. |
| `SkiNaviApp/` | SwiftUI App: Karte (MapKit mit swisstopo Kacheln), Tourenliste, Ampel, Navigation mit GPS oder Simulation. |
| `data/tours-stoos.json` | 11 Skitouren mit Stichproben alle 60 m: Höhe, Hangneigung, Exposition. |
| `tools/build_tour_data.py` | Erzeugt `data/tours-stoos.json` aus swisstopo Daten. |
| `prototype/` | Klickbarer Web Prototyp (fiktives Gebiet) als Referenz für Abläufe und Design. |
| `docs/` | Anforderungen, Bewertungsmodell und offene Punkte. |

## Starten auf dem Mac

Voraussetzungen: Xcode 16 oder neuer, [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
brew install xcodegen
xcodegen generate
open SkiNavi.xcodeproj
```

In Xcode unter *Signing & Capabilities* dein Team wählen (eine kostenlose Apple ID reicht für das eigene iPhone), dann auf Simulator oder iPhone starten. Im Simulator zeigt «Simulieren» die Navigation entlang der Route.

Tests der Logik ohne Xcode Projekt:

```bash
swift test --package-path SkiNaviCore
```

## Daten neu erzeugen

```bash
python3 tools/build_tour_data.py
```

Das Skript lädt die Skitourenrouten (Ebene `ch.swisstopo-karto.skitouren`) im Gebiet und fragt für jede Stichprobe fünf Höhenwerte beim swisstopo Höhendienst ab. Daraus entstehen Neigung und Exposition. Die Höhenwerte werden in `tools/.cache/` zwischengespeichert.

## Datenquellen und Lizenzen

| Quelle | Verwendung | Lizenz und Pflicht |
|---|---|---|
| swisstopo | Landeskarte Winter, Hangneigung ab 30°, Skitourenrouten, Höhenmodell | OGD, Quellenangabe «©swisstopo» |
| SLF | Lawinenbulletin (CAAML) | CC BY 4.0, sichtbare Quellenangabe mit Link. Schnittstelle nicht für direkte Abfragen aller App Nutzer gedacht: vor dem Livegang über ein eigenes Backend zwischenspeichern. |
| Open Meteo | Wetterprognose | CC BY 4.0, Quellenangabe. Kommerzielle Nutzung nur mit Lizenz. |
| SAC Tourenportal | Link zur Tourenbeschreibung | Inhalte bleiben beim SAC, nur verlinkt |

## CI

GitHub Actions baut bei jedem Push auf `main` das Paket (`swift test`) und die App für den Simulator. macOS Runner verbrauchen bei privaten Repos Actions Minuten mit erhöhtem Faktor.
