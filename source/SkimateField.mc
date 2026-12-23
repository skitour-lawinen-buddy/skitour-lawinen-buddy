import Toybox.Activity;
import Toybox.Application;
import Toybox.Attention;
import Toybox.Communications;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

// Datenfeld in Garmins Backcountry-Ski-Aktivität: Lawinenlage, Hangneigung voraus, Faustregel-Hinweis.
class SkimateField extends WatchUi.DataField {

    const SLOPE_ALERT_PAUSE_S = 180;
    const GAUGE_MAX = 50; // Hang-Bogen 0–50°
    const ABOVE_ALERT_PAUSE_S = 600;
    const WET_ALERT_PAUSE_S = 1800;
    const WET_HOUR = 12;       // Nassschnee-Hinweis ab Mittag (Ortszeit der Uhr)
    const NOTICE_FIELD_S = 8; // so lange steht der Start-Hinweis im Feld, ab dem ersten Anzeigen der Seite
    const REGION_ALERT_PAUSE_S = 300;
    const REQUEST_LOST_S = 60; // so lange auf eine Antwort warten, dann gilt die Anfrage als verloren
    const STEEP_DEG = 30;      // Hang-Hinweis ohne Bericht und bei Stufe 5
    const NO_BULLETIN_S = 60;  // so lange auf den ersten Bericht warten, dann gilt „kein Bericht“
    const FIELD_ALERT_S = 8;   // Warnung im Feld, wenn Garmins Hinweise aus sind
    const ALERT_PROBE_S = 20;  // so lange auf den gezeichneten Hinweis warten (andere Hinweise der Uhr gehen vor)
    const MAP_STILL_S = 5;     // so lange stehen, dann Karte
    const MAP_MOVE_S = 3;      // so lange gehen, dann wieder die Zahl
    // Bericht vom Server (server/skimate_api.py) über das Handy; Datenfelder dürfen das ab API 5.0 im Vordergrund.
    const API_URL = "https://ski-api-178-104-192-41.sslip.io/area";
    const FETCH_RETRY_S = 120;    // nach Fehler erneut versuchen
    const FETCH_REFRESH_S = 3600; // stündlich auffrischen (Abendbericht, Zwischenausgabe)
    const AREA_REFETCH_M = 4000.0; // neu laden, sobald man so weit von der Mitte weg ist (geladen sind rund 10 km)
    // Gelände (Hangneigung) als Raster um die Position; neu holen, wenn man sich vom Rastermittelpunkt entfernt.
    const TERRAIN_URL = "https://ski-api-178-104-192-41.sslip.io/terrain";
    const TILE_URL = "https://ski-api-178-104-192-41.sslip.io/tile"; // Hangneigung zum Mitnehmen (Tiles.mc)
    const TILE_GAP_S = 8;
    const TILE_RETRY_S = 180;
    const TERRAIN_REFETCH_M = 150.0; // Raster reicht 300 m in jede Richtung
    const TERRAIN_RETRY_S = 60;
    const TERRAIN_MIN_GAP_S = 15;

    var mBulletin as Dictionary?;
    var mArea as Dictionary? = null; // Berichte im Umkreis (Area.mc)
    var mRefreshS as Number = 3600;
    var mStatus as String = "Warte auf GPS";
    var mFetching as Boolean = false;
    var mFetchDone as Boolean = false;
    var mLastTry as Number = -100000;
    var mFetchedAt as Number = -100000;
    var mGrid as Array? = null;
    var mTerrFetching as Boolean = false;
    var mTerrLastTry as Number = -100000;
    var mTerrFailed as Boolean = false;
    var mGridHere as Boolean = false; // Position liegt im feinen Raster (nur dann Karte)
    var mTileFetching as Boolean = false;
    var mTileAt as Array? = null; // angefragte Kachel (Mitte)
    var mTileLastTry as Number = -100000;
    var mTileWaitS as Number = 8;
    var mTreeline as Number = 1900;
    var mDemo as Boolean = true;
    var mDebugScreen as Number = 0;

    var mTick as Number = 0;
    var mAlt as Number = 2250;
    var mSlopeHere as Number? = null;
    var mAbove as Number = 0;
    var mLL as Array? = null;
    var mHeading as Float? = null;
    var mStill as Number = 0;
    var mMove as Number = 0;
    var mMapMode as Boolean = false;
    var mAboveExposed as Boolean = false;
    var mLastAboveAlert as Number = -100000;
    var mLastWetAlert as Number = -100000;
    var mSlopeAhead as Number? = null;
    var mAspect as Number = 0;
    var mLevel as Number = 0;
    var mLimit as Number = 0;
    var mShownReg as String? = null; // Region des zuletzt als Vollbild gezeigten Berichts
    var mShownTick as Number = -100000;
    var mNoticeShown as Boolean = false;
    var mNoticeTick as Number = -100000;
    var mNoticeFieldTick as Number = -1;
    var mProbeTick as Number = -1;     // Hinweis bei laufender Aktivität geschickt, um zu merken, ob die Uhr ihn zeigt
    var mAlertsOff as Boolean = false;
    var mFieldAlert as FieldAlert? = null; // letzte Warnung, im Feld gezeigt, solange kein Vollbild-Hinweis nachgewiesen ist
    var mFieldAlertTick as Number = -100000;
    var mLastSlopeAlert as Number = -100000;
    var mLastScreen as String = "";
    var mClimb as Climb = new Climb();

    function initialize() {
        DataField.initialize();
        loadSettings();
    }

    // Demo und Prüffälle: fester Bericht. Sonst die zuletzt geladenen Berichte im Umkreis; welcher gilt, sagt die Position.
    function chooseBulletin() as Void {
        if (mDemo || DEBUG_CASE > 0) {
            mBulletin = TestCases.bulletin(DEBUG_CASE);
            return;
        }
        if (mArea == null) {
            mBulletin = null;
            var st = Application.Storage.getValue("area");
            if (Area.valid(st)) {
                mArea = st as Dictionary;
            }
        }
    }

