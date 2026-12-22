import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Sensor;
import Toybox.System;
import Toybox.WatchUi;

// Neigungsmesser: Uhr flach auf den Skistock legen, Stock in der Falllinie auf den Schnee.
// Neigung = Winkel zwischen Uhrglas und Waagrechter aus dem Beschleunigungssensor (Mittel über 1 s, 25 Hz).
// START hält den Wert fest bzw. misst wieder. Genauigkeit noch nicht gegen einen Hangneigungsmesser geprüft.
class NeigungApp extends Application.AppBase {

    function initialize() {
        AppBase.initialize();
    }

    function getInitialView() as [WatchUi.Views] or [WatchUi.Views, WatchUi.InputDelegates] {
        var v = new NeigungView();
        return [v, new NeigungDelegate(v)];
    }
}

class NeigungView extends WatchUi.View {

    var mDeg as Float? = null;
    var mLast as Float? = null;
    var mSteady as Boolean = false;
    var mHold as Boolean = false;
    var mOk as Boolean = true;

    function initialize() {
        View.initialize();
    }

    function onShow() as Void {
        try {
            Sensor.registerSensorDataListener(method(:onData), {
                :period => 1,
                :accelerometer => { :enabled => true, :sampleRate => 25 } });
        } catch (e) {
            mOk = false;
        }
    }

    function onHide() as Void {
        if (mOk) {
            Sensor.unregisterSensorDataListener();
        }
    }

    function onData(data as Sensor.SensorData) as Void {
        if (mHold) {
            return;
        }
        var a = data.accelerometerData;
        if (a == null || a.x == null || a.x.size() == 0) {
            return;
        }
        var deg = tilt(a.x, a.y, a.z);
        if (deg == null) {
            return;
        }
        mSteady = mLast != null && (deg - (mLast as Float)).abs() < 1.0;
        mLast = deg;
        mDeg = deg;
        WatchUi.requestUpdate();
    }

    // Winkel des Uhrglases zur Waagrechten in Grad aus den Mittelwerten der drei Achsen (milli-g).
    function tilt(xs as Array, ys as Array, zs as Array) as Float? {
        var n = xs.size();
        var sx = 0.0;
        var sy = 0.0;
        var sz = 0.0;
        for (var i = 0; i < n; i++) {
            sx += (xs[i] as Numeric).toFloat();
            sy += (ys[i] as Numeric).toFloat();
            sz += (zs[i] as Numeric).toFloat();
        }
        var g = Math.sqrt(sx * sx + sy * sy + sz * sz);
        if (g <= 0) {
            return null;
        }
        return Math.toDegrees(Math.acos(sz.abs() / g)).toFloat();
    }

    function toggleHold() as Void {
        mHold = !mHold;
        WatchUi.requestUpdate();
    }

    static function classColor(deg as Number) as Number {
        if (deg >= 45) { return 0xAA00FF; }
        if (deg >= 40) { return 0xFF0000; }
        if (deg >= 35) { return 0xFF8800; }
        if (deg >= 30) { return 0xFFDD00; }
        return Graphics.COLOR_WHITE;
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        var small = Graphics.FONT_XTINY;
        var grey = Graphics.COLOR_LT_GRAY;
        dc.setColor(grey, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, (h * 0.15).toNumber(), small, "NEIGUNG", Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        if (!mOk) {
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, h / 2, small, "Sensor nicht verfügbar", Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
            return;
        }
        var y = (h * 0.4).toNumber();
        if (mDeg == null) {
            dc.setColor(grey, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, y, Graphics.FONT_LARGE, "– –", Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        } else {
            var d = Math.round(mDeg as Float).toNumber();
            var font = Graphics.FONT_NUMBER_THAI_HOT;
            var s = d.format("%d");
            var tw = dc.getTextWidthInPixels(s, font);
            var fh = dc.getFontHeight(font);
            var r = fh / 16 + 1;
            var x0 = cx - (tw + 2 * r + 5) / 2;
            dc.setColor(classColor(d), Graphics.COLOR_TRANSPARENT);
            dc.drawText(x0, y, font, s, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
            dc.setPenWidth(3);
            dc.drawCircle(x0 + tw + 3 + r, y - fh / 4 + r, r);
            dc.setPenWidth(1);
        }
        // Status: festgehalten / ruhig / bewegt
        var st = mHold ? "Festgehalten · START misst" : (mSteady ? "Ruhig · START hält fest" : "Ruhig halten");
        dc.setColor(mHold ? Graphics.COLOR_WHITE : grey, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, (h * 0.66).toNumber(), small, st, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.setColor(grey, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, (h * 0.76).toNumber(), small, "Uhr flach auf den Stock,", Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.drawText(cx, (h * 0.845).toNumber(), small, "Stock in die Falllinie", Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        if (mHold) {
            var col = classColor(mDeg == null ? 0 : Math.round(mDeg as Float).toNumber());
            dc.setColor(col == Graphics.COLOR_WHITE ? grey : col, Graphics.COLOR_TRANSPARENT);
            dc.setPenWidth(w >= 400 ? 6 : 4);
            dc.drawCircle(cx, h / 2, (w < h ? w : h) / 2 - 5);
            dc.setPenWidth(1);
        }
    }
}

class NeigungDelegate extends WatchUi.BehaviorDelegate {
    var mView as NeigungView;

    function initialize(v as NeigungView) {
        BehaviorDelegate.initialize();
        mView = v;
    }

    function onSelect() as Boolean {
        mView.toggleHold();
        return true;
    }
}
