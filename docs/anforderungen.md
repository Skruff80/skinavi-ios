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
| A1 | Touren der Gebiete Stoos und Fronalpstock, Mythen und Muotathal auf der swisstopo Winterkarte | umgesetzt (53 Touren; Muotathal: Touren mit Start oder Ziel in Muotathal, Bisistal, Glattalp oder Fruttli) |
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
| A14 | Neigung an Kanten korrigieren: seitliche Messung 25 m links und rechts | umgesetzt (Daten) |
| A15 | Notfall: Koordinaten WGS84 und LV95, Anruf Rega 1414 und 112, Position teilen | umgesetzt (Web und iOS) |
| A16 | Höhenprofil der Tour mit Ampelfarben | umgesetzt (Web und iOS) |
| A17 | Bewertung für heute oder morgen, Startzeit Empfehlung gegen Nassschnee | umgesetzt (Web und iOS) |
| A18 | Offline Paket pro Gebiet: Winterkarte und Hangneigung Zoom 11 bis 15 | umgesetzt (Web und iOS, iOS speichert jede angezeigte Kachel) |
| A19 | Tourenbuch: Track, Beobachtungen, Notizen, GPX Export, nur lokal gespeichert | umgesetzt (Web und iOS) |
| A20 | Funktionen A15 bis A19 in der nativen App | umgesetzt, Test auf dem Gerät offen |
| A21 | Alle Touren auf der Karte in Ampelfarbe, gewählte Tour hervorgehoben, Auswahl per Klick auf Route oder Gipfelpunkt, Name beim Überfahren | umgesetzt (Web und iOS) |
| A22 | Breiter Bildschirm: Details als Seitenleiste über die ganze Höhe; Handy: ziehbares Detailfeld (klein, halb, gross), weitere Touren im Gebiet direkt im Detail | umgesetzt (Web) |
| A23 | Aktualität: Bulletin und Wetter beim Start, beim Zurückkehren in die App und alle 5 Minuten prüfen; neu laden nach 30 Minuten oder nach einer Ausgabezeit des SLF (08 und 17 Uhr); Kopfzeile warnt bei abgelaufenem Bulletin oder Stand älter als 3 Stunden; letzter Stand bleibt ohne Netz verfügbar | umgesetzt (Web und iOS) |
| A24 | Wetter in den Tourdetails: Kacheln Heute und Morgen (07 bis 14 Uhr) mit Ampel und Einschätzung für diese Tour, Böen mit Windrichtung, Temperatur, Neuschnee, Sicht, Nullgradgrenze; aufklappbarer Stundenverlauf; Prognose pro Gebiet | umgesetzt (Web und iOS) |
| A25 | Bei «Mit Vorsicht» und «Abraten» klarer Grund: Hauptgrund in Kurzform in der Ampelkarte, weitere Gründe darunter; Kurzgrund in Tourenliste, «Weitere Touren» und beim Überfahren auf der Karte; Gründe zu einer Stelle zoomen per Antippen auf diese Stelle. Gründe der Tour selbst haben Vorrang vor Hinweisen zur Datenlage | umgesetzt (Web und iOS) |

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

Ausnahmen von Rot (Entscheid 08.12.2026):

* Stufe 1 (Regionalstufe «gering»): über 40° gelb mit dem Hinweis «Extremes Steilgelände, einzeln begehen, Absturzgefahr beachten». Begründung: Das Bulletin beschreibt bei Stufe 1 einzelne Gefahrenstellen im extremen Steilgelände, keine harte Grenze. Gilt nicht, wenn die Stufe nur ausserhalb der Kernzone auf 1 gesenkt wurde.
* Plausibilität: Liegt die berechnete Neigung mehr als 5° über der Erwartung der SAC Schwierigkeit (L 30°, WS 35°, ZS 40°, S 45°, SS 50°, AS 55°), ist die Stelle gelb mit dem Hinweis «Unsichere Stelle, auf der Karte prüfen». Begründung: Die Routenlinie ist schematisch, solche Werte sind meist Gräben, Kanten oder Felsstufen neben der Spur. Bewusst gelb und nicht grün.
* In den obersten 100 Höhenmetern unter dem Gipfel ergänzt die App «Gipfelaufschwung, eventuell Skidepot».
* Wetterregeln (Neuschnee, Sturm, Sicht) können weiterhin rot ergeben.