    // Bericht für die Position aus dem geladenen Umkreis. Abgelaufenes gilt nie, auch ohne Empfang nicht.
    function applyArea(lat as Double, lon as Double) as Void {
        mBulletin = null;
        mRefreshS = FETCH_REFRESH_S;
        if (mArea == null) {
            return; // mStatus steht schon: "Lädt …", "Kein Handy", "Kein Netz"
        }
        var e = Area.at(mArea as Dictionary, lat, lon);
        if (e == null) {
            mStatus = "Kein Netz"; // weiter gegangen, als Berichte geladen sind
            mRefreshS = FETCH_RETRY_S;
        } else if (e["lo"] != null) {
            var exp = e["exp"];
            if (exp instanceof Number && exp <= Time.now().value()) {
                mStatus = "Bericht abgelaufen";
                mRefreshS = FETCH_RETRY_S * 2;
            } else {
                mBulletin = e;
                mStatus = "";
            }
        } else if ("region".equals(e["err"])) {
            mStatus = "Keine Warnregion";
        } else if ("lizenz".equals(e["err"])) {
            mStatus = "Region nicht dabei"; // Warndienst hat (noch) nicht zugestimmt, Hangneigung läuft weiter
        } else {
            mStatus = "Noch kein Bericht";
            mRefreshS = FETCH_RETRY_S * 2;
        }
    }

    function fetchArea(ll as Array) as Void {
        mFetching = true;
        mLastTry = mTick;
        if (mArea == null) {
            mStatus = "Lädt …";
        }
        try {
            var q = { "lat" => (ll[0] as Double).format("%.3f"), "lon" => (ll[1] as Double).format("%.3f") };
            if (Edition.PUB) {
                q["pub"] = "1"; // öffentliche App: nur lizenzierte Warndienste (Ternär mit zwei Dictionaries ließ monkeyc -r abstürzen)
            }
            Communications.makeWebRequest(API_URL, q,
                { :method => Communications.HTTP_REQUEST_METHOD_GET,
                  :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON },
                method(:onArea));
        } catch (e) {
            mFetching = false;
            mStatus = "Kein Netz";
        }
    }

    function onArea(code as Number, data as Dictionary or String or Null) as Void {
        mFetching = false;
        mFetchDone = true;
        System.println("AREA code=" + code);
        if (code == 200 && Area.valid(data)) {
            mArea = data as Dictionary;
            mFetchedAt = mTick;
            try {
                Application.Storage.setValue("area", data as Dictionary);
                Application.Storage.deleteValue("bulletin"); // Format bis 0.8.1
            } catch (e) {
                System.println("AREA nicht gespeichert " + e.getErrorMessage());
            }
        } else if (mArea == null) {
            // -104 = keine Bluetooth-Verbindung zum Handy; andere negative Codes: kein Netz oder Zeitüberschreitung.
            mStatus = code == -104 ? "Kein Handy" : (code < 0 ? "Kein Netz" : "Server-Fehler");
        }
        WatchUi.requestUpdate();
    }

    function fetchTerrain(ll as Array) as Void {
        mTerrFetching = true;
        mTerrLastTry = mTick;
        try {
            Communications.makeWebRequest(TERRAIN_URL,
                { "lat" => (ll[0] as Double).format("%.4f"), "lon" => (ll[1] as Double).format("%.4f") },
                { :method => Communications.HTTP_REQUEST_METHOD_GET,
                  :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON },
                method(:onTerrain));
        } catch (e) {
            mTerrFetching = false;
        }
    }

    function onTerrain(code as Number, data as Dictionary or String or Null) as Void {
        mTerrFetching = false;
        System.println("TERRAIN code=" + code);
        var g = null;
        if (code == 200 && data instanceof Dictionary) {
            g = Terrain.fromServer(data);
        }
        mTerrFailed = g == null;
        if (g != null) {
            mGrid = g;
        }
        WatchUi.requestUpdate();
    }

    function fetchTile(at as Array) as Void {
        mTileFetching = true;
        mTileLastTry = mTick;
        mTileAt = at;
        try {
            Communications.makeWebRequest(TILE_URL,
                { "lat" => (at[0] as Double).format("%.4f"), "lon" => (at[1] as Double).format("%.4f") },
                { :method => Communications.HTTP_REQUEST_METHOD_GET,
                  :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON },
                method(:onTile));
        } catch (e) {
            mTileFetching = false;
            mTileWaitS = TILE_RETRY_S;
        }
    }

    function onTile(code as Number, data as Dictionary or String or Null) as Void {
        mTileFetching = false;
        var ok = false;
        if (code == 200 && data instanceof Dictionary) {
            var here = mLL != null ? mLL : mTileAt;
            if (data["k"] != null && here != null) {
                ok = Tiles.save(data, here[0] as Double, here[1] as Double);
            } else if (data["err"] != null && mTileAt != null) { // hier gibt es keine Höhendaten: mit der nächsten weiter
                var id = Tiles.idOf(mTileAt[0] as Double, mTileAt[1] as Double);
                Tiles.gSkip.add(Tiles.keyOf(id[0], id[1]));
                ok = true;
            }
        }
        mTileWaitS = ok ? TILE_GAP_S : TILE_RETRY_S;
        System.println("TILE code=" + code + " gespeichert=" + Tiles.index().size());
    }

    function loadSettings() as Void {
        var t = Application.Properties.getValue("treelineM");
        if (t instanceof Number) { mTreeline = t; }
        var d = Application.Properties.getValue("demoMode2");
        if (d instanceof Boolean) { mDemo = d; }
        mDebugScreen = DEBUG_SCREEN;
        Draw.gDemo = mDemo;
        chooseBulletin();
    }

