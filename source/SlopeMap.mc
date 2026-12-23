import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;

// Hangneigungskarte um die Position: Raster vom Server, eingefärbt wie die Hangneigungs-Layer
// der Handy-Karten (30/35/40/45°). Zellen unter 30°, die ein steiler Hang oberhalb erreichen kann, grau.
// Blickrichtung oben: dreht mit dem Kompass, N wandert am Rand mit; ohne Richtung Norden oben.
// Position in der Mitte; Maßstab „200 m“ = Abstand Mitte bis Rand.
module SlopeMap {

    const RANGE_M = 200.0; // Kartenradius in Metern
    const SUB = 2;         // Teilzellen je Rasterzelle und Richtung

    function classColor(deg as Number) as Number {
        if (deg >= 45) { return 0xAA00FF; }
        if (deg >= 40) { return 0xFF0000; }
        if (deg >= 35) { return 0xFF8800; }
        if (deg >= 30) { return 0xFFDD00; }
        return -1;
    }

    // Farbcodes je Teilzelle, einmal je Raster und Faustregel berechnet, verteilt über mehrere Aufrufe (Watchdog).
    // Code: 0 nichts, 1..4 = 30/35/40/45°, 5 = Auslauf (grau). Index ((j*n+i)*SUB+b)*SUB+a, b = Nord, a = Ost.
    var gGrid as Array? = null;
    var gLimit as Number = -99;
    var gCodes as ByteArray? = null;
    var gDone as Number = 0;
    var gDrawn as Number = 0; // gezeichnete Zellen im letzten Bild (Modulvariable statt lokal: Stapel knapp)
    const PREP_PER_CALL = 90; // Zellen je Aufruf

    // Rechnet je Aufruf ein Stück weiter; true = Karte fertig.
    function prepare(grid as Array, limit as Number) as Boolean {
        var n = grid[3] as Number;
        if (gGrid != grid || gLimit != limit) {
            gGrid = grid;
            gLimit = limit;
            gCodes = new [n * n * SUB * SUB]b;
            gDone = 0;
        }
        var codes = gCodes as ByteArray;
        var runout = 30; // Grau immer ab 30°: höhere Gefahr darf nie weniger Grau zeigen als niedrigere
        var end = gDone + PREP_PER_CALL;
        if (end > n * n) { end = n * n; }
        for (var k = gDone; k < end; k++) {
            var i = k % n;
            var j = k / n;
            var i1 = i < n - 1 ? i + 1 : i;
            var j1 = j < n - 1 ? j + 1 : j;
            var c = Terrain.cellIJ(grid, i, j);
            var s00 = (c[0] as Number).toFloat();
            var s10 = (Terrain.cellIJ(grid, i1, j)[0] as Number).toFloat();
            var s01 = (Terrain.cellIJ(grid, i, j1)[0] as Number).toFloat();
            var s11 = (Terrain.cellIJ(grid, i1, j1)[0] as Number).toFloat();
            var run = (c[2] as Number) >= runout;
            for (var bb = 0; bb < SUB; bb++) {
                var ty = (bb + 0.5) / SUB - 0.5;
                if (ty < 0) { ty = 0.0; }
                for (var aa = 0; aa < SUB; aa++) {
                    var tx = (aa + 0.5) / SUB - 0.5;
                    if (tx < 0) { tx = 0.0; }
                    var v = ((s00 * (1 - tx) + s10 * tx) * (1 - ty) + (s01 * (1 - tx) + s11 * tx) * ty + 0.5).toNumber();
                    var code = v >= 45 ? 4 : (v >= 40 ? 3 : (v >= 35 ? 2 : (v >= 30 ? 1 : (run ? 5 : 0))));
                    codes[(k * SUB + bb) * SUB + aa] = code;
                }
            }
        }
        gDone = end;
        return gDone >= n * n;
    }

