import Toybox.Application;
import Toybox.Lang;
import Toybox.Math;
import Toybox.StringUtil;
import Toybox.System;

// Hangneigung ohne Empfang: feste Kacheln von rund 4 km (Server: /tile, Format k1), je Feld 50 m die steilste Stelle.
// Bei Empfang nach und nach geladen (die eigene und die acht Nachbarn) und auf der Uhr gespeichert. Nur ein Ersatz für das
// feine Raster: keine Exposition, kein Hang oberhalb, keine Karte.
module Tiles {

    const DEG = 0.036d;
    const MAX_TILES = 12; // neun werden gebraucht, drei Reserve: an einer Kachelgrenze nicht ständig neu laden

    var gIndex as Array<String>? = null; // gespeicherte Schlüssel
    var gSkip as Array<String> = [] as Array<String>; // hier hat der Server keine Höhendaten: nicht wieder fragen
    var gKey as String = "";             // Kachel im Arbeitsspeicher
    var gTile as Array? = null;          // [süd, west, höhe, breite, n, bytes]

    // Kachel zur Position: [zeile, spalte]. Dieselbe Rechnung wie server/terrain.py tile_of().
    function idOf(lat as Double, lon as Double) as Array<Number> {
        var ty = Math.floor(lat / DEG).toNumber();
        return [ty, Math.floor(lon / widthOf(ty)).toNumber()];
    }

    function widthOf(ty as Number) as Double {
        return DEG / Math.cos(Math.toRadians(ty * DEG + DEG / 2));
    }

    function keyOf(ty as Number, tx as Number) as String {
        return "k" + ty.format("%d") + "_" + tx.format("%d");
    }

    function index() as Array<String> {
        if (gIndex == null) {
            var i = Application.Storage.getValue("kidx");
            gIndex = i instanceof Array ? i as Array<String> : [] as Array<String>;
        }
        return gIndex as Array<String>;
    }

    // Mitte der nächsten fehlenden Kachel [lat, lon], erst die eigene, dann die Nachbarn; null = alles da.
    function nextMissing(lat as Double, lon as Double) as Array? {
        var have = index();
        var ty0 = idOf(lat, lon)[0] as Number;
        var order = [0, 1, -1];
        for (var a = 0; a < 3; a++) {
            for (var b = 0; b < 3; b++) {
                var ty = ty0 + (order[a] as Number);
                var w = widthOf(ty);
                var tx = Math.floor(lon / w).toNumber() + (order[b] as Number);
                var key = keyOf(ty, tx);
                if (have.indexOf(key) < 0 && gSkip.indexOf(key) < 0) {
                    return [ty * DEG + DEG / 2, tx * w + w / 2];
                }
            }
        }
        return null;
    }

    // Welche der neun Kacheln da sind: Bit 0 = Nordwest … 8 = Südost, zeilenweise, Mitte = Bit 4.
    function mask(lat as Double, lon as Double) as Number {
        var have = index();
        var ty0 = idOf(lat, lon)[0] as Number;
        var m = 0;
        for (var k = 0; k < 9; k++) {
            var ty = ty0 + 1 - k / 3;
            var tx = Math.floor(lon / widthOf(ty)).toNumber() + k % 3 - 1;
            if (have.indexOf(keyOf(ty, tx)) >= 0) { m |= 1 << k; }
        }
        return m;
    }

    // Wie weit weg eine Kachel ist: erst der Ring um die eigene (0 = eigene, 1 = Nachbar), dann die Entfernung.
    // Alles unter 2000 gehört zu den neun, die gerade gebraucht werden.
    function rank(ty as Number, tx as Number, lat as Double, lon as Double) as Float {
        var w = widthOf(ty);
        var dy = (ty - Math.floor(lat / DEG).toNumber()).abs();
        var dx = (tx - Math.floor(lon / w).toNumber()).abs();
        var y = (ty * DEG + DEG / 2 - lat) * 111.0;
        var x = (tx * w + w / 2 - lon) * 111.0 * Math.cos(Math.toRadians(lat));
        return ((dy > dx ? dy : dx) * 1000 + Math.sqrt(x * x + y * y)).toFloat();
    }