    function compute(info as Activity.Info) as Void {
        mTick += 1;
        // Einmal je Aktivität: Hinweis "nur zur Information" (ohne Vibration), vor allen anderen Hinweisen.
        if (!mNoticeShown && mTick >= 2) {
            mNoticeShown = true;
            mNoticeTick = mTick;
            if (mDebugScreen < 3 && WatchUi.DataField has :showAlert) {
                try {
                    WatchUi.DataField.showAlert(new NoticeAlert());
                } catch (e) {
                    System.println("NOTICE failed " + e.getErrorMessage());
                }
            }
        }
        // Geht die Antwort auf eine Anfrage verloren (im Simulator beobachtet), darf das nicht für immer blockieren.
        if (mFetching && mTick - mLastTry >= REQUEST_LOST_S) {
            System.println("AREA verloren");
            mFetching = false;
            mFetchDone = true;
            if (mArea == null) { mStatus = "Kein Netz"; }
        }
        if (mTerrFetching && mTick - mTerrLastTry >= REQUEST_LOST_S) {
            System.println("TERRAIN verloren");
            mTerrFetching = false;
            mTerrFailed = true;
        }
        if (mTileFetching && mTick - mTileLastTry >= REQUEST_LOST_S) {
            mTileFetching = false;
            mTileWaitS = TILE_RETRY_S;
        }
        checkAlerts(info);
        var haveFix = false;
        if (info has :altitude && info.altitude != null) {
            mAlt = (info.altitude as Float).toNumber();
            if (!mDemo) {
                var dest = (info has :elevationAtDestination && info.elevationAtDestination != null)
                    ? (info.elevationAtDestination as Float).toNumber() : null;
                mClimb.update(mTick, mAlt, dest);
            }
        }
        if (mDebugScreen == 7) {
            mClimb.fake(620, 580, DEBUG_CASE == 1 ? null : 450, DEBUG_CASE == 1 ? null : 47); // Testansicht Aufstieg
        }
        var ll = null;
        if (info has :currentLocation && info.currentLocation != null) {
            haveFix = true;
            ll = (info.currentLocation as Position.Location).toDegrees();
        } else if (DEBUG_POS) {
            haveFix = true;
            ll = [46.87d, 11.03d];
        }
        if (!mDemo && DEBUG_CASE == 0) {
            if (ll != null) {
                applyArea(ll[0] as Double, ll[1] as Double);
                if (!mFetching && mTick - mLastTry >= FETCH_RETRY_S && (mArea == null || mTick - mFetchedAt >= mRefreshS
                        || Area.distance(mArea as Dictionary, ll[0] as Double, ll[1] as Double) > AREA_REFETCH_M)) {
                    fetchArea(ll);
                }
            } else {
                mBulletin = null; // ohne Position gilt kein Bericht
            }
        }
        if (!mDemo && DEBUG_CASE == 0 && ll != null && !mFetching && !mTerrFetching
                && mTick - mTerrLastTry >= (mTerrFailed ? TERRAIN_RETRY_S : TERRAIN_MIN_GAP_S)
                && (mGrid == null || Terrain.distance(mGrid, ll[0], ll[1]) > TERRAIN_REFETCH_M)) {
            fetchTerrain(ll);
        }
        // Erst Bericht und feines Gelände, dann in Ruhe die Kacheln für unterwegs ohne Empfang.
        if (!mDemo && DEBUG_CASE == 0 && ll != null && mArea != null && !mFetching && !mTerrFetching && !mTileFetching
                && mTick - mTileLastTry >= mTileWaitS) {
            var fehlt = Tiles.nextMissing(ll[0] as Double, ll[1] as Double);
            if (fehlt != null) {
                fetchTile(fehlt);
            } else {
                mTileLastTry = mTick; // alles da: in einigen Sekunden wieder nachsehen
            }
        }

        var terr = null;
        if (mDemo) {
            terr = Terrain.demoAt(mTick);
            mAlt = 2250; // Demo: Aufstieg oberhalb der Waldgrenze
        } else if (ll != null) {
            var hd = (info has :currentHeading) ? info.currentHeading : null;
            var sp = (info has :currentSpeed) ? info.currentSpeed : null;
            terr = mGrid != null ? Terrain.lookup(mGrid as Array, ll[0], ll[1], hd, sp) : null;
            mLL = ll;
            if (terr == null) {
                terr = Tiles.lookup(ll[0] as Double, ll[1] as Double, hd, sp); // feines Raster zu weit weg: gespeicherte Kachel
                mGridHere = false;
            } else {
                mGridHere = true;
            }
            // Karte dreht mit: Kompass der Uhr (auch im Stehen), sonst GPS-Richtung. Sim mit fester Position: fest Südost.
            mHeading = DEBUG_POS ? 2.4 : hd; // Sim: fest Südost
            // Stehen = Entscheidungspunkt: dann die Karte. Gehen: die große Zahl.
            if (sp == null || sp < 0.5) { mStill += 1; mMove = 0; } else { mMove += 1; mStill = 0; }
            if (mStill >= MAP_STILL_S) { mMapMode = true; }
            if (mMove >= MAP_MOVE_S) { mMapMode = false; }
        }
        if (terr != null) {
            mSlopeHere = terr[0];
            mSlopeAhead = terr[1];
            mAspect = terr[2];
            mAbove = terr[3];
        } else {
            mAbove = 0;
            mMapMode = false;
            mAspect = -1; // ohne Geländedaten keine Exposition: kein Nassschnee-Hinweis
            mSlopeHere = null;
            mSlopeAhead = null;
        }
        if (DEBUG_CASE > 0) {
            mSlopeAhead = TestCases.ahead(DEBUG_CASE);
            mAspect = TestCases.aspect(DEBUG_CASE);
        }

        if (mBulletin == null) {
            mLevel = 0;
            // Ohne gültigen Bericht vorsichtig: vor jedem Hang ab 30° warnen. Erst wenn feststeht, dass keiner kommt.
            mLimit = (mFetchDone || mTick >= NO_BULLETIN_S) ? STEEP_DEG : 0;
            slopeHints();
            return;
        }
        var b = mBulletin as Dictionary;
        mLevel = Bulletin.levelAt(b, mAlt, mTreeline);
        mLimit = Bulletin.slopeLimit(mLevel);

        // Idee 1: Bericht einmal als Vollbild: Demo nach 3 s bzw. beim GPS-Fix, echt nach der ersten Server-Antwort.
        // Danach wieder, sobald man in eine andere Region kommt (an der Grenze höchstens alle 5 min).
        var neu = mShownReg == null || (b["reg"] != null && !(b["reg"] as String).equals(mShownReg) && mTick - mShownTick >= REGION_ALERT_PAUSE_S);
        if (neu && mNoticeShown && mTick - mNoticeTick >= 8 && (mDemo || DEBUG_CASE > 0 ? (haveFix || mTick >= 3) : mFetchDone)) {
            mShownReg = b["reg"] != null ? b["reg"] as String : "";
            mShownTick = mTick;
            pushAlert(new BulletinAlert(b, mTreeline));
        }

        slopeHints();

        // Nassschnee: nur wenn der Bericht ihn für diese Exposition und Höhe nennt, ab Mittag, im oder unter Steilgelände.
        if (System.getClockTime().hour >= WET_HOUR && mTick - mLastWetAlert >= WET_ALERT_PAUSE_S
                && Bulletin.wetHere(b, mAspect, mAlt, mTreeline)
                && ((mSlopeHere != null && mSlopeHere >= 30) || mAbove >= 30)) {
            mLastWetAlert = mTick;
            pushAlert(new WetAlert(mAspect, mLevel));
        }
    }

