import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;

// Design v6 „Horizont“: Oben das Gelände (Hangbogen 0-60° mit 30° genau oben, Hang im echten Winkel), unten der amtliche
// Bericht, dazwischen eine Linie. So sind die beiden Farbskalen (Hangneigung, Gefahrenstufe) nie zu verwechseln.
// Viele kleine Funktionen: Der Stapel eines Datenfelds ist knapp.
module Horizon {

    const MAX_DEG = 60;
    const LINE = 0.55; // Höhe der Horizontlinie

    var gAmoled as Boolean? = null;
    var gSrc as String = ""; // Warndienst des gültigen Berichts, für die Hinweise (Namensnennung)

    // Schriften: skalierbare Schriften der Uhr, Größe in Tausendstel der Displayhöhe. So sieht es auf jeder Uhr gleich aus.
    enum { F_TEXT, F_BOLD, F_LABEL, F_NAME, F_WORD, F_NUMBER }
    var gFonts as Array = [null, null, null, null, null, null];

    function font(k as Number) as Graphics.FontType {
        if (gFonts[k] == null) { gFonts[k] = makeFont(k); }
        return gFonts[k] as Graphics.FontType;
    }

    function makeFont(k as Number) as Graphics.FontType {
        var f = null;
        if (Graphics has :getVectorFont) {
            var h = System.getDeviceSettings().screenHeight;
            var size = [76, 76, 60, 120, 92, 330][k] as Number;
            var face = k == 5 ? ["BionicBold", "BionicSemiBold", "BionicSemibold", "RobotoCondensedBold"]
                : ((k == 0 || k == 2) ? ["RobotoCondensedRegular", "RobotoRegular"] : ["RobotoCondensedBold", "RobotoBold"]);
            f = Graphics.getVectorFont({ :face => face, :size => h * size / 1000 });
        }
        if (f == null) {
            f = [Graphics.FONT_XTINY, Graphics.FONT_XTINY, Graphics.FONT_XTINY, Graphics.FONT_MEDIUM, Graphics.FONT_TINY, Graphics.FONT_NUMBER_HOT][k];
        }
        return f as Graphics.FontType;
    }

    function amoled() as Boolean {
        if (gAmoled == null) {
            var s = System.getDeviceSettings();
            gAmoled = (s has :requiresBurnInProtection) && s.requiresBurnInProtection;
        }
        return gAmoled as Boolean;
    }

    // Grautöne je Anzeige: 0 Berg, 1 Spur des Bogens und Linien, 2 Wert unter 30°, 3 Nebentext, 4 leiser Text.
    // Reflexionsanzeigen kennen nur 00/55/AA/FF je Kanal.
    function grey(k as Number, fg as Number) as Number {
        if (fg == Graphics.COLOR_BLACK) {
            return [0xAAAAAA, 0xAAAAAA, 0x555555, 0x555555, 0x555555][k];
        }
        if (amoled()) {
            return [0x262B33, 0x4A525C, 0xA9B3C0, 0xB4BCC7, 0x929CA8][k];
        }
        return [0x555555, 0x555555, 0xAAAAAA, 0xAAAAAA, 0xAAAAAA][k];
    }

    // Farbe der Hangneigung wie auf der Karte; unter 30° neutral.
    function slopeColor(v as Number, fg as Number) as Number {
        var c = SlopeMap.classColor(v);
        return c < 0 ? grey(2, fg) : c;
    }

    function angle(v as Number) as Number {
        if (v < 0) { v = 0; }
        if (v > MAX_DEG) { v = MAX_DEG; }
        return 180 - v * 180 / MAX_DEG;
    }

    function pen(dc as Dc) as Number {
        return dc.getWidth() * 4 / 100;
    }

