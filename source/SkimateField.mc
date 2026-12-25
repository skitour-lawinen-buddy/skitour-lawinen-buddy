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
    const FETCH_RETRY_S = 120;    // nach Fehler erneut versuchen
    const EXPIRED_S = 60;         // Bericht abgelaufen: der neue ist meist gleich da
    const FETCH_REFRESH_S = 3600; // stündlich auffrischen (Abendbericht, Zwischenausgabe)
    const AREA_REFETCH_M = 4000.0; // neu laden, sobald man so weit von der Mitte weg ist (geladen sind rund 10 km)
    // Gelände (Hangneigung) als Raster um die Position; neu holen, wenn man sich vom Rastermittelpunkt entfernt.
    const TILE_GAP_S = 8;
    const TILE_RETRY_S = 180;
    const TILE_SHOW_S = 40; // so lange nach der letzten Kachel bleibt die Lade-Anzeige
    const TILE_DONE_S = 16; // „Gelände geladen“
    const TERRAIN_REFETCH_M = 90.0; // Raster reicht 300 m in jede Richtung, die Karte zeigt 200 m
    const MAP_MAX_M = 105.0; // weiter weg von der Rastermitte hätte die Karte am Rand Lücken, die wie flach aussehen: keine Karte
    const TERRAIN_RETRY_S = 60;
    const ALT_NEAR_M = 120.0; // so nah an der Rastermitte gilt deren Geländehöhe als Vergleich
    const ALT_OFF_M = 150;    // mehr Abweichung: Höhenmesser falsch eingestellt (am 45°-Hang sind auf 120 m schon 120 m normal)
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
    var mDemZ as Number? = null; // Höhe laut Geländemodell in der Rastermitte
    var mAltErr as Number = 0;   // zuletzt gemessen: Höhenmesser minus Gelände; gilt weiter, wenn unterwegs der Empfang fehlt
    var mTerrFetching as Boolean = false;
    var mTerrLastTry as Number = -100000;
    var mTerrFailed as Boolean = false;
    var mAreaFails as Number = 0; // Fehlversuche nacheinander
    var mTerrFails as Number = 0;
    var mGridHere as Boolean = false; // Position liegt im feinen Raster (nur dann Karte)
    var mTileFetching as Boolean = false;
    var mTileAt as Array? = null; // angefragte Kachel (Mitte)
    var mTileMask as Number = 0;       // welche der neun Kacheln da sind (Anzeige beim ersten Laden)
    var mTileOkTick as Number = -1000; // letzte geladene Kachel
    var mTileDoneTick as Number = -1;  // seit wann alles da ist; danach keine Lade-Anzeige mehr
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
    var mQueue as Array<FieldAlert> = [] as Array<FieldAlert>; // wartende Hinweise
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
        var galt = mBulletin != null;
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
                mRefreshS = EXPIRED_S;
                if (galt) { // gerade eben abgelaufen
                    var t = mTick - EXPIRED_S + Net.spread();
                    if (t > mLastTry) { mLastTry = t; }
                }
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
            mRefreshS = FETCH_RETRY_S;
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
            Communications.makeWebRequest(Net.url(0, "/area"), q,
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
        Net.result(0, code);
        if (code == 200 && Area.valid(data)) {
            mArea = data as Dictionary;
            mFetchedAt = mTick;
            mAreaFails = 0;
            try {
                Application.Storage.setValue("area", data as Dictionary);
                Application.Storage.deleteValue("bulletin"); // Format bis 0.8.1
            } catch (e) {
                System.println("AREA nicht gespeichert " + e.getErrorMessage());
            }
        } else {
            mAreaFails = code == 429 && mAreaFails < 3 ? 3 : mAreaFails + 1; // 429 = zu viele Anfragen: gleich 60 s warten
        }
        if (mArea == null) {
            // -104 = keine Bluetooth-Verbindung zum Handy; andere negative Codes: kein Netz oder Zeitüberschreitung.
            mStatus = code == -104 ? "Kein Handy" : (code < 0 ? "Kein Netz" : "Server-Fehler");
        }
        WatchUi.requestUpdate();
    }

    // Nach Fehlern erst schnell, dann seltener nachfragen: 15, 30, 60 s, dann max. Beim Losgehen fehlt das Handy oft nur kurz.
    function retryS(fails as Number, max as Number) as Number {
        if (fails < 1 || fails > 3) { return max; }
        var w = 15 << (fails - 1);
        return w < max ? w : max;
    }

    function fetchTerrain(ll as Array) as Void {
        mTerrFetching = true;
        mTerrLastTry = mTick;
        try {
            Communications.makeWebRequest(Net.url(1, "/terrain"),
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
        Net.result(1, code);
        var g = null;
        if (code == 200 && data instanceof Dictionary) {
            g = Terrain.fromServer(data);
        }
        mTerrFailed = g == null;
        mTerrFails = g == null ? (code == 429 && mTerrFails < 3 ? 3 : mTerrFails + 1) : 0;
        if (g != null) {
            mGrid = g;
            var z = (data as Dictionary)["z"];
            mDemZ = z instanceof Number ? z : null;
        }
        WatchUi.requestUpdate();
    }

    function fetchTile(at as Array) as Void {
        mTileFetching = true;
        mTileLastTry = mTick;
        mTileAt = at;
        try {
            Communications.makeWebRequest(Net.url(2, "/tile"),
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
        if (ok) { mTileOkTick = mTick; }
        Net.result(2, code);
        System.println("TILE code=" + code + " gespeichert=" + Tiles.index().size());
    }

    function loadSettings() as Void {
        var t = Application.Properties.getValue("treelineM");
        if (t instanceof Number) { mTreeline = t; }
        var d = Application.Properties.getValue("demoMode2");
        if (d instanceof Boolean) { mDemo = d; }
        mDebugScreen = DEBUG_SCREEN;
        Draw.gDemo = mDemo;
        Horizon.gSrc = mBulletin == null ? "" : Bulletin.sourceTextShort(mBulletin as Dictionary);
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
            mAreaFails += 1;
            Net.result(0, 0);
            if (mArea == null) { mStatus = "Kein Netz"; }
        }
        if (mTerrFetching && mTick - mTerrLastTry >= REQUEST_LOST_S) {
            System.println("TERRAIN verloren");
            mTerrFetching = false;
            mTerrFailed = true;
            mTerrFails += 1;
            Net.result(1, 0);
        }
        if (mTileFetching && mTick - mTileLastTry >= REQUEST_LOST_S) {
            Net.result(2, 0);
            mTileFetching = false;
            mTileWaitS = TILE_RETRY_S;
        }
        checkAlerts(info);
        nextAlert();
        var haveFix = false;
        var haveAlt = false;
        if (info has :altitude && info.altitude != null) {
            mAlt = (info.altitude as Float).toNumber();
            haveAlt = true;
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
                if (!mFetching && mTick - mLastTry >= retryS(mAreaFails, mAreaFails == 0 ? EXPIRED_S : FETCH_RETRY_S) && (mArea == null || mTick - mFetchedAt >= mRefreshS
                        || Area.distance(mArea as Dictionary, ll[0] as Double, ll[1] as Double) > AREA_REFETCH_M)) {
                    fetchArea(ll);
                }
            } else {
                mBulletin = null; // ohne Position gilt kein Bericht
            }
        }
        if (!mDemo && DEBUG_CASE == 0 && ll != null && !mFetching && !mTerrFetching
                && mTick - mTerrLastTry >= (mTerrFailed ? retryS(mTerrFails, TERRAIN_RETRY_S) : TERRAIN_MIN_GAP_S)
                && (mGrid == null || Terrain.distance(mGrid, ll[0], ll[1]) > TERRAIN_REFETCH_M)) {
            fetchTerrain(ll);
        }
        // Erst Bericht und feines Gelände, dann in Ruhe die Kacheln für unterwegs ohne Empfang.
        if (!mDemo && DEBUG_CASE == 0 && ll != null && mArea != null && !mFetching && !mTerrFetching && !mTileFetching
                && mTick - mTileLastTry >= mTileWaitS) {
            var fehlt = Tiles.nextMissing(ll[0] as Double, ll[1] as Double);
            mTileMask = Tiles.mask(ll[0] as Double, ll[1] as Double);
            if (fehlt != null) {
                fetchTile(fehlt);
            } else {
                if (mTileDoneTick < 0) { mTileDoneTick = mTick; }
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
                mGridHere = Terrain.distance(mGrid as Array, ll[0], ll[1]) <= MAP_MAX_M;
            }
            // Karte dreht mit: Kompass der Uhr (auch im Stehen), sonst GPS-Richtung. Sim mit fester Position: fest Südost.
            mHeading = DEBUG_POS ? 2.4 : hd; // Sim: fest Südost
            // Stehen = Entscheidungspunkt: dann die Karte. Gehen: die große Zahl.
            if (sp == null || sp < 0.5) { mStill += 1; mMove = 0; } else { mMove += 1; mStill = 0; }
            // Nur beim ersten Laden wartet die Karte, sonst sieht im Stehen niemand „Gelände geladen“.
            var first = mTileDoneTick < 0 || mTick - mTileDoneTick < TILE_DONE_S;
            if (first && loadingNow()) { mMapMode = false; } else if (mStill >= MAP_STILL_S) { mMapMode = true; }
            if (mMove >= MAP_MOVE_S) { mMapMode = false; }
        }
        if (!mDemo && ll != null) { checkAltitude(ll, haveAlt); }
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
        mLevel = Bulletin.levelNear(b, mAlt, mTreeline);
        if (altOff()) { // Höhenmesser unglaubwürdig: im Zweifel die höhere der beiden Stufen
            var l2 = Bulletin.levelNear(b, mAlt - mAltErr, mTreeline);
            if (l2 > mLevel) { mLevel = l2; }
        }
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
                && (Bulletin.wetHere(b, mAspect, mAlt, mTreeline) || (altOff() && Bulletin.wetHere(b, mAspect, mAlt - mAltErr, mTreeline)))
                && ((mSlopeHere != null && mSlopeHere >= 30) || mAbove >= 30)) {
            mLastWetAlert = mTick;
            pushAlert(new WetAlert(mAspect, mLevel));
        }
    }

    // Höhenmesser gegen das Geländemodell. Ein falsch eingestellter Höhenmesser würde sonst die Stufe der falschen Höhe zeigen.
    function checkAltitude(ll as Array, haveAlt as Boolean) as Void {
        if (mDemZ == null || mGrid == null || Terrain.distance(mGrid as Array, ll[0] as Double, ll[1] as Double) > ALT_NEAR_M) {
            return;
        }
        if (haveAlt) {
            mAltErr = mAlt - (mDemZ as Number);
        } else {
            mAlt = mDemZ as Number; // Uhr nennt keine Höhe: die des Geländes
            mAltErr = 0;
        }
    }

    function altOff() as Boolean {
        return mAltErr.abs() > ALT_OFF_M;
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

    // Hinweise nacheinander: Jeder steht FIELD_ALERT_S, der nächste wartet. Nur „Steiler Hang voraus“ kommt sofort (in der Abfahrt
    // zählt jede Sekunde); der unterbrochene Hinweis kommt danach noch einmal.
    function pushAlert(view as FieldAlert) as Void {
        if (mDebugScreen >= 3) {
            return; // Test-Ansicht: Hauptansicht ohne Hinweise fotografieren (3 hell/Theme, 4 dunkel)
        }
        var busy = mFieldAlert != null && mTick - mFieldAlertTick < FIELD_ALERT_S;
        var urgent = view instanceof SlopeAlert && !(view as SlopeAlert).isAbove();
        if (noticeOn()) { // der Start-Hinweis steht noch im Feld und würde ihn verdecken
            if (mQueue.size() < 3) { mQueue = urgent ? ([view] as Array<FieldAlert>).addAll(mQueue) as Array<FieldAlert> : mQueue.add(view); }
            return;
        }
        if (busy && !urgent) {
            if (mQueue.size() < 3) { mQueue.add(view); }
            return;
        }
        if (busy) { mQueue = ([mFieldAlert as FieldAlert] as Array<FieldAlert>).addAll(mQueue) as Array<FieldAlert>; }
        present(view);
    }

    function noticeOn() as Boolean {
        return mNoticeFieldTick >= 0 && mTick - mNoticeFieldTick < NOTICE_FIELD_S;
    }

    function nextAlert() as Void {
        if (mQueue.size() == 0 || noticeOn() || (mFieldAlert != null && mTick - mFieldAlertTick < FIELD_ALERT_S)) { return; }
        var v = mQueue[0];
        mQueue = mQueue.slice(1, null) as Array<FieldAlert>;
        present(v);
    }

    function present(view as FieldAlert) as Void {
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
        // AMOLED immer schwarz (Akku, Aussehen), sonst wie in der Uhr eingestellt. Test: 4 = Hauptansicht dunkel, 7 Aufstieg dunkel.
        var bg = (Horizon.amoled() || mDebugScreen == 4 || mDebugScreen == 7) ? Graphics.COLOR_BLACK : getBackgroundColor();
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

    // Vollbild (Design v6 „Horizont“, source/Horizon.mc): oben das Gelände, unten der amtliche Bericht.
    // Datenfelder haben wenig Stapelspeicher: jeder Teil in eigener Funktion (Absturz "Stack Overflow" in Lauf 5).
    function drawFull(dc as Graphics.Dc, fg as Number) as Void {
        Draw.gLight = fg == Graphics.COLOR_BLACK;
        Horizon.arc(dc, mSlopeAhead, -1, fg);
        if (mSlopeAhead != null) {
            Horizon.valueAndHill(dc, mSlopeAhead as Number, mLimit, fg);
        } else {
            Horizon.row(dc, "wert", 0.395, ["– –"], Horizon.grey(3, fg));
        }
        drawHead(dc, fg);
        Horizon.line(dc, fg);
        drawReport(dc, fg);
    }

    // Kurzform für den schmalen Kopf runder Uhren, damit nichts mit „…“ abgeschnitten wird.
    function statusShort() as String {
        if (mStatus.equals("Keine Warnregion")) { return "Keine Region"; }
        if (mStatus.equals("Region nicht dabei")) { return "Nicht dabei"; }
        if (mStatus.equals("Bericht abgelaufen")) { return "Abgelaufen"; }
        if (mStatus.equals("Noch kein Bericht")) { return "Noch keiner"; }
        return mStatus;
    }

    // Beim ersten Laden zeigt der Kopf im Wechsel mit der Region, wie viel Gelände schon auf der Uhr ist.
    function showLoading() as Boolean {
        return mTick % 8 < 4 && loadingNow();
    }

    function loadingNow() as Boolean {
        if (mBulletin == null) { return false; }
        if (mTileDoneTick >= 0) { return mTileMask != 0 && mTick - mTileDoneTick < TILE_DONE_S; }
        if (mTileOkTick < 0) { return mTileFetching; } // die erste ist gerade unterwegs
        return mTick - mTileOkTick < TILE_SHOW_S;
    }

    // Kopf: Laden, Aufstieg, Region · Datum oder Status; darunter das Etikett der Zahl.
    function drawHead(dc as Graphics.Dc, fg as Number) as Void {
        var climb = mClimb.headCands();
        if (showLoading()) {
            Horizon.loading(dc, mTileMask, mTileDoneTick >= 0, 0.165, fg);
        } else if (climb != null) {
            Horizon.row(dc, "kopf", 0.165, climb, fg); // ersetzt Region · Datum (steht weiter im Bericht-Hinweis)
        } else if (mBulletin != null) {
            Draw.bulletinHead(dc, mBulletin as Dictionary, Horizon.grey(3, fg), Horizon.font(Horizon.F_TEXT), 0.165);
        } else {
            Horizon.row(dc, "status", 0.165, [mStatus, statusShort()], fg);
        }
        // Im Wechsel mit dem Etikett, je 3 s: Hinweise aus, Höhenmesser falsch.
        var label = "HANG VORAUS";
        if (mAlertsOff && mTick % 6 < 3) { label = "HINWEISE AUS"; }
        if (altOff() && mBulletin != null && (mAlertsOff ? mTick % 12 >= 9 : mTick % 6 < 3)) { label = "HÖHE PRÜFEN"; }
        var off = !label.equals("HANG VORAUS");
        Horizon.line1(dc, "etikett", 0.236, [label], off ? fg : Horizon.grey(4, fg), Horizon.font(Horizon.F_LABEL));
    }

    // Unten: Stufe hier, Faustregel, Hauptproblem, Quelle.
    function drawReport(dc as Graphics.Dc, fg as Number) as Void {
        var over = mSlopeAhead != null && mLimit > 0 && (mSlopeAhead as Number) >= mLimit;
        Horizon.level(dc, mLevel, mBulletin == null ? "Kein Bericht" : Bulletin.levelName(mLevel), fg);
        var rule = [Bulletin.ruleText(mLevel, mLimit), Bulletin.ruleTextShort(mLevel, mLimit)];
        if (over || mLimit < 0) {
            Horizon.bold(dc, "regel", 0.732, rule, fg);
        } else {
            Horizon.row(dc, "regel", 0.732, rule, mLimit == 0 ? fg : Horizon.grey(3, fg));
        }
        if (mBulletin != null) {
            Horizon.problem(dc, mBulletin as Dictionary, mTreeline, 0.805, fg);
        }
        if (mDemo) {
            Horizon.row(dc, "demo", 0.878, ["DEMO"], fg);
        } else if (mBulletin != null) {
            // Quelle immer sichtbar (Lizenz CC BY: Namensnennung); Lizenz voll im Bericht-Hinweis.
            Horizon.row(dc, "quelle", 0.878, [Bulletin.sourceTextShort(mBulletin as Dictionary), (mBulletin as Dictionary)["src"] as String], Horizon.grey(4, fg));
        }
    }

    // Karte (beim Stehen) über das ganze Display: oben Neigung und Stufe, unten Legende und Quelle.
    function drawMapView(dc as Graphics.Dc, fg as Number) as Void {
        Draw.gLight = fg == Graphics.COLOR_BLACK;
        Draw.gRim = 0;
        SlopeMap.draw(dc, mGrid as Array, mLL as Array, mHeading, fg, mLimit);
        drawMapTop(dc, fg);
        SlopeMap.foot(dc, mBulletin == null ? "" : (mBulletin as Dictionary)["src"] as String, fg);
    }

    function drawMapTop(dc as Graphics.Dc, fg as Number) as Void {
        var h = dc.getHeight();
        var cx = dc.getWidth() / 2;
        var y = (h * 0.15).toNumber();
        var tile = h * 85 / 1000;
        var gap = tile / 3;
        var font = Horizon.font(Horizon.F_NAME);
        var small = Horizon.font(Horizon.F_BOLD);
        var txt = mSlopeAhead == null ? "--" : mSlopeAhead.format("%d") + "°";
        // Ohne Bericht ausschreiben: ein Strich allein wirkt wie „keine Gefahr“.
        var name = mBulletin == null ? "Kein Bericht" : Bulletin.levelName(mLevel);
        var tw = dc.getTextWidthInPixels(txt, font);
        var nw = dc.getTextWidthInPixels(name, small);
        var tot = tw + gap + tile + gap / 2 + nw;
        var ph = dc.getFontHeight(font) * 95 / 100;
        var x = cx - tot / 2;
        dc.setColor(fg == Graphics.COLOR_BLACK ? Graphics.COLOR_WHITE : Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(x - ph / 3, y - ph / 2, tot + ph * 2 / 3, ph, ph / 2);
        Draw.levelTile(dc, x + tw + gap, y - tile / 2, tile, mLevel, Horizon.font(Horizon.F_WORD));
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, "wert", x, y, font, txt, Graphics.TEXT_JUSTIFY_LEFT);
        Draw.text(dc, "stufe", x + tw + gap + tile + gap / 2, y, small, name, Graphics.TEXT_JUSTIFY_LEFT);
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
        BulletinView.draw(dc, b, treelineM);
        var h = dc.getHeight();
        if (Draw.gDemo) {
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            Draw.text(dc, "demo", dc.getWidth() / 2, (h * 0.05).toNumber(), Graphics.FONT_XTINY, "DEMO", Graphics.TEXT_JUSTIFY_CENTER);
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

    function isAbove() as Boolean { return mTitle.equals("Steiler Hang oberhalb"); }

    function onUpdate(dc as Graphics.Dc) as Void {
        System.println("SCREEN view=slope-alert");
        AlertProbe.seen = true;
        drawAlert(dc, mSlope, mLimit, mLevel, mTitle);
    }

    function drawIn(dc as Graphics.Dc) as Void {
        drawAlert(dc, mSlope, mLimit, mLevel, mTitle);
    }

    static function drawAlert(dc as Graphics.Dc, slope as Number, limit as Number, level as Number, title as String) as Void {
        var fg = Graphics.COLOR_WHITE;
        var col = Horizon.slopeColor(slope, fg);
        var above = title.equals("Steiler Hang oberhalb");
        dc.setColor(fg, Graphics.COLOR_BLACK);
        dc.clear();
        Draw.gLight = false;
        Horizon.arc(dc, slope, col, fg);
        Horizon.valueAndHill(dc, slope, limit, fg);
        Horizon.pill(dc, 0.195, [title, above ? "Hang oberhalb" : "Steiler Hang"], col);
        Horizon.line(dc, fg);
        Horizon.level(dc, level, level == 0 ? "Kein Bericht" : Bulletin.levelName(level), fg);
        // Zwei Zeilen: die Faustregel, dann was sie hier bedeutet.
        var scope = above ? "kann bis hierher reichen" : (level == 0 ? "Lawinenlage unbekannt" : (level == 5 ? "Gefahr überall" : "gilt: " + Bulletin.limitScope(level)));
        Horizon.bold(dc, "regel", 0.732, [Bulletin.ruleText(level, limit), Bulletin.ruleTextShort(level, limit)], fg);
        Horizon.row(dc, "bereich", 0.797, [scope], Horizon.grey(3, fg));
        Horizon.judge(dc, 0.873, fg);
        Horizon.source(dc, fg);
        // Quelle der Hangneigung (Copernicus DEM) steht auf der Karte und voll im Store-Text.
        if (Draw.gDemo) { Horizon.row(dc, "demo", 0.09, ["DEMO"], fg); }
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

    // Oben die Hangrichtung mit Rose, unten Stufe und Faustregel wie in den anderen Ansichten.
    static function drawAlert(dc as Graphics.Dc, aspect as Number, level as Number) as Void {
        var fg = Graphics.COLOR_WHITE;
        dc.setColor(fg, Graphics.COLOR_BLACK);
        dc.clear();
        Draw.gLight = false;
        Draw.gRim = 2;
        Horizon.pill(dc, 0.115, ["Nassschnee"], Draw.levelColor(level));
        drawAspect(dc, aspect, level, fg);
        Horizon.line(dc, fg);
        Horizon.level(dc, level, Bulletin.levelName(level), fg);
        var lim = Bulletin.slopeLimit(level);
        Horizon.bold(dc, "regel", 0.732, [Bulletin.ruleText(level, lim), Bulletin.ruleTextShort(level, lim)], fg);
        // Regel der App (ab Mittag), nicht aus dem Bericht: deshalb hier unten bei der Faustregel.
        Horizon.row(dc, "zeit", 0.797, ["Erwärmung am Nachmittag"], Horizon.grey(3, fg));
        Horizon.judge(dc, 0.873, fg);
        Horizon.source(dc, fg);
    }

    static function drawAspect(dc as Graphics.Dc, aspect as Number, level as Number, fg as Number) as Void {
        var h = dc.getHeight();
        var known = aspect >= 0 && aspect < 8;
        var names = ["Nordhang", "NO-Hang", "Osthang", "SO-Hang", "Südhang", "SW-Hang", "Westhang", "NW-Hang"];
        Draw.aspectRose(dc, h * 27 / 100, h * 385 / 1000, h * 12 / 100, known ? 1 << aspect : 0, Draw.levelColor(level), fg);
        var x = h * 45 / 100;
        dc.setColor(Horizon.grey(3, fg), Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, "bericht", x, h * 285 / 1000, Horizon.font(Horizon.F_TEXT), "laut Bericht", Graphics.TEXT_JUSTIFY_LEFT);
        Draw.text(dc, "betroffen", x, h * 455 / 1000, Horizon.font(Horizon.F_TEXT), "betroffen", Graphics.TEXT_JUSTIFY_LEFT);
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, "hang", x, h * 37 / 100, Horizon.font(Horizon.F_NAME), known ? names[aspect] as String : "Hang", Graphics.TEXT_JUSTIFY_LEFT);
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
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        Draw.gLight = false;
        var fg = Graphics.COLOR_WHITE;
        Horizon.arc(dc, null, -1, fg);
        var y = (h * 0.26).toNumber();
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, "titel", cx, y, Horizon.font(Horizon.F_NAME), "Nur zur Info", Graphics.TEXT_JUSTIFY_CENTER);
        Horizon.row(dc, "z1", 0.375, ["Erkennt keine Lawinengefahr", "Erkennt keine Gefahr"], fg);
        Horizon.row(dc, "z2", 0.46, ["Sagt nie: Hang ist sicher", "Kein Hang ist sicher"], fg);
        Horizon.line(dc, fg);
        Horizon.row(dc, "z3", 0.635, ["Neigung kann abweichen", "Werte ungenau"], Horizon.grey(3, fg));
        y = (h * 0.74).toNumber();
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, "selbst", cx, y, Horizon.font(Horizon.F_NAME), "Entscheide selbst", Graphics.TEXT_JUSTIFY_CENTER);
    }
}

// Wurde in dieser Aktivität schon ein Vollbild-Hinweis gezeichnet?
module AlertProbe {
    var seen as Boolean = false;
}