    // Hang-Hinweise: voraus und oberhalb. Stufe 5 (mLimit -1, Verzicht) warnt ab 30° wie ohne Bericht.
    function slopeHints() as Void {
        if (mLimit == 0) { // Stufe 1: keine Grenze aus der Faustregel
            mAboveExposed = false;
            return;
        }
        var lim = mLimit < 0 ? STEEP_DEG : mLimit;
        if (mSlopeAhead != null && mSlopeAhead >= lim && mTick - mLastSlopeAlert >= SLOPE_ALERT_PAUSE_S) {
            mLastSlopeAlert = mTick;
            pushAlert(new SlopeAlert(mSlopeAhead, mLimit, mLevel, "Steiler Hang voraus"));
        }
        // Hang oberhalb: steiler Hang, aus dem eine Lawine bis hierher reichen kann (Server: Alpha-Winkel 24°, 400 m).
        // Nur beim Hineinkommen melden; steht man selbst im steilen Hang, meldet das schon der Hinweis voraus.
        var exposed = mAbove >= lim && (mSlopeHere == null || mSlopeHere < mAbove - 5);
        if (exposed && !mAboveExposed && mTick - mLastAboveAlert >= ABOVE_ALERT_PAUSE_S) {
            mLastAboveAlert = mTick;
            pushAlert(new SlopeAlert(mAbove, mLimit, mLevel, "Steiler Hang oberhalb"));
        }
        mAboveExposed = exposed;
    }

    // Garmin meldet nicht, ob Hinweise für die App eingeschaltet sind. Darum messen: Bei laufender Aktivität einen
    // Hinweis schicken; wird keiner gezeichnet, sind sie wohl aus (Hauptansicht: „HINWEISE AUS“).
    function checkAlerts(info as Activity.Info) as Void {
        if (AlertProbe.seen) {
            mAlertsOff = false;
            return;
        }
        if (mDebugScreen != 0 || !(WatchUi.DataField has :showAlert)) { return; }
        if (!(info has :timerState) || info.timerState != Activity.TIMER_STATE_ON) { return; }
        if (mProbeTick < 0) {
            mProbeTick = mTick;
            try {
                WatchUi.DataField.showAlert(new NoticeAlert());
            } catch (e) {
                System.println("PROBE failed " + e.getErrorMessage());
            }
        } else if (!mAlertsOff && mTick - mProbeTick >= ALERT_PROBE_S) {
            mAlertsOff = true;
            System.println("ALERTS off");
        }
    }

    function pushAlert(view as FieldAlert) as Void {
        if (mDebugScreen >= 3) {
            return; // Test-Ansicht: Hauptansicht ohne Hinweise fotografieren (3 hell/Theme, 4 dunkel)
        }
        mFieldAlert = view;
        mFieldAlertTick = mTick;
        if (Attention has :vibrate) {
            Attention.vibrate([new Attention.VibeProfile(80, 400), new Attention.VibeProfile(0, 200), new Attention.VibeProfile(80, 400)]);
        }
        if (Attention has :playTone) {
            Attention.playTone(Attention.TONE_ALERT_HI);
        }
        if (WatchUi.DataField has :showAlert) {
            try {
                WatchUi.DataField.showAlert(view);
            } catch (e) {
                System.println("ALERT failed " + e.getErrorMessage());
            }
        }
    }

    function screenMarker(name as String) as Void {
        if (!name.equals(mLastScreen)) {
            mLastScreen = name;
            System.println("SCREEN view=" + name);
        }
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        var bg = (mDebugScreen == 4 || mDebugScreen == 7) ? Graphics.COLOR_BLACK : getBackgroundColor(); // 4 = Hauptansicht dunkel, 7 Aufstieg dunkel
        var fg = (bg == Graphics.COLOR_BLACK) ? Graphics.COLOR_WHITE : Graphics.COLOR_BLACK;
        dc.setColor(fg, bg);
        dc.clear();


        // Test-Ansichten für Sim-Fotos: 1 = Bericht-Hinweis, 2 = Hang-Hinweis, 3 = Hauptansicht ohne Hinweise.
        if (mDebugScreen == 1) {
            screenMarker("bulletin-alert");
            Draw.checkBegin();
            BulletinAlert.drawAlert(dc, mBulletin != null ? mBulletin as Dictionary : TestCases.bulletin(0), mTreeline);
            if (mTick >= 5 && mTick % 3 == 2) { Draw.checkEnd("bulletin-alert"); }
            return;
        }
        if (mDebugScreen == 2) {
            screenMarker("slope-alert");
            var sa = TestCases.slopeAlert(DEBUG_CASE);
            Draw.checkBegin();
            SlopeAlert.drawAlert(dc, sa[0], sa[1], sa[2], DEBUG_CASE == 2 ? "Steiler Hang oberhalb" : "Steiler Hang voraus");
            if (mTick >= 5 && mTick % 3 == 2) { Draw.checkEnd("slope-alert"); }
            return;
        }

        var w = dc.getWidth();
        var h = dc.getHeight();
        var full = (w >= System.getDeviceSettings().screenWidth * 9 / 10) && (h >= System.getDeviceSettings().screenHeight * 6 / 10);
        if (mDebugScreen == 8) {
            screenMarker("notice");
            Draw.checkBegin();
            NoticeAlert.drawAlert(dc);
            if (mTick >= 5 && mTick % 3 == 2) { Draw.checkEnd("notice"); }
            return;
        }
        if (mDebugScreen == 6) {
            screenMarker("wet-alert");
            Draw.checkBegin();
            WetAlert.drawAlert(dc, 4, 3);
            if (mTick >= 5 && mTick % 3 == 2) { Draw.checkEnd("wet-alert"); }
            return;
        }
        // Start-Hinweis auch im Feld selbst: showAlert zeigt Garmin nur, wenn der Nutzer Hinweise für die App eingeschaltet hat.
        if (full && mDebugScreen == 0 && mNoticeFieldTick < 0) {
            mNoticeFieldTick = mTick;
        }
        if (full && mDebugScreen == 0 && mTick - mNoticeFieldTick < NOTICE_FIELD_S) {
            screenMarker("notice-field");
            Draw.checkBegin();
            NoticeAlert.drawAlert(dc);
            if (mTick >= 5 && mTick % 3 == 2) { Draw.checkEnd("notice-field"); }
            return;
        }
        // Garmins Vollbild-Hinweise sind ab Werk aus: Solange keiner nachgewiesen ist, steht die Warnung hier im Feld.
        if (full && mDebugScreen == 0 && mFieldAlert != null && !AlertProbe.seen && mTick - mFieldAlertTick < FIELD_ALERT_S) {
            screenMarker("field-alert");
            (mFieldAlert as FieldAlert).drawIn(dc);
            return;
        }
        // Karte erst zeigen, wenn sie fertig gerechnet ist: Leere Felder sähen aus wie flaches Gelände.
        if (full && mGrid != null && mLL != null && (mGridHere || mDebugScreen == 5) && (mMapMode || mDebugScreen == 5) && SlopeMap.prepare(mGrid as Array, mLimit)) {
            screenMarker("map");
            Draw.checkBegin();
            drawMapView(dc, fg);
            if (mTick >= 5 && mTick % 3 == 2) { Draw.checkEnd("map"); }
        } else if (full) {
            screenMarker(mDebugScreen == 4 ? "main-dark" : "main-full");
            Draw.checkBegin();
            drawFull(dc, fg);
            if (mTick >= 5 && mTick % 3 == 2) { Draw.checkEnd(mDebugScreen == 4 ? "main-dark" : "main-full"); }
        } else {
            screenMarker("main-small");
            drawSmall(dc, fg);
        }
    }

