import Toybox.Lang;
import Toybox.Math;

// Alle Lawinenberichte im Umkreis von rund 10 km (Server: /area, Format a1). Die Uhr wählt nach Position, auch ohne Empfang:
// So gilt beim Wechsel in eine andere Region sofort deren Bericht, nie der alte.
// "g": Zeilen Süd->Nord, Spalten West->Ost, ein Zeichen je Feld: "0" keine Region, sonst 48 + Nummer in der Liste "l".
module Area {

    function valid(a) as Boolean {
        return a instanceof Dictionary && a["a"] instanceof Number && a["g"] instanceof String && a["l"] instanceof Array
            && a["n"] instanceof Number && (a["g"] as String).length() == (a["n"] as Number) * (a["n"] as Number);
    }

    // Abstand der Position zur Mitte des geladenen Gebiets in Metern [ost, nord].
    function offset(a as Dictionary, lat as Double, lon as Double) as Array {
        var lat0 = (a["lat"] as Numeric).toDouble();
        var lon0 = (a["lon"] as Numeric).toDouble();
        return [((lon - lon0) * Terrain.M_PER_DEG * Math.cos(Math.toRadians(lat0))).toFloat(), ((lat - lat0) * Terrain.M_PER_DEG).toFloat()];
    }

    function distance(a as Dictionary, lat as Double, lon as Double) as Float {
        var o = offset(a, lat, lon);
        return Math.sqrt((o[0] as Float) * (o[0] as Float) + (o[1] as Float) * (o[1] as Float)).toFloat();
    }

    // Eintrag für die Position: Bericht, {"err" => …} oder null, wenn die Position außerhalb des geladenen Gebiets liegt.
    function at(a as Dictionary, lat as Double, lon as Double) as Dictionary? {
        var o = offset(a, lat, lon);
        var st = (a["st"] as Number).toFloat();
        var n = a["n"] as Number;
        var i = Math.round((o[0] as Float) / st).toNumber() + n / 2;
        var j = Math.round((o[1] as Float) / st).toNumber() + n / 2;
        if (i < 0 || j < 0 || i >= n || j >= n) {
            return null;
        }
        var k = j * n + i;
        var c = ((a["g"] as String).substring(k, k + 1) as String).toCharArray()[0].toNumber() - 48;
        var l = a["l"] as Array;
        if (c <= 0 || c > l.size()) {
            return { "err" => "region" };
        }
        return l[c - 1] as Dictionary;
    }
}
