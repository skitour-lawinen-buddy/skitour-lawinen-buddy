import Toybox.Lang;
import Toybox.Time;
import Toybox.Time.Gregorian;

// Kompakter Lawinenbericht einer Region (Server-Format v1, server/skimate_api.py).
// Zusätzlich vom Server: "short" Kurzname, "src" Warndienst, "exp" Ende der Gültigkeit (Unix-Zeit), "alt" = kein Bericht für heute.
// Höhengrenze "WG" = Waldgrenze; Zahl = Meter. Expositionen als Bitmaske N=1, NO=2, O=4, SO=8, S=16, SW=32, W=64, NW=128.
module Bulletin {

    const ASPECT_LABELS = ["N", "NO", "O", "SO", "S", "SW", "W", "NW"];

    // Demo: Tirol AT-07-19, Bulletin vom 15.02.2026 (avalanche.report, CC BY 4.0), auf die Uhr reduziert.
    function demo() as Dictionary {
        return {
            "v" => 1,
            "reg" => "AT-07-19",
            "name" => "Tirol",
            "day" => "15.02.",
            "lo" => 1,
            "hi" => 3,
            "bd" => "WG",
            "p" => [
                { "t" => "pw", "a" => 0xC7, "lb" => "WG" },
                { "t" => "ws", "a" => 0xFF, "lb" => "2200" }
            ],
            "src" => "avalanche.report"
        };
    }

    // Höhengrenze in Metern; "WG" wird über die eingestellte Waldgrenze aufgelöst.
    function boundM(b, treelineM as Number) as Number? {
        if (b == null) {
            return null;
        }
        if (b.equals("WG")) {
            return treelineM;
        }
        return (b as String).toNumber();
    }

    // Gefahrenstufe für eine Höhe: oberhalb der Grenze "hi", sonst "lo".
    // Immer die amtliche Stufe: nie wegen Hangrichtung oder fehlender Problemzonen senken.
    function levelAt(b as Dictionary, altM as Number, treelineM as Number) as Number {
        var border = boundM(b["bd"], treelineM);
        if (border == null || altM >= border) {
            return b["hi"] as Number;
        }
        return b["lo"] as Number;
    }

    // Stufe für die Uhr: Rund um die Höhengrenze gilt immer die höhere. Höhenmesser und Grenze sind beide nur ungefähr;
    // die Waldgrenze liegt je nach Gebiet verschieden hoch, daher dort der größere Abstand.
    const NEAR_M = 100;
    const NEAR_TREELINE_M = 200;

    function near(bound) as Number { return "WG".equals(bound) ? NEAR_TREELINE_M : NEAR_M; }

    function levelNear(b as Dictionary, altM as Number, treelineM as Number) as Number {
        var d = near(b["bd"]);
        var up = levelAt(b, altM + d, treelineM);
        var dn = levelAt(b, altM - d, treelineM);
        return up > dn ? up : dn;
    }

    // Nennt der Bericht Nassschnee für diese Exposition/Höhe? (Exposition unbekannt: nein, kein Hinweis ins Blaue.)
    function wetHere(b as Dictionary, aspectIdx as Number, altM as Number, treelineM as Number) as Boolean {
        if (aspectIdx < 0) {
            return false;
        }
        var ps = b["p"] as Array;
        for (var i = 0; i < ps.size(); i++) {
            var p = ps[i] as Dictionary;
            if (!"we".equals(p["t"]) || ((p["a"] as Number) & (1 << aspectIdx)) == 0) {
                continue;
            }
            var lb = boundM(p["lb"], treelineM);
            var ub = boundM(p["ub"], treelineM);
            // Gleicher Abstand wie bei der Stufe: lieber ein Hinweis zu viel.
            if ((lb == null || altM >= lb - near(p["lb"])) && (ub == null || altM < ub + near(p["ub"]))) {
                return true;
            }
        }
        return false;
    }

    // Faustregel nach Munter (Check 1, Stop or Go): steilste Hangpartie bei Stufe 2 unter 40°, 3 unter 35°, 4 unter 30°.
    // 0 = keine Grenze aus der Faustregel (Stufe 1) bzw. -1 = Stufe 5, keine Tour.
    function slopeLimit(level as Number) as Number {
        if (level <= 1) {
            return 0;
        }
        if (level == 2) {
            return 40;
        }
        if (level == 3) {
            return 35;
        }
        if (level == 4) {
            return 30;
        }
        return -1;
    }