    // Vollbild (Design v5): eine Heldenzahl (Hang voraus) im Hang-Bogen am Rand,
    // darunter Stufe hier und Faustregel, dann der Bericht in einer Zeile. Ganzer Bericht im Bericht-Hinweis.
    // Datenfelder haben wenig Stapelspeicher: jeder Teil in eigener Funktion (Absturz "Stack Overflow" in Lauf 5).
    function drawFull(dc as Graphics.Dc, fg as Number) as Void {
        Draw.gLight = fg == Graphics.COLOR_BLACK;
        drawGauge(dc, fg);
        drawHero(dc, fg);
        drawLevelRow(dc, fg);
        drawInfoRow(dc, fg);
    }

    function gaugeAngle(v as Number) as Number {
        if (v < 0) { v = 0; }
        if (v > GAUGE_MAX) { v = GAUGE_MAX; }
        return 225 - v * 270 / GAUGE_MAX;
    }

    // Hang-Bogen: 0–50° von 7:30 über 12 bis 4:30 Uhr. Dünne Spur grau, ab der Faustregel in Stufenfarbe;
    // Wert als dicker Bogen (bis zur Regel in Vordergrundfarbe, darüber in Stufenfarbe); Regel als Querstrich.
    function drawGauge(dc as Graphics.Dc, fg as Number) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var cy = h / 2;
        var pen = w >= 400 ? 12 : 8;
        var r = (w < h ? w : h) / 2 - 3 - pen / 2;
        var thin = pen / 3;
        var grey = Draw.gLight ? Graphics.COLOR_LT_GRAY : Graphics.COLOR_DK_GRAY;
        var lc = Draw.levelColor(mLevel);
        var lim = mLimit > 0 ? gaugeAngle(mLimit) : (mLimit < 0 ? 225 : -45);
        dc.setPenWidth(thin);
        dc.setColor(grey, Graphics.COLOR_TRANSPARENT);
        if (lim > -45) {
            if (lim < 225) { dc.drawArc(cx, cy, r, Graphics.ARC_CLOCKWISE, 225, lim); }
            dc.setColor(lc, Graphics.COLOR_TRANSPARENT);
            dc.drawArc(cx, cy, r, Graphics.ARC_CLOCKWISE, lim, -45);
        } else {
            dc.drawArc(cx, cy, r, Graphics.ARC_CLOCKWISE, 225, -45);
        }
        // Teilstriche alle 10°
        for (var v = 10; v < GAUGE_MAX; v += 10) {
            var a = Math.toRadians(gaugeAngle(v));
            var c = Math.cos(a);
            var s = -Math.sin(a);
            dc.setColor(grey, Graphics.COLOR_TRANSPARENT);
            dc.setPenWidth(2);
            dc.drawLine(cx + ((r - pen) * c).toNumber(), cy + ((r - pen) * s).toNumber(), cx + ((r - pen * 3 / 2) * c).toNumber(), cy + ((r - pen * 3 / 2) * s).toNumber());
        }
        if (mSlopeAhead != null && mSlopeAhead >= 1) {
            var va = gaugeAngle(mSlopeAhead);
            dc.setPenWidth(pen);
            dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
            var mid = va > lim ? va : lim;
            if (mid < 225) { dc.drawArc(cx, cy, r, Graphics.ARC_CLOCKWISE, 225, mid); }
            if (va < lim) {
                dc.setColor(lc, Graphics.COLOR_TRANSPARENT);
                dc.drawArc(cx, cy, r, Graphics.ARC_CLOCKWISE, lim, va);
            }
        }
        if (mLimit > 0) {
            var a = Math.toRadians(lim);
            var c = Math.cos(a);
            var s = -Math.sin(a);
            dc.setPenWidth(4);
            dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
            dc.drawLine(cx + ((r - pen) * c).toNumber(), cy + ((r - pen) * s).toNumber(), cx + ((r + pen / 2 + 1) * c).toNumber(), cy + ((r + pen / 2 + 1) * s).toNumber());
        }
        dc.setPenWidth(1);
        Draw.gRim = pen * 3 / 2 + 4;
    }

    // Kurzform für den schmalen Kopf runder Uhren, damit nichts mit „…“ abgeschnitten wird.
    function statusShort() as String {
        if (mStatus.equals("Keine Warnregion")) { return "Keine Region"; }
        if (mStatus.equals("Region nicht dabei")) { return "Nicht dabei"; }
        if (mStatus.equals("Bericht abgelaufen")) { return "Abgelaufen"; }
        if (mStatus.equals("Noch kein Bericht")) { return "Noch keiner"; }
        return mStatus;
    }

    // Kopf (Region · Datum bzw. Status), Etikett und die große Zahl.
    function drawHero(dc as Graphics.Dc, fg as Number) as Void {
        var h = dc.getHeight();
        var cx = dc.getWidth() / 2;
        var small = Graphics.FONT_XTINY;
        var grey = Draw.gLight ? Graphics.COLOR_DK_GRAY : Graphics.COLOR_LT_GRAY;
        var climb = mClimb.headCands();
        if (climb != null) {
            // Aufstieg/Abfahrt ersetzt Region · Datum (steht weiter im Bericht-Hinweis).
            var yc = (h * 0.15).toNumber();
            dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
            Draw.text(dc, "kopf", cx, yc, small, Draw.fit(dc, yc, small, climb), Graphics.TEXT_JUSTIFY_CENTER);
        } else if (mBulletin != null) {
            Draw.bulletinHead(dc, mBulletin as Dictionary, fg);
        } else {
            var y0 = (h * 0.15).toNumber();
            dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
            Draw.text(dc, "status", cx, y0, small, Draw.fit(dc, y0, small, [mStatus, statusShort()]), Graphics.TEXT_JUSTIFY_CENTER);
        }
        var ly = (h * 0.245).toNumber();
        dc.setColor(grey, Graphics.COLOR_TRANSPARENT);
        var off = mAlertsOff && mTick % 6 < 3; // im Wechsel mit dem Etikett
        if (off) { dc.setColor(fg, Graphics.COLOR_TRANSPARENT); }
        Draw.text(dc, "etikett", cx, ly, small, off ? "HINWEISE AUS" : "HANG VORAUS", Graphics.TEXT_JUSTIFY_CENTER);
        var ny = (h * 0.39).toNumber();
        if (mSlopeAhead != null) {
            Draw.degrees(dc, cx, ny, mSlopeAhead, Graphics.FONT_NUMBER_HOT, fg);
        } else {
            dc.setColor(grey, Graphics.COLOR_TRANSPARENT);
            Draw.text(dc, "wert", cx, ny, Graphics.FONT_LARGE, "– –", Graphics.TEXT_JUSTIFY_CENTER);
        }
    }

    // Stufe hier als Kachel mit Namen, darunter die Faustregel.
    function drawLevelRow(dc as Graphics.Dc, fg as Number) as Void {
        var h = dc.getHeight();
        var cx = dc.getWidth() / 2;
        var tile = Draw.levelTileSize(dc);
        var gap = tile / 3;
        var name = mBulletin == null ? "Kein Bericht" : Bulletin.levelName(mLevel);
        var nw = dc.getTextWidthInPixels(name, Graphics.FONT_SMALL);
        var x = cx - (tile + gap + nw) / 2;
        var y = (h * 0.555).toNumber();
        Draw.levelTile(dc, x, y - tile / 2, tile, mLevel, Graphics.FONT_SMALL);
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, "stufe", x + tile + gap, y, Graphics.FONT_SMALL, name, Graphics.TEXT_JUSTIFY_LEFT);
        var ry = (h * 0.645).toNumber();
        var small = Graphics.FONT_XTINY;
        Draw.text(dc, "regel", cx, ry, small, Draw.fit(dc, ry, small, [Bulletin.ruleText(mLevel, mLimit), Bulletin.ruleTextShort(mLevel, mLimit)]), Graphics.TEXT_JUSTIFY_CENTER);
    }

    // Bericht in einer Zeile (Berg in Stufenfarben, Grenze, Hauptproblem) und Quelle/DEMO unten.
    function drawInfoRow(dc as Graphics.Dc, fg as Number) as Void {
        var h = dc.getHeight();
        var cx = dc.getWidth() / 2;
        var small = Graphics.FONT_XTINY;
        var grey = Draw.gLight ? Graphics.COLOR_DK_GRAY : Graphics.COLOR_LT_GRAY;
        var qy = (h * 0.835).toNumber();
        if (mBulletin != null) {
            var b = mBulletin as Dictionary;
            var lo = b["lo"] as Number;
            var hi = b["hi"] as Number;
            var bd = Bulletin.boundText(b["bd"], mTreeline);
            var ps = b["p"] as Array;
            var prob = ps.size() > 0 ? Bulletin.problemName((ps[0] as Dictionary)["t"] as String) : "siehe Bericht"; // Dienste ohne Problem-Angabe (Frankreich): nie als „kein Problem“ zeigen
            var info = (lo != hi && bd.length() > 0) ? bd + " · " + prob : prob;
            var iy = (h * 0.74).toNumber();
            var th = dc.getFontHeight(small) * 7 / 10;
            var mw = th;
            // Berg zählt zur Breite: passt die lange Form nicht, nur das Problem.
            var room = Draw.chordW(dc, iy, th + 2) - 2 - 2 * mw - th / 2;
            if (dc.getTextWidthInPixels(info, small) > room) {
                info = Draw.fit(dc, iy, small, [prob]);
            }
            var tw = dc.getTextWidthInPixels(info, small);
            var x = cx - (2 * mw + th / 2 + tw) / 2;
            Draw.mountain(dc, x + mw, iy - th / 2 - 1, iy + th / 2 + 1, mw, lo, hi, fg);
            dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
            Draw.text(dc, "info", x + 2 * mw + th / 2, iy, small, info, Graphics.TEXT_JUSTIFY_LEFT);
        }
        dc.setColor(grey, Graphics.COLOR_TRANSPARENT);
        if (mDemo) {
            Draw.text(dc, "demo", cx, qy, small, "DEMO", Graphics.TEXT_JUSTIFY_CENTER);
        } else if (mBulletin != null) {
            // Quelle immer sichtbar (Lizenz CC BY: Namensnennung); Lizenz voll im Bericht-Hinweis.
            Draw.text(dc, "quelle", cx, qy, small, Draw.fit(dc, qy, small, [Bulletin.sourceTextShort(mBulletin as Dictionary), (mBulletin as Dictionary)["src"] as String]), Graphics.TEXT_JUSTIFY_CENTER);
        }
    }

    // Karte (beim Stehen): Hang-Bogen wie in der Hauptansicht, innen die Hangneigungskarte, oben Stufe und Wert, unten Legende.
    function drawMapView(dc as Graphics.Dc, fg as Number) as Void {
        Draw.gLight = fg == Graphics.COLOR_BLACK;
        drawGauge(dc, fg);
        var h = dc.getHeight();
        var cx = dc.getWidth() / 2;
        var ll = mLL as Array;
        SlopeMap.draw(dc, mGrid as Array, ll, mHeading, cx, (h * 0.47).toNumber(), (h * 0.27).toNumber(), fg, mLimit);
        drawMapTop(dc, fg);
        SlopeMap.legend(dc, cx, (h * 0.8).toNumber(), fg);
    }

    function drawMapTop(dc as Graphics.Dc, fg as Number) as Void {
        var h = dc.getHeight();
        var cx = dc.getWidth() / 2;
        var y = (h * 0.135).toNumber();
        var tile = Draw.levelTileSize(dc) * 8 / 10;
        var gap = tile / 3;
        var font = Graphics.FONT_SMALL;
        var txt = mSlopeAhead == null ? "--" : mSlopeAhead.format("%d") + "°";
        if (mBulletin == null) {
            font = Graphics.FONT_XTINY; // ohne Bericht: ausschreiben, ein Strich allein wirkt wie „keine Gefahr“
            txt = "Kein Bericht"; // die Neigung zeigt der Bogen, für beides ist oben im Kreis kein Platz
        }
        var tw = dc.getTextWidthInPixels(txt, font);
        var x = cx - (tile + gap + tw) / 2;
        Draw.levelTile(dc, x, y - tile / 2, tile, mLevel, Graphics.FONT_XTINY);
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, "wert", x + tile + gap, y, font, txt, Graphics.TEXT_JUSTIFY_LEFT);
    }

    // Kleines Feld: Stufe als Kachel, Hang voraus und Grenze.
    function drawSmall(dc as Graphics.Dc, fg as Number) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var s = (h * 0.55).toNumber();
        if (s > w / 3) { s = w / 3; }
        Draw.levelTile(dc, w / 2 - s - 4, (h - s) / 2, s, mLevel, Graphics.FONT_SMALL);
        var over = mSlopeAhead != null && mLimit > 0 && mSlopeAhead > mLimit;
        dc.setColor(over ? Draw.levelColor(3) : fg, Graphics.COLOR_TRANSPARENT);
        var txt = (mSlopeAhead == null ? "--" : mSlopeAhead.format("%d")) + "°";
        if (mLimit > 0) { txt += "/" + mLimit.format("%d"); }
        dc.drawText(w / 2 + 2, h / 2, Graphics.FONT_SMALL, txt, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
    }
}