    // Karte über das ganze runde Display, Rand = RANGE_M. Grund: flach dunkel bzw. hell, Auslauf unter Steilhängen grau.
    function draw(dc as Graphics.Dc, grid as Array, pos as Array, heading as Float?, fg as Number, limit as Number) as Void {
        var c = dc.getWidth() / 2;
        prepare(grid, limit);
        dc.setColor(fg == Graphics.COLOR_BLACK ? Graphics.COLOR_LT_GRAY : (Horizon.amoled() ? 0x20252C : Graphics.COLOR_BLACK), Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(c, c, c);
        cells(dc, grid, pos, heading, c, c, c, fg);
        var th = heading != null ? heading as Float : 0.0;
        ring(dc, c, Math.sin(th) < -0.7 ? -1 : 1, fg);
        // Leere Karte (flaches Gelände) nicht wie einen Fehler aussehen lassen.
        if (gDrawn == 0 && gDone >= (grid[3] as Number) * (grid[3] as Number)) {
            dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
            dc.drawText(c, c * 135 / 100, Horizon.font(Horizon.F_BOLD), "kein Hang ab 30°", Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        }
        north(dc, c, th, fg);
        drawMe(dc, c, c, c / 9, heading != null ? 0.0 : null, fg);
    }

    // Maßstab: Kreis bei 100 m mit Schild rechts (side 1) oder links (-1), wo Norden nicht im Weg ist.
    function ring(dc as Graphics.Dc, c as Number, side as Number, fg as Number) as Void {
        var bg = fg == Graphics.COLOR_BLACK ? Graphics.COLOR_WHITE : Graphics.COLOR_BLACK;
        var font = Horizon.font(Horizon.F_BOLD);
        dc.setPenWidth(5);
        dc.setColor(bg, Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(c, c, c / 2);
        dc.setPenWidth(2);
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(c, c, c / 2);
        dc.setPenWidth(1);
        label(dc, c + side * c / 2, c, "100 m", font, fg, bg);
    }

    function label(dc as Graphics.Dc, x as Number, y as Number, s as String, font, fg as Number, bg as Number) as Void {
        var fh = dc.getFontHeight(font) * 9 / 10;
        var w = dc.getTextWidthInPixels(s, font) + fh / 2;
        if (w < fh) { w = fh; }
        dc.setColor(bg, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(x - w / 2, y - fh / 2, w, fh, fh / 2);
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        if (fg == Graphics.COLOR_BLACK) { dc.drawRoundedRectangle(x - w / 2, y - fh / 2, w, fh, fh / 2); }
        dc.drawText(x, y, font, s, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    // Norden wandert auf dem 100-m-Kreis mit, dort verdeckt ihn weder Kopf noch Fuß.
    function north(dc as Graphics.Dc, c as Number, th as Float, fg as Number) as Void {
        var r = c / 2;
        label(dc, c - (r * Math.sin(th)).toNumber(), c - (r * Math.cos(th)).toNumber(), "N", Horizon.font(Horizon.F_BOLD), fg, fg == Graphics.COLOR_BLACK ? Graphics.COLOR_WHITE : Graphics.COLOR_BLACK);
    }

    // Fuß: Legende und Quellen auf ruhigem Grund.
    function foot(dc as Graphics.Dc, src as String, fg as Number) as Void {
        var h = dc.getHeight();
        var y = h * 775 / 1000;
        dc.setColor(fg == Graphics.COLOR_BLACK ? Graphics.COLOR_WHITE : Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(0, y, h, h - y);
        legend(dc, h / 2, h * 813 / 1000, fg);
        runoutLegend(dc, h * 932 / 1000, fg);
        Horizon.line1(dc, "quelle", 0.873, src.length() > 0 ? [src + " · Copernicus", "Copernicus"] : ["Copernicus"], Horizon.grey(4, fg), Horizon.font(Horizon.F_LABEL));
    }

    // Graue Fläche: Ein steiler Hang oberhalb kann bis hierher reichen.
    function runoutLegend(dc as Graphics.Dc, y as Number, fg as Number) as Void {
        var font = Horizon.font(Horizon.F_LABEL);
        var t = "Hang oberhalb";
        var sq = dc.getFontHeight(font) * 55 / 100;
        var w = sq * 3 / 2 + dc.getTextWidthInPixels(t, font);
        var x = dc.getWidth() / 2 - w / 2;
        dc.setColor(runoutColor(), Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(x, y - sq / 2, sq, sq);
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, "auslauf", x + sq * 3 / 2, y, font, t, Graphics.TEXT_JUSTIFY_LEFT);
    }

    function runoutColor() as Number {
        return Horizon.amoled() ? 0x68727F : Graphics.COLOR_DK_GRAY;
    }

    // Farbige Teilzellen, gedreht (eigene Funktion: Stapel des Datenfelds ist knapp).
    function cells(dc as Graphics.Dc, grid as Array, pos as Array, heading as Float?,
                   cx as Number, cy as Number, r as Number, fg as Number) as Void {
        var codes = gCodes as ByteArray;
        gDrawn = 0;
        var lat = pos[0] as Double;
        var lon = pos[1] as Double;
        var o = Terrain.offset(grid, lat, lon);
        var e = o[0] as Float;
        var nn = o[1] as Float;
        var step = (grid[2] as Number).toFloat();
        var n = grid[3] as Number;
        var h = n / 2;
        var sc = r.toFloat() / RANGE_M;
        var grey = runoutColor();
        var cols = [0, 0xFFDD00, 0xFF8800, 0xFF0000, 0xAA00FF, grey];
        var th = heading != null ? heading as Float : 0.0;
        var cth = Math.cos(th).toFloat();
        var sth = Math.sin(th).toFloat();
        var ssc = step * sc;
        var cs = (ssc * 1.42 / SUB).toNumber() + 1; // Teilzelle; x1,42 deckt die Lücken gedrehter Quadrate
        var cf = (ssc * 1.42).toNumber() + 1;      // ganze Zelle
        var half = cs / 2;
        var halfF = cf / 2;
        var r2 = (r + cs) * (r + cs); // über den Rand hinaus: das runde Display schneidet sauber ab
        var lim2 = (r + ssc) * (r + ssc);
        // Teilzellen-Versatz zur Zellmitte, gedreht, in Pixeln: [ox, oy] je (b, a)
        var offs = new Array<Array>[SUB * SUB];
        for (var bb = 0; bb < SUB; bb++) {
            for (var aa = 0; aa < SUB; aa++) {
                var de = ((aa + 0.5) / SUB - 0.5) * ssc;
                var dn = ((bb + 0.5) / SUB - 0.5) * ssc;
                offs[bb * SUB + aa] = [(de * cth - dn * sth).toNumber(), -(de * sth + dn * cth).toNumber()];
            }
        }
        var span = (RANGE_M / step).toNumber() + 2;
        var ic = h + (e / step).toNumber();
        var jc = h + (nn / step).toNumber();
        var ia = ic - span < 0 ? 0 : ic - span;
        var ib = ic + span > n - 1 ? n - 1 : ic + span;
        var ja = jc - span < 0 ? 0 : jc - span;
        var jb = jc + span > n - 1 ? n - 1 : jc + span;
        var last = gDone;
        var ss = SUB * SUB;
        for (var j = ja; j <= jb; j++) {
            var dn0 = (j - h) * step - nn;
            for (var i = ia; i <= ib; i++) {
                var k = j * n + i;
                if (k >= last) {
                    continue; // noch nicht vorberechnet
                }
                var de0 = (i - h) * step - e;
                var x0 = (de0 * cth - dn0 * sth) * sc;
                var y0 = (de0 * sth + dn0 * cth) * sc;
                if (x0 * x0 + y0 * y0 > lim2) {
                    continue;
                }
                var x = cx + x0.toNumber();
                var y = cy - y0.toNumber();
                var base = k * ss;
                var c0 = codes[base];
                var same = true;
                for (var t = 1; t < ss; t++) {
                    if (codes[base + t] != c0) { same = false; break; }
                }
                if (same) {
                    if (c0 == 0 || (x - cx) * (x - cx) + (y - cy) * (y - cy) > (r + cf) * (r + cf)) {
                        if (c0 == 0) { continue; }
                    } else {
                        dc.setColor(cols[c0] as Number, Graphics.COLOR_TRANSPARENT);
                        dc.fillRectangle(x - halfF, y - halfF, cf, cf);
                        gDrawn += 1;
                        continue;
                    }
                }
                for (var t = 0; t < ss; t++) {
                    var cd = codes[base + t];
                    if (cd == 0) { continue; }
                    var of = offs[t] as Array;
                    var xs = x + (of[0] as Number);
                    var ys = y + (of[1] as Number);
                    if ((xs - cx) * (xs - cx) + (ys - cy) * (ys - cy) > r2) { continue; }
                    dc.setColor(cols[cd] as Number, Graphics.COLOR_TRANSPARENT);
                    dc.fillRectangle(xs - half, ys - half, cs, cs);
                    gDrawn += 1;
                }
            }
        }
    }

    // Position: Pfeil in Laufrichtung, ohne Richtung ein Punkt. Mit Rand in Gegenfarbe, damit er auf jeder Farbe steht.
    function drawMe(dc as Graphics.Dc, cx as Number, cy as Number, s as Number, heading as Float?, fg as Number) as Void {
        var bg = fg == Graphics.COLOR_BLACK ? Graphics.COLOR_WHITE : Graphics.COLOR_BLACK;
        if (heading == null) {
            dc.setColor(bg, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(cx, cy, s / 2 + 2);
            dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(cx, cy, s / 2);
            return;
        }
        var pts = [[0.0, -1.0], [0.6, 0.8], [0.0, 0.4], [-0.6, 0.8]];
        var sn = Math.sin(heading);
        var cn = Math.cos(heading);
        var poly = [];
        var big = [];
        for (var k = 0; k < 4; k++) {
            var px = (pts[k] as Array)[0] as Float;
            var py = (pts[k] as Array)[1] as Float;
            var rx = px * cn - py * sn;
            var ry = px * sn + py * cn;
            poly.add([cx + (rx * s).toNumber(), cy + (ry * s).toNumber()]);
            big.add([cx + (rx * (s + 3)).toNumber(), cy + (ry * (s + 3)).toNumber()]);
        }
        dc.setColor(bg, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon(big);
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon(poly);
    }

    // Legende: vier Farbfelder mit Gradzahlen, mittig bei y.
    function legend(dc as Graphics.Dc, cx as Number, y as Number, fg as Number) as Void {
        var font = Horizon.font(Horizon.F_BOLD);
        var vals = [30, 35, 40, 45];
        var sq = dc.getFontHeight(font) / 2;
        var gap = sq / 2;
        var tw = dc.getTextWidthInPixels("45°", font);
        var item = sq + gap / 2 + tw;
        var total = 4 * item + 3 * gap;
        var x = cx - total / 2;
        for (var k = 0; k < 4; k++) {
            dc.setColor(classColor(vals[k] as Number), Graphics.COLOR_TRANSPARENT);
            dc.fillRectangle(x, y - sq / 2, sq, sq);
            dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
            if (fg == Graphics.COLOR_BLACK) { dc.drawRectangle(x, y - sq / 2, sq, sq); }
            dc.drawText(x + sq + gap / 2, y, font, (vals[k] as Number).format("%d") + "°", Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
            x += item + gap;
        }
        Draw.box(dc, "legende", cx - total / 2, y - dc.getFontHeight(font) * 4 / 10, total, dc.getFontHeight(font) * 8 / 10);
    }
}
