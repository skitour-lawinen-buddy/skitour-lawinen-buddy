import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;

// Zeichenbausteine für Bericht und Hinweise. Maße auf 260 px Breite entworfen, Faktor sc skaliert.
module Draw {

    // Screen-Prüfung (ScreenLab R1/R2) in Test-Builds: jeder Baustein meldet sein Rechteck. R1 = Ecke außerhalb des
    // runden Sichtbereichs (Radius minus Rand), R2 = zwei Rechtecke überdecken sich. Textrechteck: gemessene Breite,
    // Höhe 0.8 der Fonthöhe (Garmin-Fonts haben oben/unten Luft). Ergebnis als Logzeilen "LAYOUT ...".
    var gBoxes as Array = [];
    var gFails as Array = [];
    var gFontX as Number = 0;
    var gFontN as Number = 0;
    // Demo-Modus (Hinweise zeigen dann auch "DEMO") und heller Grund (Kacheln bekommen einen Rand).
    var gDemo as Boolean = false;
    var gLight as Boolean = false;
    // Zusätzlicher Rand in px, wenn ein farbiger Ring am Display-Rand liegt (Hinweise).
    var gRim as Number = 0;

    var gDcW as Number = 0;
    var gDcH as Number = 0;

    function checkBegin() as Void {
        gRim = 0;
        gBoxes = [];
        gFails = [];
    }

    function box(dc as Dc, label as String, x as Number, y as Number, w as Number, h as Number) as Void {
        if (DEBUG_SCREEN == 0) {
            return;
        }
        var W = dc.getWidth();
        var H = dc.getHeight();
        gDcW = W;
        gDcH = H;
        var m = (W >= 400 ? 4 : 2) + gRim;
        var r = (W < H ? W : H) / 2 - m;
        var cs = [[x, y], [x + w, y], [x, y + h], [x + w, y + h]];
        for (var i = 0; i < 4; i++) {
            var dx = cs[i][0] - W / 2;
            var dy = cs[i][1] - H / 2;
            if (dx * dx + dy * dy > r * r) {
                gFails.add("R1 " + label);
                break;
            }
        }
        for (var i = 0; i < gBoxes.size(); i++) {
            var o = gBoxes[i] as Array;
            if (x < o[1] + o[3] && o[1] < x + w && y < o[2] + o[4] && o[2] < y + h) {
                gFails.add("R2 " + label + " x " + o[0]);
            }
        }
        gBoxes.add([label, x, y, w, h]);
    }

    function checkEnd(screen as String) as Void {
        if (DEBUG_SCREEN == 0) {
            return;
        }
        System.println("LAYOUT font xtiny=" + gFontX + " number=" + gFontN + " dc=" + gDcW + "x" + gDcH);
        System.println("LAYOUT screen=" + screen + " case=" + DEBUG_CASE + " boxes=" + gBoxes.size() + " fails=" + gFails.size());
        for (var i = 0; i < gFails.size(); i++) {
            System.println("LAYOUT FAIL " + gFails[i]);
        }
    }

    // Nutzbare Breite einer Zeile der Höhe hh bei y auf dem runden Display (Sehne minus Rand).
    function chordW(dc as Dc, y as Number, hh as Number) as Number {
        var W = dc.getWidth();
        var H = dc.getHeight();
        var r = (W < H ? W : H) / 2 - (W >= 400 ? 4 : 2) - gRim;
        var dy = (y - hh / 2 - H / 2).abs();
        var dy2 = (y - hh / 2 + hh - H / 2).abs(); // wie box(): Unterkante y - hh/2 + hh
        if (dy2 > dy) { dy = dy2; }
        if (dy >= r) { return 0; }
        return (2 * Math.sqrt(r * r - dy * dy)).toNumber();
    }

    // Erster Kandidat, der bei y in die Sehne passt; sonst der letzte, hinten mit "…" gekürzt.
    function fit(dc as Dc, y as Number, font, cands as Array) as String {
        var maxW = chordW(dc, y, dc.getFontHeight(font) * 8 / 10) - 2; // 2 px gegen Rundung
        for (var i = 0; i < cands.size(); i++) {
            if (dc.getTextWidthInPixels(cands[i] as String, font) <= maxW) {
                return cands[i] as String;
            }
        }
        var s = cands[cands.size() - 1] as String;
        while (s.length() > 1 && dc.getTextWidthInPixels(s + "…", font) > maxW) {
            s = s.substring(0, s.length() - 1);
        }
        return s + "…";
    }

