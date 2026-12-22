import Toybox.Lang;
import Toybox.Math;
import Toybox.StringUtil;

// Hangneigung an der Position und voraus. Echt: Raster vom Server (server/terrain.py, Copernicus DEM, 25 m),
// v1: 2 Byte je Zelle (Neigung+48, Exposition+48 oder "-"), v2: zusätzlich steilster Hang oberhalb (+48).
// Zeilen Süd->Nord, Spalten West->Ost, Mitte = Abfrageort.
// Demo: Kurve, die einen Aufstieg mit einer zu steilen Stelle nachstellt.
module Terrain {

    const M_PER_DEG = 111320.0;
    const AHEAD_M = [25, 50];
    const MIN_SPEED = 0.3; // m/s; darunter ist die GPS-Richtung Rauschen

    // Liefert [neigungHier, neigungVoraus, expositionIdx].
    function demoAt(t as Number) as Array {
        var phase = (t % 240).toFloat() / 240.0;
        var here = 24.0 + 12.0 * Math.sin(phase * 2.0 * Math.PI);
        var ahead = 24.0 + 14.0 * Math.sin((phase + 0.06) * 2.0 * Math.PI);
        return [here.toNumber(), ahead.toNumber(), 0, 0];
    }

    // Server-Antwort -> [lat, lon, step, n, bytes, zeichenJeZelle] oder null.
    function fromServer(d as Dictionary) as Array? {
        var g = d["g"];
        var n = d["n"];
        if (!(g instanceof String) || !(n instanceof Number)) {
            return null;
        }
        var len = (g as String).length();
        var cpc = len == 3 * n * n ? 3 : (len == 2 * n * n ? 2 : 0);
        if (cpc == 0) {
            return null;
        }
        var bytes = StringUtil.convertEncodedString(g, {
            :fromRepresentation => StringUtil.REPRESENTATION_STRING_PLAIN_TEXT,
            :toRepresentation => StringUtil.REPRESENTATION_BYTE_ARRAY });
        return [(d["lat"] as Numeric).toDouble(), (d["lon"] as Numeric).toDouble(), d["step"] as Number, n, bytes, cpc];
    }

    // Versatz der Position zur Rastermitte in Metern [ost, nord].
    function offset(grid as Array, lat as Double, lon as Double) as Array {
        var lat0 = grid[0] as Double;
        var north = (lat - lat0) * M_PER_DEG;
        var east = (lon - (grid[1] as Double)) * M_PER_DEG * Math.cos(Math.toRadians(lat0));
        return [east.toFloat(), north.toFloat()];
    }

    function distance(grid as Array, lat as Double, lon as Double) as Float {
        var o = offset(grid, lat, lon);
        return Math.sqrt((o[0] as Float) * (o[0] as Float) + (o[1] as Float) * (o[1] as Float)).toFloat();
    }

    // [neigung, exposition, hangOberhalb] der Zelle bei (ost, nord) Metern ab Mitte, null außerhalb.
    function cellAt(grid as Array, east as Float, north as Float) as Array? {
        var step = (grid[2] as Number).toFloat();
        var n = grid[3] as Number;
        var h = n / 2;
        var i = Math.round(east / step).toNumber() + h;
        var j = Math.round(north / step).toNumber() + h;
        if (i < 0 || j < 0 || i >= n || j >= n) {
            return null;
        }
        return cellIJ(grid, i, j);
    }

    function cellIJ(grid as Array, i as Number, j as Number) as Array {
        var b = grid[4] as ByteArray;
        var cpc = grid[5] as Number;
        var k = cpc * (j * (grid[3] as Number) + i);
        var a = (b[k + 1] as Number) - 48;
        return [(b[k] as Number) - 48, (a < 0 || a > 7) ? -1 : a, cpc == 3 ? (b[k + 2] as Number) - 48 : 0];
    }

    // Steilste Zelle im 3x3-Feld um (ost, nord). Das 30-m-Geländemodell glättet steile Hänge: Gegen die amtliche Karte der
    // Schweiz fehlte der Hinweis ab 35° ohne Nachbarn bei 15 % der Stellen, mit Nachbarn bei 6 %, ohne mehr Fehlhinweise.
    function steepAround(grid as Array, east as Float, north as Float) as Number {
        var step = (grid[2] as Number).toFloat();
        var m = 0;
        for (var a = -1; a <= 1; a++) {
            for (var b = -1; b <= 1; b++) {
                var c = cellAt(grid, east + a * step, north + b * step);
                if (c != null && (c[0] as Number) > m) {
                    m = c[0] as Number;
                }
            }
        }
        return m;
    }

    // [neigungHier, neigungVoraus, expositionIdx, hangOberhalb] oder null außerhalb des Rasters.
    // Voraus = steilste Zelle hier, 25 und 50 m in Laufrichtung, jeweils mit Nachbarfeldern; ohne Richtung nur rund um hier.
    function lookup(grid as Array, lat as Double, lon as Double, heading as Float?, speed as Float?) as Array? {
        var o = offset(grid, lat, lon);
        var e = o[0] as Float;
        var nn = o[1] as Float;
        var here = cellAt(grid, e, nn);
        if (here == null) {
            return null;
        }
        var ahead = steepAround(grid, e, nn);
        if (heading != null && speed != null && speed >= MIN_SPEED) {
            var se = Math.sin(heading).toFloat();
            var cn = Math.cos(heading).toFloat();
            for (var k = 0; k < AHEAD_M.size(); k++) {
                var d = (AHEAD_M[k] as Number).toFloat();
                var s = steepAround(grid, e + se * d, nn + cn * d);
                if (s > ahead) {
                    ahead = s;
                }
            }
        }
        return [here[0], ahead, here[1], here[2]];
    }
}
