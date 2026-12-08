# Anforderungen und Entscheide

## Vision

Skitourengänger sehen vor und während der Tour auf einen Blick, ob eine Tour bei der aktuellen Lawinen und Wetterlage gut machbar ist, und werden unterwegs rechtzeitig vor kritischen Hängen gewarnt.

## Abgrenzung zu White Risk (SLF)

White Risk bietet Bulletin, Tourenplanung, Lawinengeländekarten und Schlüsselstellen. SkiNavi setzt bewusst auf:

* eine einfache Ampel pro Tour mit Begründung, die Bulletin, Wetter und Gelände kombiniert
* aktive Führung während der Tour mit Sprachwarnungen vor kritischen Abschnitten

Vor einer Veröffentlichung klären, ob dieser Unterschied für Nutzer genügt.

## MVP Umfang

| Nr | Anforderung | Stand |
|---|---|---|
| A1 | Touren der Gebiete Stoos und Fronalpstock sowie Mythen auf der swisstopo Winterkarte | umgesetzt (26 Touren) |
| A2 | Hangneigung ab 30° als Kartenebene ein und ausblendbar | umgesetzt |
| A3 | SLF Bulletin laden und pro Tour die passende Warnregion verwenden (Stoos, Bisistal, Schächental, Ybrig, Rothenthurm) | umgesetzt |
| A4 | Wetter im Tourenfenster (07 bis 14 Uhr) pro Gebiet: Böen, Neuschnee 72 h, Sicht, Nullgradgrenze | umgesetzt |
| A5 | Ampel pro Tour mit Gründen, Abschnitte auf der Karte eingefärbt | umgesetzt |
| A6 | Navigation mit GPS, Warnung 150 m vor gelben und roten Abschnitten, Erkennung «Route verlassen» | umgesetzt, im Gelände zu testen |
| A7 | Simulation der Navigation für Tests im Simulator | umgesetzt |
| A8 | Offline: Karte, Bulletin und Prognose vor der Tour speichern | offen |
| A9 | Warnregion pro Tour aus SLF Regionsgeometrien | umgesetzt (Mehrheit der Stichproben) |
| A10 | Navigation im Hintergrund bei gesperrtem Bildschirm | offen |
| A11 | Eigenes Backend als Zwischenspeicher für Bulletin und Wetter | offen, vor Livegang Pflicht |
| A12 | Web App (PWA) mit gleichem Funktionsumfang, installierbar über «Zum Home Bildschirm» | umgesetzt |
| A13 | Web App offline: App, Tourendaten und angeschaute Kartenkacheln gespeichert, letztes Bulletin und Wetter als Rückfall | umgesetzt |

## Bewertungsmodell

Umgesetzt in `SkiNaviCore` (Swift) und `web/js/core.js` (JavaScript). Änderungen immer in beiden Umsetzungen und Tests nachführen.

Pro Stichprobe (alle 60 m):

1. Gefahrenstufe für die Höhe des Punktes aus dem Bulletin.
2. Kernzone: Exposition und Höhe liegen in einem Lawinenproblem des Bulletins. Ausserhalb der Kernzone zählt eine Stufe tiefer.
3. Neigungsgrenze (angelehnt an die Grafische Reduktionsmethode):

| Stufe | allgemein | Kernzone |
|---|---|---|
| 1 gering | 40° | 40° |
| 2 mässig | 40° | 35° |
| 3 erheblich | 35° | 30° |
| 4 gross | 30° | 25° |
| 5 sehr gross | keine Touren | keine Touren |

Oberer Bereich einer Stufe: Grenze 2° tiefer. Über der Grenze rot, bis 3° darunter gelb.

4. Wetter verschärft: mindestens 30 cm Neuschnee in 72 h macht Hänge ab 30° rot; besonnte Hänge ab 28° unter der Nullgradgrenze werden gelb (Nassschnee).

Pro Tour zusätzlich: Sturmböen ab 70 km/h (rot ab 2000 m), Böen ab 45 km/h gelb, Neuschnee ab 20 cm gelb und ab 50 cm rot, Sicht unter 2 km gelb und unter 500 m rot bei steilen oder hohen Touren, fehlendes oder abgelaufenes Bulletin gelb.

Die Neigung wird über drei Stichproben mit dem Median geglättet, damit einzelne Felsstufen neben der Spur nicht dominieren.

## Bekannte Schwächen

* Die Neigung stammt aus dem Höhenmodell entlang der swisstopo Routenlinie. Diese Linie ist schematisch. Wo sie neben Felsstufen verläuft, entstehen Werte über 50° (Chaiserstock, Hagelstock von der Lidernenhütte, Lidernenhütte von Chäppeliberg). Diese Touren erscheinen deshalb auch bei Stufe 1 rot. Abhilfe prüfen: Neigung als Minimum in einem seitlichen Puffer von 20 bis 30 m oder Abgleich mit den swisstopo Hangneigungsklassen.
* Wetter kommt aus einem Prognosepunkt pro Gebiet (Fronalpstock 1900 m, Mythen 1700 m).
* Touren über zwei Warnregionen werden der Region zugeordnet, in der die meisten Stichproben liegen.

## Entscheide

| Datum | Entscheid | Begründung |
|---|---|---|
| 08.12.2026 | iOS statt Android | Wunsch Product Owner |
| 08.12.2026 | MapKit mit swisstopo Kacheln statt MapLibre | Keine externe Abhängigkeit, schneller Start. Wechsel auf MapLibre prüfen, falls Android dazukommt oder Vektorkarten nötig werden. |
| 08.12.2026 | Bewertungslogik in eigenem Swift Paket | Testbar ohne App, später auf anderen Plattformen nutzbar |
| 08.12.2026 | Xcode Projekt mit XcodeGen | Keine Merge Konflikte in der Projektdatei |
| 08.12.2026 | Zusätzlich Web App auf GitHub Pages, vorerst Hauptweg für die private Nutzung | Kein Mac und kein Apple Developer Programm nötig. Native App bleibt für Warnungen bei gesperrtem Bildschirm. |
| 08.12.2026 | Bewertungslogik doppelt (Swift und JavaScript) mit identischen Tests | Web App braucht die Logik im Browser. Beide Umsetzungen laufen gegen dieselben Fixtures. |
| 08.12.2026 | Aufbau angelehnt an verbreitete Lawinen Apps (Karte im Zentrum, Tabs, Bulletin mit Gefahrensymbolen), eigenes Erscheinungsbild | Vertraute Bedienung, aber keine Verwechslung mit einem offiziellen SLF Angebot |