// Vollbild-Hinweis mit dem Lawinenbericht (Idee 1).
// Vollbild-Warnung, die sich auch im Datenfeld selbst zeichnen kann.
class FieldAlert extends WatchUi.DataFieldAlert {
    function initialize() {
        DataFieldAlert.initialize();
    }

    function drawIn(dc as Graphics.Dc) as Void {
    }
}

class BulletinAlert extends FieldAlert {
    var mB as Dictionary;
    var mT as Number;

    function initialize(b as Dictionary, treelineM as Number) {
        FieldAlert.initialize();
        mB = b;
        mT = treelineM;
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        System.println("SCREEN view=bulletin-alert");
        AlertProbe.seen = true;
        drawAlert(dc, mB, mT);
    }

    function drawIn(dc as Graphics.Dc) as Void {
        drawAlert(dc, mB, mT);
    }

    static function drawAlert(dc as Graphics.Dc, b as Dictionary, treelineM as Number) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        Draw.gLight = false;
        Draw.rim(dc, b["hi"] as Number, b["lo"] as Number);
        Draw.bulletin(dc, b, treelineM, Graphics.COLOR_WHITE, true);
        var h = dc.getHeight();
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, "selbst", dc.getWidth() / 2, (h * 0.765).toNumber(), Graphics.FONT_XTINY, "Selbst beurteilen", Graphics.TEXT_JUSTIFY_CENTER);
        if (Draw.gDemo) {
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            Draw.text(dc, "demo", dc.getWidth() / 2, (h * 0.91).toNumber(), Graphics.FONT_XTINY, "DEMO", Graphics.TEXT_JUSTIFY_CENTER);
        }
    }
}