    // Bogen: dünne Spur in den Farben der Hangkarte, bis zum Wert dick. alert >= 0: ganzer Bogen dick in dieser Farbe.
    function arc(dc as Dc, v as Number?, alert as Number, fg as Number) as Void {
        var c = dc.getWidth() / 2;
        var p = pen(dc);
        var r = c - 3 - p / 2;
        if (alert >= 0) {
            dc.setColor(alert, Graphics.COLOR_TRANSPARENT);
            dc.setPenWidth(p);
            dc.drawArc(c, c, r, Graphics.ARC_CLOCKWISE, 180, 0);
            dc.setPenWidth(1);
            Draw.gRim = p + 4;
            return;
        }
        var from = [0, 30, 35, 40, 45];
        var to = [30, 35, 40, 45, MAX_DEG];
        for (var i = 0; i < 5; i++) {
            var a = angle(from[i] as Number) - (i > 0 ? 1 : 0);
            var b = angle(to[i] as Number) + (i < 4 ? 1 : 0);
            dc.setColor(i == 0 ? grey(1, fg) : slopeColor(from[i] as Number, fg), Graphics.COLOR_TRANSPARENT);
            dc.setPenWidth(p / 3);
            dc.drawArc(c, c, r, Graphics.ARC_CLOCKWISE, a, b);
            if (v != null && v > (from[i] as Number)) {
                var e = angle(v);
                if (e < b) { e = b; }
                if (e < a) {
                    dc.setColor(i == 0 ? grey(2, fg) : slopeColor(from[i] as Number, fg), Graphics.COLOR_TRANSPARENT);
                    dc.setPenWidth(i == 0 ? p / 2 : p); // unter 30° ruhig, darüber kräftig
                    dc.drawArc(c, c, r, Graphics.ARC_CLOCKWISE, a, e);
                }
            }
        }
        dc.setPenWidth(1);
        if (v != null) {
            needle(dc, v, c, r, p, fg);
        }
        Draw.gRim = p * 8 / 5 + 4; // Zeiger und Dreieck ragen nach innen
    }

    // Zeiger am Bogen: Strich in Vordergrundfarbe mit Lücke in Hintergrundfarbe.
    function needle(dc as Dc, v as Number, c as Number, r as Number, p as Number, fg as Number) as Void {
        var a = Math.toRadians(angle(v));
        var ca = Math.cos(a);
        var sa = -Math.sin(a);
        var r0 = r - p * 3 / 4;
        var r1 = r + p / 2;
        for (var k = 0; k < 2; k++) {
            dc.setPenWidth(k == 0 ? p * 3 / 4 : p / 3 + 1);
            dc.setColor(k == 0 ? (fg == Graphics.COLOR_BLACK ? Graphics.COLOR_WHITE : Graphics.COLOR_BLACK) : fg, Graphics.COLOR_TRANSPARENT);
            dc.drawLine(c + (r0 * ca).toNumber(), c + (r0 * sa).toNumber(), c + (r1 * ca).toNumber(), c + (r1 * sa).toNumber());
        }
        dc.setPenWidth(1);
    }

    // Faustregel am Bogen: Dreieck, das von innen auf den Winkel zeigt. Auch sichtbar, wenn der Hang die Strichellinie verdeckt.
    function mark(dc as Dc, limit as Number, fg as Number) as Void {
        var c = dc.getWidth() / 2;
        var p = pen(dc);
        var r1 = c - 4 - p;
        var r0 = r1 - p * 6 / 10;
        var pts = new Array<Array>[3];
        for (var k = 0; k < 3; k++) {
            var a = Math.toRadians(angle(limit) + (k == 0 ? 0 : (k == 1 ? 2.2 : -2.2)));
            var q = k == 0 ? r1 : r0;
            pts[k] = [c + (q * Math.cos(a)).toNumber(), c - (q * Math.sin(a)).toNumber()];
        }
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon(pts as Array<[Numeric, Numeric]>);
    }

