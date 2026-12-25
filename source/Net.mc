import Toybox.Lang;
import Toybox.System;

// Serveradressen, beide eigene. Sie zeigen auf denselben Dienst; antwortet eine nicht (Name nicht auflösbar, Zertifikat), nimmt der nächste
// Versuch die andere. So hängt der Lawinenbericht nie an einem einzigen Eintrag.
module Net {
    const HOSTS = ["https://ski-api.pumpfoilytics.com", "https://ski-api2.pumpfoilytics.com"];
    var gHost as Number = 0;
    var gUsed as Array<Number> = [0, 0, 0, 0] as Array<Number>; // Adresse der laufenden Anfrage je Art: 0 Bericht, 1 Gelände, 2 Kachel, 3 Route

    // Alle Berichte laufen in derselben Sekunde ab (17 Uhr). Damit nicht alle Uhren zugleich fragen, wartet jede vorher 0 bis 44 s.
    function spread() as Number {
        return System.getTimer().abs() % 45;
    }

    function url(kind as Number, path as String) as String {
        gUsed[kind] = gHost;
        return (HOSTS[gHost] as String) + path;
    }

    // Nach jeder Antwort (0 = verloren). Umschalten nur, wenn noch die Adresse gilt, die gescheitert ist: Sonst höben sich zwei
    // gleichzeitige Fehler auf. 429 = zu viele Anfragen und -104 = kein Handy haben nichts mit der Adresse zu tun.
    function result(kind as Number, code as Number) as Void {
        if (code == 200) { // diese Adresse geht: Verlorenes, das gleichzeitig über sie lief, zählt nicht gegen sie
            var h = gUsed[kind];
            for (var i = 0; i < gUsed.size(); i++) { if (gUsed[i] == h) { gUsed[i] = -1; } }
            return;
        }
        if (code != 429 && code != -104 && gUsed[kind] == gHost) { gHost = 1 - gHost; }
    }
}