// Vollbild-Hinweis: Hang voraus steiler als die Faustregel (Idee 3). Neutral formuliert, kein Freigabe-Zustand.
class SlopeAlert extends FieldAlert {
    var mSlope as Number;
    var mLimit as Number;
    var mLevel as Number;
    var mTitle as String;

    function initialize(slope as Number, limit as Number, level as Number, title as String) {
        FieldAlert.initialize();
        mSlope = slope;
        mLimit = limit;
        mLevel = level;
        mTitle = title;
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        System.println("SCREEN view=slope-alert");
        AlertProbe.seen = true;
        drawAlert(dc, mSlope, mLimit, mLevel, mTitle);
    }

    function drawIn(dc as Graphics.Dc) as Void {
        drawAlert(dc, mSlope, mLimit, mLevel, mTitle);
    }

    static function drawAlert(dc as Graphics.Dc, slope as Number, limit as Number, level as Number, title as String) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var small = Graphics.FONT_XTINY;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        Draw.gLight = false;
        Draw.rim(dc, level, level);

        // Titel weiß (Rot auf Schwarz ist in der Sonne die schwächste Farbe), Zahl in Stufenfarbe.
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, "titel", cx, (h * 0.17).toNumber(), small, Draw.fit(dc, (h * 0.17).toNumber(), small, [title, title.equals("Steiler Hang oberhalb") ? "Hang oberhalb" : title]), Graphics.TEXT_JUSTIFY_CENTER);
        // Zahl weiß (Rot auf Schwarz hat nur 5:1), die Stufenfarbe trägt der Ring.
        Draw.degrees(dc, cx, (h * 0.35).toNumber(), slope, Graphics.FONT_NUMBER_HOT, Graphics.COLOR_WHITE);

        // Stufe als Kachel mit Namen, mittig.
        var tile = dc.getFontHeight(Graphics.FONT_SMALL);
        var gap = tile / 3;
        var name = level == 0 ? "Kein Bericht" : Bulletin.levelName(level);
        var nw = dc.getTextWidthInPixels(name, Graphics.FONT_SMALL);
        var x = cx - (tile + gap + nw) / 2;
        var y = (h * 0.535).toNumber();
        Draw.levelTile(dc, x, y - tile / 2, tile, level, Graphics.FONT_SMALL);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, "stufe", x + tile + gap, y, Graphics.FONT_SMALL, name, Graphics.TEXT_JUSTIFY_LEFT);

        // Regelblock mit Luft.
        var scope = level == 0 ? "Lawinenlage unbekannt" : (level == 5 ? "Gefahr überall" : "gilt: " + Bulletin.limitScope(level));
        var ry = (h * 0.64).toNumber();
        Draw.text(dc, "regel", cx, ry, small, Draw.fit(dc, ry, small, [Bulletin.ruleText(level, limit), Bulletin.ruleTextShort(level, limit)]), Graphics.TEXT_JUSTIFY_CENTER);
        Draw.text(dc, "bereich", cx, (h * 0.725).toNumber(), small, title.equals("Steiler Hang oberhalb") ? "kann bis hierher reichen" : scope, Graphics.TEXT_JUSTIFY_CENTER);
        Draw.text(dc, "selbst", cx, (h * 0.815).toNumber(), small, "Selbst beurteilen", Graphics.TEXT_JUSTIFY_CENTER);
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        if (Draw.gDemo) {
            Draw.text(dc, "demo", cx, (h * 0.9).toNumber(), small, "DEMO", Graphics.TEXT_JUSTIFY_CENTER);
        } else {
            // Quelle der Hangneigung (Copernicus DEM: Namensnennung Pflicht, volle Angabe im Store-Text).
            var qy = (h * 0.9).toNumber();
            Draw.text(dc, "quelle", cx, qy, small, Draw.fit(dc, qy, small, ["Gelände: Copernicus DEM", "Copernicus DEM", "Copernicus"]), Graphics.TEXT_JUSTIFY_CENTER);
        }
    }
}

