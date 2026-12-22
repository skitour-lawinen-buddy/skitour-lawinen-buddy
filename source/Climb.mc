import Toybox.Lang;

// Aufstieg/Abfahrt, Steigtempo und Rest-Höhenmeter (meistgenannter Wunsch im Garmin-Forum:
// Garmins Automatik schaltet am steilen Hang falsch um). Eigene Erkennung nur aus der Höhe (Baro), nicht aus dem GPS-Tempo,
// damit Spitzkehren und langsames Steigen nicht als Pause gelten.
// Zustand: 1 Aufstieg, -1 Abfahrt, 0 unklar/Pause.
class Climb {

    const WIN_S = 60;          // Fenster für das Steigtempo
    const UP_ON = 150;         // m/h: ab hier Aufstieg
    const UP_OFF = 60;         // m/h: darunter endet der Aufstieg (Hysterese)
    const DOWN_ON = -400;      // m/h: ab hier Abfahrt
    const DOWN_OFF = -120;

    var mAlts as Array<Number?> = [];
    var mIdx as Number = 0;
    var mCount as Number = 0;
    var mState as Number = 0;
    var mRate as Number = 0;       // aktuelles Steigtempo in m/h (geglättet über 60 s)
    var mSegStartAlt as Number = 0;
    var mSegStartT as Number = 0;
    var mSegAvg as Number = 0;     // Durchschnitt des laufenden Aufstiegs in m/h
    var mRest as Number? = null;   // Rest-Höhenmeter bis zum Ziel der Strecke
    var mEtaMin as Number? = null;

    function initialize() {
        mAlts = new Array<Number?>[WIN_S];
    }

    // Einmal pro Sekunde aus compute(). destAlt: Höhe am Ziel der geladenen Strecke oder null.
    function update(t as Number, alt as Number, destAlt as Number?) as Void {
        var old = mCount >= WIN_S ? mAlts[mIdx] : null;
        mAlts[mIdx] = alt;
        mIdx = (mIdx + 1) % WIN_S;
        if (mCount < WIN_S) {
            mCount += 1;
        }
        if (old != null) {
            mRate = (alt - (old as Number)) * 3600 / WIN_S;
        }
        var prev = mState;
        if (mState != 1 && mRate >= UP_ON) {
            mState = 1;
        } else if (mState != -1 && mRate <= DOWN_ON) {
            mState = -1;
        } else if (mState == 1 && mRate < UP_OFF) {
            mState = 0;
        } else if (mState == -1 && mRate > DOWN_OFF) {
            mState = 0;
        }
        if (mState == 1 && prev != 1) {
            // Aufstieg beginnt: Fensteranfang als Start, damit die erste Minute mitzählt.
            mSegStartAlt = alt - mRate * WIN_S / 3600;
            mSegStartT = t - WIN_S;
        }
        if (mState == 1 && t > mSegStartT) {
            mSegAvg = (alt - mSegStartAlt) * 3600 / (t - mSegStartT);
        }
        mRest = null;
        mEtaMin = null;
        if (destAlt != null && destAlt > alt + 20) {
            mRest = destAlt - alt;
            var r = mSegAvg > 100 ? mSegAvg : (mRate > 100 ? mRate : 0);
            if (r > 0) {
                mEtaMin = (mRest as Number) * 60 / r;
            }
        }
    }

    // Kopfzeile, längste Fassung zuerst (Draw.fit wählt die erste, die passt). null = nichts Besonderes.
    function headCands() as Array<String>? {
        if (mState == 1) {
            var rate = (mRate > 0 ? mRate : 0).format("%d");
            if (mRest != null) {
                var rest = (mRest as Number).format("%d");
                var c = [] as Array<String>;
                if (mEtaMin != null) {
                    var eta = fmtMin(mEtaMin as Number);
                    c.add(rate + " Hm/h · noch " + rest + " Hm · " + eta);
                    c.add("noch " + rest + " Hm · " + eta);
                    c.add(rest + " Hm · " + eta);
                }
                c.add("noch " + rest + " Hm");
                return c;
            }
            return ["AUF " + rate + " Hm/h · Ø " + mSegAvg.format("%d"), "AUF " + rate + " Hm/h", rate + " Hm/h"];
        }
        if (mState == -1) {
            return ["ABFAHRT"];
        }
        return null;
    }

    function fmtMin(m as Number) as String {
        if (m >= 60) {
            return (m / 60).format("%d") + ":" + (m % 60).format("%02d") + " h";
        }
        return m.format("%d") + " min";
    }

    // Testansicht: festen Aufstieg einstellen (Sim-Fotos).
    function fake(rate as Number, avg as Number, rest as Number?, eta as Number?) as Void {
        mState = 1;
        mRate = rate;
        mSegAvg = avg;
        mRest = rest;
        mEtaMin = eta;
    }
}
