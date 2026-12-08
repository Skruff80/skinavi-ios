# SkiNavi

Web App und iOS App für Skitourengänger in den Gebieten Stoos und Fronalpstock, Mythen und Muotathal. Sie zeigt echte Skitourenrouten auf der swisstopo Winterkarte, bewertet jede Tour mit einer Ampel anhand von SLF Lawinenbulletin, Wetterprognose und Hangneigung und warnt während der Tour per Sprachansage vor kritischen Hängen.

> **Privates Projekt von skruff80.** Hinter der App steht kein kommerzieller Gedanke. Ich, skruff80, habe keinerlei Rechte an den Datenquellen dieser App. Alle Rechte an Karten, Geländedaten, Skitourenrouten, Lawinenbulletin, Wetterdaten und Tourenbeschreibungen liegen bei den jeweiligen Anbietern (swisstopo, SLF, Open Meteo, SAC). Die Daten werden gemäss deren Nutzungsbedingungen mit Quellenangabe verwendet.

> Die Ampel ist eine Planungshilfe. Sie ersetzt weder das vollständige Lawinenbulletin noch die Beurteilung vor Ort, Ausbildung und Notfallausrüstung.

## Aufbau

| Ordner | Inhalt |
|---|---|
| `web/` | Web App (PWA) für das iPhone ohne Mac: Karte, Bulletin, Touren, Tourenbuch, Notfall, Höhenprofil, Startzeit Empfehlung, Tagwahl, Offline Paket. Gleiche Bewertungslogik in `web/js/core.js`, Tests in `web/test/`. Wird über GitHub Pages veröffentlicht. |
| `SkiNaviCore/` | Swift Paket ohne UI: Datenmodelle, SLF CAAML Parser, Open Meteo, Bewertungslogik, Routenfortschritt. Mit Tests. |
| `SkiNaviApp/` | SwiftUI App: Karte (MapKit mit swisstopo Kacheln), Tourenliste, Ampel, Navigation mit GPS oder Simulation. |
| `data/tours.json` | 53 Skitouren (Stoos und Fronalpstock, Mythen, Muotathal) mit SLF Warnregion und Stichproben alle 60 m: Höhe, Hangneigung, Exposition. |
| `tools/build_tour_data.py` | Erzeugt `data/tours.json` aus swisstopo und SLF Daten. Gebiete in `AREAS` ergänzen. |
| `prototype/` | Klickbarer Web Prototyp (fiktives Gebiet) als Referenz für Abläufe und Design. |
| `docs/` | Anforderungen, Bewertungsmodell und offene Punkte. |

## Web App auf dem iPhone

1. Auf GitHub unter *Settings > Pages* bei *Source* «GitHub Actions» wählen. Mit dem kostenlosen GitHub Konto muss das Repo dafür öffentlich sein, mit GitHub Pro geht es auch privat. Die Seite selbst ist in beiden Fällen für alle erreichbar, die die Adresse kennen.
2. Nach jedem Push auf `main` (Änderungen in `web/` oder `data/`) testet und veröffentlicht die Action «Web App auf GitHub Pages» die App unter `https://skruff80.github.io/skinavi-ios/`.
3. Die Adresse in Safari öffnen, «Teilen» und «Zum Home Bildschirm» wählen.

Lokal testen:

```bash
cp data/tours.json web/data/   # einmalig, web/data ist ignoriert
python3 -m http.server -d web 8000   # dann http://localhost:8000
node --test web/test/core.test.mjs
```

Einschränkungen gegenüber der nativen App: GPS und Warnungen nur bei offener App und eingeschaltetem Bildschirm (die App hält den Bildschirm während der Tour wach). Karten werden beim Anschauen gespeichert und sind danach auch ohne Netz verfügbar.

## Native iOS App auf dem Mac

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

Das Skript lädt die Skitourenrouten (Ebene `ch.swisstopo-karto.skitouren`) der Gebiete, ordnet jede Tour über die Regionsumrisse des SLF ihrer Warnregion zu und fragt für jede Stichprobe fünf Höhenwerte beim swisstopo Höhendienst ab. Daraus entstehen Neigung und Exposition. Die Höhenwerte werden in `tools/.cache/` zwischengespeichert.

## Datenquellen und Lizenzen

| Quelle | Verwendung | Lizenz und Pflicht |
|---|---|---|
| swisstopo | Landeskarte Winter, Hangneigung ab 30°, Skitourenrouten, Höhenmodell | OGD, Quellenangabe «©swisstopo» |
| SLF | Lawinenbulletin (CAAML) | CC BY 4.0, sichtbare Quellenangabe mit Link. Schnittstelle nicht für direkte Abfragen aller App Nutzer gedacht: vor dem Livegang über ein eigenes Backend zwischenspeichern. |
| Open Meteo | Wetterprognose | CC BY 4.0, Quellenangabe. Kommerzielle Nutzung nur mit Lizenz. |
| SAC Tourenportal | Link zur Tourenbeschreibung | Inhalte bleiben beim SAC, nur verlinkt |

## CI

GitHub Actions baut bei jedem Push auf `main` das Paket (`swift test`) und die App für den Simulator. macOS Runner verbrauchen bei privaten Repos Actions Minuten mit erhöhtem Faktor.