// Hinweis Nassschnee: nur wenn der Bericht Nassschnee für Exposition und Höhe nennt, ab Mittag.
class WetAlert extends FieldAlert {
    var mAspect as Number;
    var mLevel as Number;

    function initialize(aspect as Number, level as Number) {
        FieldAlert.initialize();
        mAspect = aspect;
        mLevel = level;
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        System.println("SCREEN view=wet-alert");
        AlertProbe.seen = true;
        drawAlert(dc, mAspect, mLevel);
    }

    function drawIn(dc as Graphics.Dc) as Void {
        drawAlert(dc, mAspect, mLevel);
    }

    static function drawAlert(dc as Graphics.Dc, aspect as Number, level as Number) as Void {
        var h = dc.getHeight();
        var cx = dc.getWidth() / 2;
        var small = Graphics.FONT_XTINY;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        Draw.gLight = false;
        Draw.rim(dc, level, level);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, "titel", cx, (h * 0.19).toNumber(), small, "Nassschnee", Graphics.TEXT_JUSTIFY_CENTER);
        var names = ["Nordhang", "Nordosthang", "Osthang", "Südosthang", "Südhang", "Südwesthang", "Westhang", "Nordwesthang"];
        var nm = (aspect >= 0 && aspect < 8) ? names[aspect] as String : "Hang";
        var y = (h * 0.34).toNumber();
        Draw.text(dc, "hang", cx, y, Graphics.FONT_MEDIUM, Draw.fit(dc, y, Graphics.FONT_MEDIUM, [nm, nm.substring(0, 4) + "."]), Graphics.TEXT_JUSTIFY_CENTER);
        Draw.text(dc, "bericht", cx, (h * 0.48).toNumber(), small, "laut Bericht betroffen", Graphics.TEXT_JUSTIFY_CENTER);
        Draw.text(dc, "zeit", cx, (h * 0.57).toNumber(), small, "Erwärmung am Nachmittag", Graphics.TEXT_JUSTIFY_CENTER);
        Draw.text(dc, "frueh", cx, (h * 0.66).toNumber(), small, "Früh zurück", Graphics.TEXT_JUSTIFY_CENTER);
        Draw.text(dc, "selbst", cx, (h * 0.75).toNumber(), small, "Selbst beurteilen", Graphics.TEXT_JUSTIFY_CENTER);
    }
}

// Hinweis beim Start: Die App informiert nur, sie beurteilt keine Lawinengefahr.
class NoticeAlert extends WatchUi.DataFieldAlert {
    function initialize() {
        DataFieldAlert.initialize();
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        System.println("SCREEN view=notice");
        AlertProbe.seen = true;
        drawAlert(dc);
    }

    static function drawAlert(dc as Graphics.Dc) as Void {
        var h = dc.getHeight();
        var cx = dc.getWidth() / 2;
        var small = Graphics.FONT_XTINY;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        Draw.gLight = false;
        Draw.rim(dc, 0, 0);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        var y = (h * 0.24).toNumber();
        Draw.text(dc, "titel", cx, y, Graphics.FONT_SMALL, "Nur zur Info", Graphics.TEXT_JUSTIFY_CENTER);
        y = (h * 0.40).toNumber();
        Draw.text(dc, "z1", cx, y, small, Draw.fit(dc, y, small, ["Erkennt keine Lawinengefahr", "Erkennt keine Gefahr"]), Graphics.TEXT_JUSTIFY_CENTER);
        y = (h * 0.50).toNumber();
        Draw.text(dc, "z2", cx, y, small, Draw.fit(dc, y, small, ["Sagt nie: Hang ist sicher", "Kein Hang ist sicher"]), Graphics.TEXT_JUSTIFY_CENTER);
        y = (h * 0.60).toNumber();
        Draw.text(dc, "z3", cx, y, small, Draw.fit(dc, y, small, ["Neigung kann abweichen", "Werte ungenau"]), Graphics.TEXT_JUSTIFY_CENTER);
        y = (h * 0.71).toNumber();
        Draw.text(dc, "selbst", cx, y, Graphics.FONT_SMALL, Draw.fit(dc, y, Graphics.FONT_SMALL, ["Entscheide selbst", "Du entscheidest", "Selbst prüfen"]), Graphics.TEXT_JUSTIFY_CENTER);
    }
}

// Wurde in dieser Aktivität schon ein Vollbild-Hinweis gezeichnet?
module AlertProbe {
    var seen as Boolean = false;
}