    // Schnittpunkt einer Geraden im Winkel deg ab (x0, y0) mit dem Innenkreis.
    function hit(deg as Number, x0 as Number, y0 as Number, c as Number, ri as Number) as Array<Float> {
        var a = Math.toRadians(deg);
        var dx = Math.cos(a);
        var dy = -Math.sin(a);
        var ox = x0 - c;
        var oy = y0 - c;
        var b = ox * dx + oy * dy;
        var t = -b + Math.sqrt(b * b - (ox * ox + oy * oy - ri * ri));
        return [(x0 + t * dx).toFloat(), (y0 + t * dy).toFloat()];
    }

    // Der Hang voraus im echten Winkel: Bergkörper, farbige Kante, Faustregel gestrichelt. x0 = Fußpunkt auf der Linie.
    function hill(dc as Dc, v as Number, limit as Number, x0 as Number, fg as Number) as Void {
        var c = dc.getWidth() / 2;
        var y0 = (dc.getHeight() * LINE).toNumber();
        var ri = dc.getHeight() * 405 / 1000; // Luft zum Bogen, auch bei 50° und mehr
        var top = hit(v > 75 ? 75 : v, x0, y0, c, ri);
        body(dc, top, x0, y0, c, ri, fg);
        if (limit > 0 && (limit - v).abs() > 3) { // näher dran verdeckt sie der Hang, dann zeigt das Dreieck am Bogen die Regel
            dashed(dc, x0, y0, hit(limit, x0, y0, c, ri), fg);
        }
        var w = pen(dc) * 3 / 5;
        if (fg == Graphics.COLOR_BLACK) { // heller Grund: Gelb braucht eine dunkle Kante
            edge(dc, x0, y0, top, w + 3, Graphics.COLOR_BLACK);
        }
        edge(dc, x0, y0, top, w, slopeColor(v, fg));
        // Sauberer Fuß: alles unter der Linie wieder Hintergrund.
        dc.setColor(fg == Graphics.COLOR_BLACK ? Graphics.COLOR_WHITE : Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(x0 - 2 * w, y0 + 1, 4 * w, w + 3);
        if (limit > 0) { mark(dc, limit, fg); }
    }

    function body(dc as Dc, top as Array<Float>, x0 as Number, y0 as Number, c as Number, ri as Number, fg as Number) as Void {
        var a0 = Math.atan2(c - top[1], top[0] - c);
        var a1 = Math.atan2(c - y0, Math.sqrt(ri * ri - (y0 - c) * (y0 - c)));
        var pts = new Array<Array>[10];
        pts[0] = [x0, y0];
        for (var k = 0; k <= 8; k++) {
            var a = a0 + (a1 - a0) * k / 8;
            pts[k + 1] = [c + (ri * Math.cos(a)).toNumber(), c - (ri * Math.sin(a)).toNumber()];
        }
        dc.setColor(grey(0, fg), Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon(pts as Array<[Numeric, Numeric]>);
    }

    function edge(dc as Dc, x0 as Number, y0 as Number, top as Array<Float>, w as Number, col as Number) as Void {
        dc.setColor(col, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(w);
        dc.drawLine(x0, y0, top[0].toNumber(), top[1].toNumber());
        dc.setPenWidth(1);
        dc.fillCircle(x0, y0, w / 2);
        dc.fillCircle(top[0].toNumber(), top[1].toNumber(), w / 2);
    }

    function dashed(dc as Dc, x0 as Number, y0 as Number, e as Array<Float>, fg as Number) as Void {
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(dc.getWidth() >= 360 ? 3 : 2);
        for (var k = 1; k < 12; k++) {
            var t = k / 12.0;
            var u = t + 0.045;
            dc.drawLine((x0 + (e[0] - x0) * t).toNumber(), (y0 + (e[1] - y0) * t).toNumber(), (x0 + (e[0] - x0) * u).toNumber(), (y0 + (e[1] - y0) * u).toNumber());
        }
        dc.setPenWidth(1);
    }

    function line(dc as Dc, fg as Number) as Void {
        var w = dc.getWidth();
        dc.setColor(grey(1, fg), Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(w * 7 / 100, (dc.getHeight() * LINE).toNumber(), w - 2 * (w * 7 / 100), 2);
        Draw.gRim = 2; // unterhalb der Linie gibt es keinen Bogen, der Text darf bis an den Rand
    }

    // Zahl links, Hang rechts daneben.
    function valueAndHill(dc as Dc, v as Number, limit as Number, fg as Number) as Void {
        var w = dc.getWidth();
        hill(dc, v, limit, w * 52 / 100, fg);
        value(dc, w * 295 / 1000, dc.getHeight() * 40 / 100, v, fg);
    }

    // Zahl mit Gradzeichen als Ring, der ganze Block mittig bei x.
    function value(dc as Dc, x as Number, y as Number, v as Number, fg as Number) as Void {
        var f = font(F_NUMBER);
        var t = v.format("%d");
        var tw = dc.getTextWidthInPixels(t, f);
        var h = dc.getHeight();
        var r = h * 22 / 1000;
        var x0 = x - (tw + 2 * r + 4) / 2;
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x0, y, f, t, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.setPenWidth(h * 14 / 1000);
        dc.drawCircle(x0 + tw + r + 4, y - h * 9 / 100, r);
        dc.setPenWidth(1);
        Draw.box(dc, "grad", x0, y - h * 11 / 100, tw + 2 * r + 4, h * 22 / 100);
    }

    // Stufe: Kachel und Name, mittig.
    function level(dc as Dc, lv as Number, name as String, fg as Number) as Void {
        var c = dc.getWidth() / 2;
        var y = dc.getHeight() * 634 / 1000;
        var f = font(F_NAME);
        var tile = dc.getHeight() * 11 / 100;
        var gap = tile / 4;
        var x = c - (tile + gap + dc.getTextWidthInPixels(name, f)) / 2;
        Draw.levelTile(dc, x, y - tile / 2, tile, lv, f);
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, "stufe", x + tile + gap, y, f, name, Graphics.TEXT_JUSTIFY_LEFT);
    }

    // Eine Textzeile, mittig bei Anteil f der Höhe; nimmt die längste Fassung, die passt.
    function row(dc as Dc, label as String, f as Float, cands as Array, col as Number) as Void {
        line1(dc, label, f, cands, col, font(F_TEXT));
    }

    function bold(dc as Dc, label as String, f as Float, cands as Array, col as Number) as Void {
        line1(dc, label, f, cands, col, font(F_BOLD));
    }

    function line1(dc as Dc, label as String, f as Float, cands as Array, col as Number, ft as Graphics.FontType) as Void {
        var y = (dc.getHeight() * f).toNumber();
        dc.setColor(col, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, label, dc.getWidth() / 2, y, ft, Draw.fit(dc, y, ft, cands), Graphics.TEXT_JUSTIFY_CENTER);
    }

    // Titel einer Warnung als gefülltes Schild. Weiß auf Rot, Violett und Dunkelrot, sonst Schwarz.
    function pill(dc as Dc, f as Float, cands as Array, col as Number) as Void {
        var y = (dc.getHeight() * f).toNumber();
        var ft = font(F_BOLD);
        var fh = dc.getFontHeight(ft);
        var s = cands[cands.size() - 1] as String;
        var room = Draw.chordW(dc, y, fh * 9 / 10) - fh * 2 / 3;
        for (var i = cands.size() - 1; i >= 0; i--) {
            if (dc.getTextWidthInPixels(cands[i] as String, ft) <= room) { s = cands[i] as String; }
        }
        var w = dc.getTextWidthInPixels(s, ft) + fh * 2 / 3;
        dc.setColor(col, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(dc.getWidth() / 2 - w / 2, y - fh / 2, w, fh, fh / 2);
        dc.setColor((col == 0xFF0000 || col == 0xAA00FF || col == 0xAA0000) ? Graphics.COLOR_WHITE : Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        dc.drawText(dc.getWidth() / 2, y, ft, s, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        Draw.box(dc, "schild", dc.getWidth() / 2 - w / 2, y - fh * 4 / 10, w, fh * 8 / 10);
    }

    // „Selbst beurteilen“ im Rahmen.
    function judge(dc as Dc, f as Float, fg as Number) as Void {
        var y = (dc.getHeight() * f).toNumber();
        var ft = font(F_BOLD);
        var fh = dc.getFontHeight(ft) * 95 / 100;
        var t = "Selbst beurteilen";
        var w = dc.getTextWidthInPixels(t, ft) + fh;
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        dc.drawRoundedRectangle(dc.getWidth() / 2 - w / 2, y - fh / 2, w, fh, fh / 2);
        dc.setPenWidth(1);
        dc.drawText(dc.getWidth() / 2, y, ft, t, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        Draw.box(dc, "selbst", dc.getWidth() / 2 - w / 2 + fh / 4, y - fh / 2, w - fh / 2, fh);
    }

    // Warndienst ganz unten in den Hinweisen (Namensnennung).
    function source(dc as Dc, fg as Number) as Void {
        if (gSrc.length() > 0) { line1(dc, "quelle", 0.934, [gSrc, shortSrc()], grey(4, fg), font(F_LABEL)); }
    }

    function shortSrc() as String {
        var i = gSrc.find(" · ");
        return i == null ? gSrc : gSrc.substring(0, i) as String;
    }

    // Problem-Zeichen: Schneedecke mit einer Schicht in Warnfarbe.
    function layers(dc as Dc, x as Number, y as Number, s as Number, fg as Number) as Void {
        for (var i = 0; i < 4; i++) {
            dc.setColor(i == 2 ? 0xFF8800 : fg, Graphics.COLOR_TRANSPARENT);
            dc.fillRectangle(x, y - s / 2 + i * s * 28 / 100, s, s * 16 / 100 + 1);
        }
    }

    // Hauptproblem mit Höhe („Altschnee ab 2200 m“), passt es nicht: nur der Name.
    function problem(dc as Dc, b as Dictionary, treelineM as Number, f as Float, fg as Number) as Void {
        var y = (dc.getHeight() * f).toNumber();
        var ft = font(F_TEXT);
        var s = dc.getFontHeight(ft) * 6 / 10;
        var ps = b["p"] as Array;
        var name = "siehe Bericht"; // Dienste ohne Problem-Angabe (Frankreich): nie als „kein Problem“ zeigen
        var full = name;
        if (ps.size() > 0) {
            var p = ps[0] as Dictionary;
            name = Bulletin.problemName(p["t"] as String);
            full = name + elev(p, treelineM);
        }
        var room = Draw.chordW(dc, y, dc.getFontHeight(ft) * 8 / 10) - s * 3 / 2 - 2;
        var t = full;
        if (dc.getTextWidthInPixels(t, ft) > room) { // „Waldgrenze“ ist lang: erst kürzen, die Höhe nur im Notfall weglassen
            var i = full.find("Waldgrenze");
            t = i == null ? name : full.substring(0, i) + "Waldgr.";
            if (dc.getTextWidthInPixels(t, ft) > room) { t = name; }
        }
        var x = dc.getWidth() / 2 - (s * 3 / 2 + dc.getTextWidthInPixels(t, ft)) / 2;
        layers(dc, x, y, s, fg);
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, "problem", x + s * 3 / 2, y, ft, t, Graphics.TEXT_JUSTIFY_LEFT);
    }

    function elev(p as Dictionary, treelineM as Number) as String {
        if (p["lb"] != null) { return " ab " + Bulletin.boundText(p["lb"], treelineM); }
        if (p["ub"] != null) { return " bis " + Bulletin.boundText(p["ub"], treelineM); }
        return "";
    }

    // Kopf beim Laden: neun Felder (eigene Kachel in der Mitte), geladene in Vordergrundfarbe.
    // done = nichts mehr zu laden; fehlen Höhendaten, sind es weniger als neun.
    function loading(dc as Dc, mask as Number, done as Boolean, f as Float, fg as Number) as Void {
        var n = 0;
        for (var k = 0; k < 9; k++) { n += (mask >> k) & 1; }
        var y = (dc.getHeight() * f).toNumber();
        var ft = font(F_TEXT);
        var a = dc.getFontHeight(ft) / 5;
        var s = 3 * a + 4;
        var room = Draw.chordW(dc, y, dc.getFontHeight(ft) * 8 / 10) - s - a - 2;
        var z = n.format("%d") + "/9";
        var t = done ? (n >= 9 ? "Gelände geladen" : "Gelände " + z + " geladen") : "Gelände lädt " + z;
        if (dc.getTextWidthInPixels(t, ft) > room) { ft = font(F_LABEL); } // lieber kleiner als ohne das Wort „Gelände“
        var x = dc.getWidth() / 2 - (s + 2 * a + dc.getTextWidthInPixels(t, ft)) / 2;
        for (var k = 0; k < 9; k++) {
            dc.setColor((mask & (1 << k)) != 0 ? fg : grey(1, fg), Graphics.COLOR_TRANSPARENT);
            dc.fillRectangle(x + (k % 3) * (a + 2), y - s / 2 + (k / 3) * (a + 2), a, a);
        }
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, "laden", x + s + 2 * a, y, ft, t, Graphics.TEXT_JUSTIFY_LEFT);
    }
}

// Bericht im Vollbild: oben der Berg mit den Stufen, unten das Hauptproblem mit Hangrichtungen.
module BulletinView {

    function draw(dc as Dc, b as Dictionary, treelineM as Number) as Void {
        var fg = Graphics.COLOR_WHITE;
        Draw.gRim = 2;
        head(dc, b);
        mountain(dc, b, treelineM);
        Horizon.line(dc, fg);
        problems(dc, b, treelineM);
        Horizon.row(dc, "quelle", 0.83, [Bulletin.sourceText(b), Bulletin.sourceTextShort(b), b["src"]], Horizon.grey(4, fg));
        Horizon.bold(dc, "selbst", 0.897, ["Selbst beurteilen"], fg);
    }

    function head(dc as Dc, b as Dictionary) as Void {
        var nm = b["name"] as String;
        var sn = b["short"] != null ? b["short"] as String : nm;
        Horizon.bold(dc, "kopf", 0.105, [nm, sn], Graphics.COLOR_WHITE);
        var v = Bulletin.validText(b);
        var i = Bulletin.issueText(b);
        Horizon.row(dc, "gilt", 0.18, i.length() > 0 ? ["Ausgabe " + i, i] : (v.length() > 0 ? [v] : [b["day"]]), Horizon.grey(3, Graphics.COLOR_WHITE));
    }

    // Berg links mit den Ziffern, rechts die Wörter. Eine Stufe für alle Höhen: ein ganzer Berg.
    function mountain(dc as Dc, b as Dictionary, treelineM as Number) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var lo = b["lo"] as Number;
        var hi = b["hi"] as Number;
        var border = Bulletin.boundText(b["bd"], treelineM);
        var one = border.length() == 0 || lo == hi;
        var cx = w * 30 / 100;
        var hw = w * 215 / 1000;
        var top = h * 23 / 100;
        var bot = h * 53 / 100;
        var ym = top + (bot - top) * 48 / 100;
        var dx = hw * (ym - top) / (bot - top);
        dc.setColor(Draw.levelColor(hi), Graphics.COLOR_TRANSPARENT);
        if (one) {
            dc.fillPolygon([[cx, top], [cx + hw, bot], [cx - hw, bot]]);
            digit(dc, cx, (top + 2 * bot) / 3, hi, Horizon.font(Horizon.F_NAME));
            words(dc, (top + bot) / 2, hi, "alle Höhen");
        } else {
            dc.fillPolygon([[cx, top], [cx + dx - 1, ym - 2], [cx - dx + 1, ym - 2]]);
            dc.setColor(Draw.levelColor(lo), Graphics.COLOR_TRANSPARENT);
            dc.fillPolygon([[cx - dx - 1, ym + 2], [cx + dx + 1, ym + 2], [cx + hw, bot], [cx - hw, bot]]);
            digit(dc, cx, ym - (ym - top) * 32 / 100, hi, Horizon.font(Horizon.F_WORD));
            digit(dc, cx, (ym + bot) / 2 + 1, lo, Horizon.font(Horizon.F_NAME));
            words(dc, h * 295 / 1000, hi, "über " + border);
            words(dc, h * 460 / 1000, lo, "unter " + border);
        }
        Draw.box(dc, "berg", cx - hw / 2, ym, hw, bot - ym);
    }

    function digit(dc as Dc, x as Number, y as Number, lv as Number, font) as Void {
        dc.setColor(lv == 5 ? Graphics.COLOR_WHITE : Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, y, font, lv.format("%d"), Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    function words(dc as Dc, y as Number, lv as Number, where as String) as Void {
        var x = dc.getWidth() * 545 / 1000;
        var d = dc.getHeight() * 38 / 1000;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, "wort", x, y - d, Horizon.font(Horizon.F_WORD), Bulletin.levelName(lv), Graphics.TEXT_JUSTIFY_LEFT);
        dc.setColor(Horizon.grey(3, Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
        var ft = Horizon.font(Horizon.F_TEXT);
        var room = dc.getWidth() / 2 + Draw.chordW(dc, y + d, dc.getFontHeight(ft)) / 2 - x - dc.getWidth() / 60;
        if (dc.getTextWidthInPixels(where, ft) > room) { ft = Horizon.font(Horizon.F_LABEL); }
        Draw.text(dc, "wo", x, y + d, ft, where, Graphics.TEXT_JUSTIFY_LEFT);
    }

    // Unten: Rose des Hauptproblems, daneben Name und Höhe, darunter ein zweites Problem.
    function problems(dc as Dc, b as Dictionary, treelineM as Number) as Void {
        var ps = b["p"] as Array;
        var n = ps.size();
        // "xx" (Zusatz für alte Fassungen, steht immer am Ende) nur zeigen, wenn der Dienst sonst kein Problem nennt.
        if (n > 1 && "xx".equals((ps[n - 1] as Dictionary)["t"])) { n -= 1; }
        if (n == 0) {
            Horizon.row(dc, "keine", 0.68, ["Probleme: siehe Bericht", "siehe Bericht"], Graphics.COLOR_WHITE);
            return;
        }
        var w = dc.getWidth();
        var h = dc.getHeight();
        var p = ps[0] as Dictionary;
        var lv = (p["ub"] != null && p["lb"] == null) ? b["lo"] as Number : b["hi"] as Number;
        Draw.aspectRose(dc, w * 26 / 100, h * 71 / 100, h * 85 / 1000, p["a"] as Number, Draw.levelColor(lv), Graphics.COLOR_WHITE);
        var x = w * 40 / 100;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, "p1", x, h * 615 / 1000, Horizon.font(Horizon.F_WORD), Bulletin.problemName(p["t"] as String), Graphics.TEXT_JUSTIFY_LEFT);
        var e = Horizon.elev(p, treelineM);
        dc.setColor(Horizon.grey(3, Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, "h1", x, h * 69 / 100, Horizon.font(Horizon.F_TEXT), e.length() > 0 ? e.substring(1, e.length()) : "alle Höhen", Graphics.TEXT_JUSTIFY_LEFT);
        if (n > 1) {
            Draw.text(dc, "p2", x, h * 76 / 100, Horizon.font(Horizon.F_TEXT), "+ " + Bulletin.problemName((ps[1] as Dictionary)["t"] as String), Graphics.TEXT_JUSTIFY_LEFT);
        }
    }
}