    function levelName(level as Number) as String {
        var n = ["–", "gering", "mäßig", "erheblich", "groß", "sehr groß"];
        return (level >= 0 && level <= 5) ? n[level] : "–";
    }

    function problemName(t as String) as String {
        if (t.equals("ns")) { return "Neuschnee"; }
        if (t.equals("ws")) { return "Triebschnee"; }
        if (t.equals("pw")) { return "Altschnee"; }
        if (t.equals("we")) { return "Nassschnee"; }
        if (t.equals("gl")) { return "Gleitschnee"; }
        if (t.equals("co")) { return "Wechten"; }
        return "siehe Bericht"; // Server "xx": Dienst nennt keine (bekannte) Problemart
    }

    // Hangbereich der Faustregel: Stufe 2 Spurbereich, 3 ganzer Hang, 4 ganze Geländekammer.
    function limitScope(level as Number) as String {
        if (level == 2) { return "Spurbereich"; }
        if (level == 3) { return "ganzer Hang"; }
        if (level == 4) { return "Geländekammer"; }
        return "";
    }

    // Ende der Gültigkeit in Ortszeit der Uhr: "Gilt bis 22.12., 17 Uhr"; leer ohne Angabe (Demo).
    function validText(b as Dictionary) as String {
        var exp = b["exp"];
        if (!(exp instanceof Number)) { return ""; }
        var t = Gregorian.info(new Time.Moment(exp as Number), Time.FORMAT_SHORT);
        var uhr = t.min == 0 ? t.hour.format("%d") : t.hour.format("%d") + ":" + t.min.format("%02d");
        return "Gilt bis " + t.day.format("%d") + "." + (t.month as Number).format("%d") + "., " + uhr + " Uhr";
    }

    // Ausgabe und Ende zusammen, wenn der Warndienst die Veröffentlichung sichtbar haben will: "23.12. 17h bis 24.12. 17h".
    function issueText(b as Dictionary) as String {
        if (!(b["pub"] instanceof Number) || !(b["exp"] instanceof Number)) { return ""; }
        return shortTime(b["pub"] as Number) + " bis " + shortTime(b["exp"] as Number);
    }

    function shortTime(s as Number) as String {
        var t = Time.Gregorian.info(new Time.Moment(s), Time.FORMAT_SHORT);
        return t.day.format("%d") + "." + (t.month as Number).format("%d") + ". " + t.hour.format("%d") + (t.min == 0 ? "h" : ":" + t.min.format("%02d"));
    }

    // Quelle mit Lizenz, falls bekannt: "LWD Tirol · CC BY 4.0".
    function sourceText(b as Dictionary) as String {
        var src = b["src"] != null ? b["src"] as String : "";
        return b["lic"] != null ? src + " · " + (b["lic"] as String) : src;
    }

    // Kurzform für die Hauptansicht unten, wo der Rand eng wird: "LWD Tirol · CC BY".
    function sourceTextShort(b as Dictionary) as String {
        var src = b["src"] != null ? b["src"] as String : "";
        return b["lic"] != null ? src + " · CC BY" : src;
    }

    function boundText(b, treelineM as Number) as String {
        if ("WG".equals(b)) { return "Waldgrenze"; } // so steht es im Bericht; Meter wären unsere Annahme
        var m = boundM(b, treelineM);
        return m == null ? "" : m.format("%d") + " m";
    }

    // Faustregel als Information, nie als Befehl (Garmin-Regel gegen falsche Sicherheit).
    function ruleText(level as Number, limit as Number) as String {
        // „Faustregel“: kenntlich als Regel der App, nicht als Angabe des Warndienstes (Auflage Bayern, CC BY 4.0).
        if (limit > 0) { return "Faustregel: Vorsicht ab " + limit.format("%d") + "°"; }
        if (limit < 0) { return "Faustregel: Verzicht"; }
        return "Selbst beurteilen"; // Stufe 1: kein Grenzwinkel, aber keine Freigabe
    }

    function ruleTextShort(level as Number, limit as Number) as String {
        if (limit > 0) { return "Faustregel: ab " + limit.format("%d") + "°"; }
        if (limit < 0) { return "Regel: Verzicht"; }
        return "Selbst beurteilen";
    }
}