    // Speichert eine geladene Kachel. Ist kein Platz, weicht die entfernteste, aber nie eine, die näher liegt als die neue.
    // false = der Speicher der Uhr hat sie nicht angenommen.
    function save(d as Dictionary, lat as Double, lon as Double) as Boolean {
        var g = d["g"];
        var n = d["n"];
        if (!(g instanceof String) || !(n instanceof Number) || (g as String).length() != (n as Number) * (n as Number)) {
            return false;
        }
        var ty = d["ty"] as Number;
        var tx = d["tx"] as Number;
        var key = keyOf(ty, tx);
        var have = index();
        if (have.indexOf(key) >= 0) {
            return true;
        }
        var r = rank(ty, tx, lat, lon);
        while (have.size() >= MAX_TILES) {
            if (!dropFarther(have, lat, lon, r)) {
                return true; // inzwischen weitergegangen: die neue wird nicht mehr gebraucht
            }
        }
        for (var i = 0; i < 3; i++) {
            try {
                Application.Storage.setValue(key, [d["s"], d["w"], d["h"], d["b"], n, g] as Array<Application.PropertyValueType>);
                have.add(key);
                Application.Storage.setValue("kidx", have as Array<Application.PropertyValueType>);
                return true;
            } catch (e) { // Speicher der Uhr voll: entfernteste weg und noch einmal
                System.println("TILE Speicher " + e.getErrorMessage());
                if (!dropFarther(have, lat, lon, r)) { return false; }
            }
        }
        return false;
    }

    // Löscht die entfernteste Kachel, wenn sie weiter weg ist als limit.
    function dropFarther(have as Array<String>, lat as Double, lon as Double, limit as Float) as Boolean {
        var far = null;
        var max = limit;
        for (var i = 0; i < have.size(); i++) {
            var k = have[i] as String;
            var p = k.find("_") as Number;
            var ty = (k.substring(1, p) as String).toNumber();
            var tx = (k.substring(p + 1, k.length()) as String).toNumber();
            var r = rank(ty as Number, tx as Number, lat, lon);
            if (r > max) {
                max = r;
                far = k;
            }
        }
        if (far == null) {
            return false;
        }
        forget(have, far as String);
        return true;
    }

    // Erst aus der Liste, dann der Inhalt: Bricht es dazwischen ab, gilt die Kachel als fehlend und wird neu geladen.
    function forget(have as Array<String>, k as String) as Void {
        have.remove(k);
        Application.Storage.setValue("kidx", have as Array<Application.PropertyValueType>);
        Application.Storage.deleteValue(k);
    }

    // Kachel der Position in den Arbeitsspeicher holen.
    function load(lat as Double, lon as Double) as Array? {
        var id = idOf(lat, lon);
        var key = keyOf(id[0], id[1]);
        if (key.equals(gKey) && gTile != null) {
            return gTile;
        }
        gTile = null;
        gKey = key;
        if (index().indexOf(key) < 0) {
            return null;
        }
        var v = Application.Storage.getValue(key);
        if (!(v instanceof Array) || (v as Array).size() != 6) {
            forget(index(), key); // steht in der Liste, ist aber nicht da: neu laden
            return null;
        }
        var t = v as Array;
        gTile = [(t[0] as Numeric).toDouble(), (t[1] as Numeric).toDouble(), (t[2] as Numeric).toDouble(), (t[3] as Numeric).toDouble(), t[4],
            StringUtil.convertEncodedString(t[5] as String, {
                :fromRepresentation => StringUtil.REPRESENTATION_STRING_PLAIN_TEXT,
                :toRepresentation => StringUtil.REPRESENTATION_BYTE_ARRAY })];
        return gTile;
    }

    // Steilste Stelle im 3x3-Feld um das Feld (i + di, j + dj); am Kachelrand nur, was in der Kachel liegt.
    function steep(t as Array, i as Number, j as Number) as Number {
        var n = t[4] as Number;
        var b = t[5] as ByteArray;
        var m = 0;
        for (var y = j - 1; y <= j + 1; y++) {
            for (var x = i - 1; x <= i + 1; x++) {
                if (x >= 0 && y >= 0 && x < n && y < n) {
                    var s = (b[y * n + x] as Number) - 48;
                    if (s > m) { m = s; }
                }
            }
        }
        return m;
    }

    // [neigungHier, neigungVoraus, -1, 0] wie Terrain.lookup, oder null ohne gespeicherte Kachel.
    function lookup(lat as Double, lon as Double, heading as Float?, speed as Float?) as Array? {
        var t = load(lat, lon);
        if (t == null) {
            return null;
        }
        var n = t[4] as Number;
        var i = ((lon - (t[1] as Double)) / (t[3] as Double) * n).toNumber();
        var j = ((lat - (t[0] as Double)) / (t[2] as Double) * n).toNumber();
        if (i < 0 || j < 0 || i >= n || j >= n) {
            return null;
        }
        var here = ((t[5] as ByteArray)[j * n + i] as Number) - 48;
        if (here < 0) {
            return null; // "-": hier keine Höhendaten, das darf nicht wie flach aussehen
        }
        var ahead = steep(t, i, j);
        if (heading != null && speed != null && speed >= Terrain.MIN_SPEED) {
            var s = steep(t, i + Math.round(Math.sin(heading)).toNumber(), j + Math.round(Math.cos(heading)).toNumber());
            if (s > ahead) { ahead = s; }
        }
        return [here, ahead, -1, 0];
    }
}
