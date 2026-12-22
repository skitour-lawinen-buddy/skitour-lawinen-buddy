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

    // Farbiger Ring am Rand: obere Hälfte Stufe oben, untere Hälfte Stufe unten (gleiche Stufe = ganzer Ring).
    // Kleine Lücken bei 3 und 9 Uhr trennen die Hälften. Gezeichnet außerhalb der Prüfrechtecke (gRim hält Abstand).
    function rim(dc as Dc, top as Number, bottom as Number) as Void {
        var W = dc.getWidth();
        var H = dc.getHeight();
        // 2 px vom Rand eingerückt, damit die Lünette ihn nicht anschneidet; einfarbig ohne Lücken.
        var pen = W >= 400 ? 6 : 4;
        var r = (W < H ? W : H) / 2 - 2 - pen / 2;
        dc.setPenWidth(pen);
        dc.setColor(levelColor(top), Graphics.COLOR_TRANSPARENT);
        if (top == bottom) {
            dc.drawCircle(W / 2, H / 2, r);
        } else {
            dc.drawArc(W / 2, H / 2, r, Graphics.ARC_COUNTER_CLOCKWISE, 4, 176);
            dc.setColor(levelColor(bottom), Graphics.COLOR_TRANSPARENT);
            dc.drawArc(W / 2, H / 2, r, Graphics.ARC_COUNTER_CLOCKWISE, 184, 356);
        }
        dc.setPenWidth(1);
        gRim = pen + 4;
    }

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

    // Berg-Piktogramm: unterer Teil in der Farbe unter der Grenze, oberer Teil darüber.
    function mountain(dc as Dc, cx as Number, top as Number, bottom as Number, halfW as Number, lo as Number, hi as Number, fg as Number) as Void {
        var ym = top + (bottom - top) * 45 / 100;
        var dx = halfW * (ym - top) / (bottom - top);
        dc.setColor(levelColor(hi), Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon([[cx, top], [cx + dx, ym], [cx - dx, ym]]);
        dc.setColor(levelColor(lo), Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon([[cx - dx, ym], [cx + dx, ym], [cx + halfW, bottom], [cx - halfW, bottom]]);
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        dc.drawLine(cx, top, cx + halfW, bottom);
        dc.drawLine(cx + halfW, bottom, cx - halfW, bottom);
        dc.drawLine(cx - halfW, bottom, cx, top);
        if (lo != hi) {
            dc.drawLine(cx - dx, ym, cx + dx, ym);
        }
        dc.setPenWidth(1);
        box(dc, "berg", cx - halfW, top, 2 * halfW, bottom - top);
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
        // Erst alle Füllungen, dann alle Linien: sonst übermalt ein späterer Sektor die Speiche des früheren.
        var pts = new [9];
        for (var i = 0; i <= 8; i++) {
            var a = Math.toRadians(i * 45 - 22.5 - 90);
            pts[i] = [cx + (r * Math.cos(a)).toNumber(), cy + (r * Math.sin(a)).toNumber()];
        }
        dc.setColor(fill, Graphics.COLOR_TRANSPARENT);
        for (var i = 0; i < 8; i++) {
            if ((mask & (1 << i)) != 0) {
                dc.fillPolygon([[cx, cy], pts[i], pts[i + 1]]);
            }
        }
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        for (var i = 0; i < 8; i++) {
            dc.drawLine(cx, cy, pts[i][0], pts[i][1]);
            dc.drawLine(pts[i][0], pts[i][1], pts[i + 1][0], pts[i + 1][1]);
        }
        dc.setPenWidth(1);
        // Nordmarke: kleines Dreieck direkt auf der oberen Kante.
        var t = r / 4;
        var ny = pts[0][1];
        dc.fillPolygon([[cx, ny - t - 2], [cx - t * 2 / 3, ny - 1], [cx + t * 2 / 3, ny - 1]]);
        box(dc, "rose", cx - r, ny - t - 2, 2 * r, cy + r - ny + t + 2);
    }

    // Problem-Chip: Rahmen mit Text, Breite w (0 = nach Text), gibt die Breite zurück.
    function chip(dc as Dc, cx as Number, cy as Number, text as String, fg as Number, w as Number) as Number {
        var font = Graphics.FONT_XTINY;
        var th = dc.getFontHeight(font);
        if (w == 0) {
            w = dc.getTextWidthInPixels(text, font) + th;
        }
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        dc.drawRoundedRectangle(cx - w / 2, cy - th / 2 - 1, w, th + 2, th / 2);
        dc.setPenWidth(1);
        dc.drawText(cx, cy, font, text, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        box(dc, "chip " + text, cx - w / 2, cy - th / 2 - 1, w, th + 2);
        return w;
    }

    // Lawinenbericht im Vollbild (Kopf, Höhenstufen, Probleme, Rose der Hauptgefahr, Quelle).
    // Alle Zeilen werden aus gemessenen Textbreiten um die Mitte gelegt, damit nichts über den runden Rand läuft.
    function bulletin(dc as Dc, b as Dictionary, treelineM as Number, fg as Number, showSource as Boolean) as Void {
        // In Teilen gezeichnet: jeder Teil hält nur seine eigenen Variablen auf dem knappen Stapel.
        bulletinHead(dc, b, fg);
        bulletinLevels(dc, b, treelineM, fg);
        bulletinProblems(dc, b, fg);
        bulletinRose(dc, b, treelineM, fg);
        if (showSource) {
            var h = dc.getHeight();
            var valid = Bulletin.validText(b);
            if (valid.length() > 0) {
                var vy = (h * 0.69).toNumber();
                dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
                text(dc, "gilt", dc.getWidth() / 2, vy, Graphics.FONT_XTINY, fit(dc, vy, Graphics.FONT_XTINY, [valid]), Graphics.TEXT_JUSTIFY_CENTER);
            }
            var sy = (h * 0.84).toNumber();
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            text(dc, "quelle", dc.getWidth() / 2, sy, Graphics.FONT_XTINY, fit(dc, sy, Graphics.FONT_XTINY, [Bulletin.sourceText(b), Bulletin.sourceTextShort(b), b["src"]]), Graphics.TEXT_JUSTIFY_CENTER);
        }
    }

    // Kopf "Region · Datum": das Datum sagt, ob der Bericht gilt. Zu lang: Kurzname, dann Kurzname gekürzt.
    function bulletinHead(dc as Dc, b as Dictionary, fg as Number) as Void {
        var small = Graphics.FONT_XTINY;
        var hy = (dc.getHeight() * 0.14).toNumber() + gRim / 2;
        gFontX = dc.getFontHeight(small);
        var day = " · " + b["day"];
        var nm = b["name"] as String;
        var sn = b["short"] != null ? b["short"] as String : nm;
        var head = fit(dc, hy, small, [nm + day, sn + day, sn + " " + b["day"]]);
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

    // Kachelgröße der Höhenstufen, auch für Abstände der anderen Teile.
    function levelTileSize(dc as Dc) as Number {
        var tile = dc.getFontHeight(Graphics.FONT_SMALL);
        var cap = (dc.getHeight() * 0.085).toNumber();
        return tile > cap ? cap : tile;
    }

    // Höhenstufen: Berg, Kacheln, Grenztexte; Block mittig. Eine Stufe für alle Höhen: eine Kachel mittig.
    function bulletinLevels(dc as Dc, b as Dictionary, treelineM as Number, fg as Number) as Void {
        var h = dc.getHeight();
        var small = Graphics.FONT_XTINY;
        var lo = b["lo"] as Number;
        var hi = b["hi"] as Number;
        var border = Bulletin.boundText(b["bd"], treelineM);
        var tile = levelTileSize(dc);
        var gap = tile / 3;
        var y1 = (h * 0.235).toNumber();
        var y2 = (h * 0.335).toNumber();
        var single = border.length() == 0 || lo == hi;
        var labHi = "über " + border;
        var labLo = single ? "alle Höhen" : "unter " + border;
        var labW = dc.getTextWidthInPixels(labLo, small);
        if (!single && dc.getTextWidthInPixels(labHi, small) > labW) {
            labW = dc.getTextWidthInPixels(labHi, small);
        }
        var x0 = dc.getWidth() / 2 - (2 * tile + gap + tile + gap + labW) / 2;
        mountain(dc, x0 + tile, y1 - tile / 2, y2 + tile / 2, tile, lo, hi, fg);
        var tx = x0 + 2 * tile + gap;
        if (single) {
            var ym = (y1 + y2) / 2;
            levelTile(dc, tx, ym - tile / 2, tile, hi, Graphics.FONT_SMALL);
            dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
            text(dc, "alle", tx + tile + gap, ym, small, labLo, Graphics.TEXT_JUSTIFY_LEFT);
            return;
        }
        levelTile(dc, tx, y1 - tile / 2, tile, hi, Graphics.FONT_SMALL);
        levelTile(dc, tx, y2 - tile / 2, tile, lo, Graphics.FONT_SMALL);
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        text(dc, "über", tx + tile + gap, y1, small, labHi, Graphics.TEXT_JUSTIFY_LEFT);
        text(dc, "unter", tx + tile + gap, y2, small, labLo, Graphics.TEXT_JUSTIFY_LEFT);
    }

    // Probleme als Chips, höchstens zwei, nebeneinander mittig; ohne Problem ein Satz.
    function bulletinProblems(dc as Dc, b as Dictionary, fg as Number) as Void {
        var h = dc.getHeight();
        var small = Graphics.FONT_XTINY;
        var ps = b["p"] as Array;
        var n = ps.size();
        // "xx" (Zusatz für alte Fassungen, steht immer am Ende) nur zeigen, wenn der Dienst sonst kein Problem nennt.
        if (n > 1 && "xx".equals((ps[n - 1] as Dictionary)["t"])) { n -= 1; }
        if (n > 2) { n = 2; }
        if (n == 0) {
            var ny = (h * 0.52).toNumber();
            dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
            text(dc, "keine", dc.getWidth() / 2, ny, small, fit(dc, ny, small, ["Probleme: siehe Bericht", "siehe Bericht"]), Graphics.TEXT_JUSTIFY_CENTER);
            return;
        }
        // Zwei Chips gleich breit und spiegelbildlich zur Mitte.
        var gap = levelTileSize(dc) / 3;
        var th = dc.getFontHeight(small);
        var names = [] as Array<String>;
        var cw = 0;
        for (var i = 0; i < n; i++) {
            names.add(Bulletin.problemName((ps[i] as Dictionary)["t"] as String));
            var wi = dc.getTextWidthInPixels(names[i], small) + th * 3 / 4; // schmaler Rand: zwei lange Namen passen in den Kreis
            if (wi > cw) { cw = wi; }
        }
        var cx = dc.getWidth() / 2;
        var cy = (h * 0.445).toNumber();
        if (n == 1) {
            chip(dc, cx, cy, names[0], fg, 0);
            return;
        }
        chip(dc, cx - gap / 2 - cw / 2, cy, names[0], fg, cw);
        chip(dc, cx + gap / 2 + cw / 2, cy, names[1], fg, cw);
    }

    // Hauptproblem: Exposition und Höhe, Paar mittig.
    function bulletinRose(dc as Dc, b as Dictionary, treelineM as Number, fg as Number) as Void {
        var ps = b["p"] as Array;
        if (ps.size() == 0) {
            return;
        }
        var h = dc.getHeight();
        var small = Graphics.FONT_XTINY;
        var p0 = ps[0] as Dictionary;
        var r = (h * 0.065).toNumber();
        var ry = (h * (Bulletin.validText(b).length() > 0 ? 0.58 : 0.6)).toNumber(); // Platz für die Gültigkeit
        var gap = levelTileSize(dc) / 3;
        var elev = "alle Höhen";
        if (p0["lb"] != null) {
            elev = "ab " + Bulletin.boundText(p0["lb"], treelineM);
        } else if (p0["ub"] != null) {
            elev = "bis " + Bulletin.boundText(p0["ub"], treelineM);
        }
        var x = dc.getWidth() / 2 - (2 * r + gap + dc.getTextWidthInPixels(elev, small)) / 2;
        // Farbe der Stufe im genannten Höhenband: nur "bis" = unten, sonst oben.
        var lv = (p0["ub"] != null && p0["lb"] == null) ? b["lo"] as Number : b["hi"] as Number;
        aspectRose(dc, x + r, ry, r, p0["a"] as Number, levelColor(lv), fg);
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        text(dc, "höhe", x + 2 * r + gap, ry, small, elev, Graphics.TEXT_JUSTIFY_LEFT);
    }

    // Grad-Wert mit großer Ziffer (FONT_NUMBER kann nur Ziffern) und kleinem Gradzeichen.
    function degrees(dc as Dc, cx as Number, cy as Number, value as Number, font, fg as Number) as Void {
        var s = value.format("%d");
        var tw = dc.getTextWidthInPixels(s, font);
        var fh = dc.getFontHeight(font);
        // Gradzeichen als Kreis oben rechts an den Ziffern (Ziffernhöhe ~ halbe Fonthöhe).
        var r = fh / 16 + 1;
        var ring = 3 + 2 * r + 2;
        // Ganzer Block (Ziffern + Ring) mittig, nicht nur die Ziffern.
        var x0 = cx - (tw + ring) / 2;
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x0, cy, font, s, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.setPenWidth(r > 3 ? 3 : 2);
        dc.drawCircle(x0 + tw + 3 + r, cy - fh / 4 + r, r);
        dc.setPenWidth(1);
        // Ziffern füllen bei Zahlen-Fonts nur gut die halbe Fonthöhe (am Bild gemessen, s. docs ScreenLab).
        box(dc, "grad", x0, cy - fh * 3 / 10, tw + ring, fh * 6 / 10);
        gFontN = fh;
    }
}