4. Wetter verschärft: mindestens 30 cm Neuschnee in 72 h macht Hänge ab 30° rot; besonnte Hänge ab 28° unter der Nullgradgrenze werden gelb (Nassschnee).

Triebschnee durch Wind (Entscheid 08.12.2026): Bei Böen ab 40 km/h und mindestens 5 cm Neuschnee in 72 h wird Schnee in die Leehänge verfrachtet. Lee sind die Gegenrichtung der Windrichtung (bei der stärksten Böe) und ihre beiden Nachbarn, bei Wind aus NW also O, SO und S. Hat die Tour Hänge ab 30° in diesen Expositionen: gelb mit Hinweis.

Wetterkacheln pro Tag: gleiche Wetterregeln wie die Ampel, zusätzlich Nassschnee, wenn besonnte Hänge ab 28° zeitweise unter der Nullgradgrenze liegen. Ohne Hinweis: «Wetter unkritisch für diese Tour».

Pro Tour zusätzlich: Sturmböen ab 70 km/h (rot ab 2000 m), Böen ab 45 km/h gelb, Neuschnee ab 20 cm gelb und ab 50 cm rot, Sicht unter 2 km gelb und unter 500 m rot bei steilen oder hohen Touren, fehlendes oder abgelaufenes Bulletin gelb.

Die Neigung wird über drei Stichproben mit dem Median geglättet, damit einzelne Felsstufen neben der Spur nicht dominieren.

Seitliche Messung (beim Erzeugen der Daten): Ab 25° wird die Neigung zusätzlich 25 m links und rechts der Routenlinie gemessen. Nur wenn die Linie steiler ist als beide Seiten, gilt der Median der drei Werte, weil die Spur dann daneben durchführen kann. Auf Graten (Seiten steiler) und in gleichmässig steilen Hängen bleibt der Wert der Linie. Bewusst kein Minimum, damit steiles Gelände nicht schöngerechnet wird. Der ursprüngliche Wert steht als `slopeLine` in den Daten.

Startzeit gegen Nassschnee: Höchste besonnte Stelle ab 28° der Tour bestimmen, dann die erste Stunde, in der die Nullgradgrenze darüber liegt. Spätester Start = diese Stunde minus Aufstiegszeit minus 30 Minuten. Liegt der späteste Start vor 05 Uhr oder ist die Nullgradgrenze schon frühmorgens darüber: gelb, Schattenhänge wählen oder verschieben.

Tagwahl: Für «morgen» prüft die Bewertung die Gültigkeit des Bulletins zum Start des Tourenfensters. Vor 17 Uhr gibt es dafür noch kein Bulletin, die Ampel ist dann höchstens gelb und als Vorschau markiert.

## Bekannte Schwächen

* Die Neigung stammt aus dem Höhenmodell entlang der schematischen swisstopo Routenlinie. Die seitliche Messung korrigiert 93 von 2436 Stichproben. Bei Chaiserstock, Hagelstock von der Lidernenhütte und Lidernenhütte von Chäppeliberg bleiben Stellen über 50°, weil das Gelände dort auch 25 m neben der Linie so steil ist. Das sind vermutlich echte Steilstufen oder Gipfelaufschwünge. Seit der Plausibilitätsprüfung erscheinen diese Stellen gelb mit Prüfhinweis statt rot.
* Wetter kommt aus einem Prognosepunkt pro Gebiet (Fronalpstock 1900 m, Mythen 1700 m, Bisistal 1800 m).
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
