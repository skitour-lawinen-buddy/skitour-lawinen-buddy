import Toybox.Lang;

// Server-Format: "short" = Kurzname der Region, "src" = kurze Quellenangabe (höchstens etwa 20 Zeichen).
// Prüffälle für die Screen-Prüfung (ScreenLab-Methode): Grenzwerte bei Namen, Stufen, Problemen und Gradzahlen.
// Nur in Test-Builds aktiv (DEBUG_CASE > 0), Fall 0 = normaler Demo-Bericht.
module TestCases {

    const COUNT = 7;

    function bulletin(n as Number) as Dictionary {
        if (n == 1) {
            // Lange Region, höchste Stufen, Grenze als Meterwert, drei Probleme (zwei werden gezeigt).
            return { "v" => 1, "reg" => "DE-BY-11", "name" => "Allgäuer Alpen Ost", "short" => "Allgäu Ost", "day" => "28.12.",
                     "lo" => 4, "hi" => 5, "bd" => "2400",
                     "p" => [ { "t" => "ns", "a" => 0xFF },
                              { "t" => "gl", "a" => 0x1C, "ub" => "2400" },
                              { "t" => "ws", "a" => 0xC1, "lb" => "2000" } ],
                     "src" => "LWD Bayern", "lic" => "CC BY 4.0", "exp" => 2140000200 };
        }
        if (n == 2) {
            // Kurzer Name, Stufe 1 überall, keine Grenze, keine Probleme.
            return { "v" => 1, "reg" => "CH-4115", "name" => "Wallis", "day" => "03.03.",
                     "lo" => 1, "hi" => 1, "bd" => null, "p" => [], "src" => "slf.ch" };
        }
        if (n == 3) {
            // Die zwei breitesten Problem-Namen, Höhenangabe "bis".
            return { "v" => 1, "reg" => "DE-BY-14", "name" => "Berchtesgadener Alpen", "short" => "Berchtesgaden", "day" => "11.04.",
                     "lo" => 2, "hi" => 3, "bd" => "WG",
                     "p" => [ { "t" => "gl", "a" => 0x18, "ub" => "WG" },
                              { "t" => "we", "a" => 0x3C } ],
                     "src" => "avalanche.report" };
        }
        if (n == 4) {
            // Stufe 5 überall: Faustregel gibt keine Tour mehr her.
            return { "v" => 1, "reg" => "IT-32-BZ-18", "name" => "Ortler", "day" => "01.02.",
                     "lo" => 5, "hi" => 5, "bd" => "WG",
                     "p" => [ { "t" => "ns", "a" => 0xFF } ],
                     "src" => "avalanche.report" };
        }
        if (n == 5 || n == 6) {
            // Südhang, Problem nur im Nordsektor: Anzeige muss trotzdem die amtliche Stufe 3 (Fall 5) bzw. 2 (Fall 6) sein.
            var lv = n == 5 ? 3 : 2;
            return { "v" => 1, "reg" => "AT-07-14", "name" => "Stubaier Alpen", "short" => "Stubai", "day" => "22.12.",
                     "lo" => lv, "hi" => lv, "bd" => null,
                     "p" => [ { "t" => "pw", "a" => 0x83, "lb" => "2000" } ],
                     "src" => "LWD Tirol", "lic" => "CC BY 4.0", "exp" => 2140000200 };
        }
        return Bulletin.demo();
    }

    // Exposition am Standort (-1 = keine Geländedaten); Fälle 5 und 6: Süd.
    function aspect(n as Number) as Number {
        return n >= 5 ? 4 : -1;
    }

    // Hangneigung voraus für die Hauptansicht (null = keine Daten).
    function ahead(n as Number) as Number? {
        var v = [32, 38, null, 9, 52, 36, 41];
        return v[n % v.size()];
    }

    // Hang-Hinweis: [Neigung, Grenze, Stufe] — zweistellige Grenzwerte und der längste Hangbereich.
    function slopeAlert(n as Number) as Array {
        var v = [[38, 35, 3], [59, 30, 4], [41, 40, 2], [36, 35, 3], [31, 30, 4], [34, 30, 0], [33, -1, 5]];
        return v[n % v.size()];
    }
}