    // Text vertikal mittig an y zeichnen und fürs Prüfen melden.
    function text(dc as Dc, label as String, x as Number, y as Number, font, s as String, just as Number) as Void {
        var tw = dc.getTextWidthInPixels(s, font);
        var gh = dc.getFontHeight(font) * 8 / 10;
        var bx = x;
        if ((just & Graphics.TEXT_JUSTIFY_CENTER) != 0) {
            bx = x - tw / 2;
        } else if ((just & Graphics.TEXT_JUSTIFY_RIGHT) != 0) {
            bx = x - tw;
        }
        dc.drawText(x, y, font, s, just | Graphics.TEXT_JUSTIFY_VCENTER);
        if (s.length() > 0) {
            box(dc, label, bx, y - gh / 2, tw, gh);
        }
    }

    // EAWS-Farben der Gefahrenstufen 1–5.
    function levelColor(level as Number) as Number {
        if (level == 1) { return 0xCCFF66; }
        if (level == 2) { return 0xFFFF00; }
        if (level == 3) { return 0xFF9900; }
        if (level == 4) { return 0xFF0000; }
        if (level == 5) { return 0xAA0000; }
        return 0xAAAAAA;
    }

    // Stufen-Kachel: farbiges Feld mit Ziffer, schwarze Schrift (auf allen Stufenfarben lesbar).
    function levelTile(dc as Dc, x as Number, y as Number, s as Number, level as Number, font) as Void {
        dc.setColor(levelColor(level), Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(x, y, s, s, s / 6);
        if (gLight) {
            // Gelb und Hellgrün verschwinden auf Weiß: dünner dunkler Rand hält die Form.
            dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
            dc.drawRoundedRectangle(x, y, s, s, s / 6);
        }
        dc.setColor(level == 5 ? Graphics.COLOR_WHITE : Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x + s / 2, y + s / 2, font, level > 0 ? level.format("%d") : "–", Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        box(dc, "kachel" + level, x, y, s, s);
    }

    // Expositionsrose: 8 Sektoren, betroffene gefüllt. Norden oben.
    function aspectRose(dc as Dc, cx as Number, cy as Number, r as Number, mask as Number, fill as Number, fg as Number) as Void {
        dc.setColor(Horizon.grey(0, fg), Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(cx, cy, r);
        for (var i = 0; i < 8; i++) {
            if ((mask & (1 << i)) != 0) { sector(dc, cx, cy, r, i, fill); }
        }
        dc.setColor(fg == Graphics.COLOR_BLACK ? Graphics.COLOR_WHITE : Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        for (var i = 0; i < 8; i++) {
            var a = Math.toRadians(i * 45 - 22.5);
            dc.drawLine(cx, cy, cx + (r * Math.cos(a)).toNumber(), cy + (r * Math.sin(a)).toNumber());
        }
        dc.setColor(Horizon.grey(3, fg), Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(cx, cy, r);
        dc.setPenWidth(1);
        var f = Horizon.font(Horizon.F_LABEL);
        var fh = dc.getFontHeight(f) * 8 / 10;
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, cy - r - fh / 2, f, "N", Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        box(dc, "rose", cx - r, cy - r, 2 * r, 2 * r);
    }

    // Achtel der Rose, 0 = Nord, im Uhrzeigersinn.
    function sector(dc as Dc, cx as Number, cy as Number, r as Number, i as Number, fill as Number) as Void {
        var pts = [[cx, cy]] as Array<Array>;
        for (var k = 0; k <= 4; k++) {
            var a = Math.toRadians(i * 45 - 112.5 + k * 11.25);
            pts.add([cx + (r * Math.cos(a)).toNumber(), cy + (r * Math.sin(a)).toNumber()]);
        }
        dc.setColor(fill, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon(pts as Array<[Numeric, Numeric]>);
    }

    // Kopf "Region · Datum": das Datum sagt, ob der Bericht gilt. Zu lang: Kurzname, dann Kurzname gekürzt.
    function bulletinHead(dc as Dc, b as Dictionary, fg as Number, small as FontType, f as Float) as Void {
        var hy = (dc.getHeight() * f).toNumber();
        gFontX = dc.getFontHeight(small);
        var day = " · " + b["day"];
        var nm = b["name"] as String;
        var sn = b["short"] != null ? b["short"] as String : nm;
        var head = fit(dc, hy, small, [nm + day, sn + day]);
        if (head.find("…") != null) { // lieber kleiner als gekürzt
            small = Horizon.font(Horizon.F_LABEL);
            gFontX = dc.getFontHeight(small);
            day = " " + b["day"];
            head = fit(dc, hy, small, [sn + day]);
        }
        if (head.find("…") != null) {
            var maxW = chordW(dc, hy, gFontX * 8 / 10) - 2 - dc.getTextWidthInPixels("…" + day, small);
            while (sn.length() > 1 && dc.getTextWidthInPixels(sn, small) > maxW) {
                sn = sn.substring(0, sn.length() - 1);
            }
            head = sn + "…" + day;
        }
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        text(dc, "kopf", dc.getWidth() / 2, hy, small, head, Graphics.TEXT_JUSTIFY_CENTER);
    }

}
