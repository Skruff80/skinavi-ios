# Hinweise für Claude

* Sprache in Doku, UI Texten und Commit Messages: Deutsch (Schweiz), «ss» statt «ß», keine Gedankenstriche in Sätzen.
* Bewertungslogik gehört nach `SkiNaviCore` und braucht Tests. Die App (`SkiNaviApp`) enthält nur UI, Netzwerk und Gerätefunktionen.
* Die Arbeitsumgebung von Claude läuft unter Linux ohne Swift Toolchain. Swift Code kann dort nicht kompiliert werden: sorgfältig schreiben, die CI auf GitHub prüft Paket und App Build.
* Die Bewertungslogik existiert zweimal: `SkiNaviCore` (Swift) und `web/js/core.js` (JavaScript). Änderungen immer in beiden nachführen, JS Tests mit `node --test web/test/core.test.mjs` laufen lassen.
* Änderungen am Bewertungsmodell in `docs/anforderungen.md` nachführen.
* Datenquellen immer mit Quelle angeben (©swisstopo, SLF, Open Meteo).
