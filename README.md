# Skitour Lawinen Buddy · Ski Tour Avalanche Buddy

**The avalanche bulletin and the slope angle under your skis, on your Garmin watch.** Open source, built in the open,
and you can help, with or without your own AI assistant.

![Slope ahead, alert, slope map and avalanche bulletin on the watch](docs/img/views.png)

> ⚠️ **For information only.** The app shows the official regional avalanche bulletin and slope angles from an
> elevation model. The bulletin covers a region, not the single slope. Slope angles come from terrain data without
> snow. The app shows some slopes as much less steep than they are, and for some steep slopes it gives no alert at all
> ([measured](docs/DATA_SOURCES.md#terrain)). It does not detect avalanche danger and never tells you that a slope is safe. It replaces neither the official
> bulletin nor your own judgement. Always make your own
> assessment in the field, with training, equipment and the current bulletin. Without a valid bulletin the
> app alerts you to slopes of 30° or more; wet snow alerts need a bulletin. At danger level 1 it does not alert you to steep slopes.

> 🧪 **New app.** It has not been proven on a real ski tour yet. Always compare it with the original bulletin and please
> [report](../../issues/new/choose) anything that looks wrong.

> 🔔 **Turn alerts on.** Garmin turns data field alerts off by default. Turn them on in your watch: Backcountry Ski
> settings > Alerts > Add New > Connect IQ > Skitour Lawinen Buddy. Even then: no alert does not mean no danger.

> ⛰️ **Set your altimeter before every tour.** The danger level depends on your altitude. Since 0.9.1 the watch compares the altimeter
> with loaded terrain data. If it is off by more than 150 m, it shows "HÖHE PRÜFEN" (check altitude) and uses the higher level.
> Since 0.9.2 it always shows the higher of the two official levels near the elevation boundary: 100 m above and below, 200 m at the treeline.

*Deutsch weiter unten.*

## What it does

A full-screen data field inside Garmin's own **Backcountry Ski** activity. Garmin keeps recording, maps, ClimbPro and
the sport type; we add:

| | |
|---|---|
| **Bulletin on the wrist** | Danger level, avalanche problems, aspects and elevations for the region you stand in, with source and time |
| **Slope now and ahead** | Slope angle under you and 25/50 m ahead in your direction of travel, from Copernicus DEM GLO-30 |
| **Steep slope above** | A hint when a ≥30° slope above you could release down to where you are |
| **Slope map** | When you stop, a small map of ≥30/35/40/45° slopes around you, heading up |
| **Wet snow** | A hint in the afternoon when the bulletin names wet snow for your aspect and elevation |
| **Climb** | Climbing rate and metres left to the top of the course |

Watches: fēnix 7/8/9 and E, epix, Forerunner 265/570/955/965/970, Enduro 3, MARQ, Descent, D2 (40 models, see
`manifest-pub.xml`).

**Where there is a bulletin:** Tyrol, South Tyrol, Trentino, Salzburg, Carinthia, Styria, Lower Austria, Upper Austria
(Lawinenwarndienst Oberösterreich, Amt der Oö. Landesregierung), Vorarlberg
([Lawinenwarndienst Vorarlberg](https://at-08.lawinen-warnung.eu)), Bavaria
([Lawinenwarndienst Bayern](https://lawinenwarndienst.bayern.de/)), Aosta Valley, Piedmont, Lombardy, Veneto, Marche,
Switzerland and France (source: [Météo-France](https://meteofrance.com), Licence Ouverte 2.0, time of issue shown on the watch). Bulletins are only available for these warning services.
For France the watch shows only the danger level, not the avalanche problem, and there are no wet snow alerts.
Slovenia comes later, we are still checking it against the official bulletin. There the watch shows "Kein Bericht" (no bulletin). You still see the slope angle, and the
app also alerts you to slopes of 30° or more there.

"Faustregel: Vorsicht ab X°" (rule of thumb: caution from X°) and the slope alerts are rules of thumb of the app, not part of the official bulletin.

## Get it

- **Garmin watch:** get it free in the [Connect IQ Store](https://apps.garmin.com/apps/2d145a36-2bee-41cb-baf2-f00824a0af14) and add it as a full-screen data field to
  Backcountry Ski. Then turn on the alerts, see above.
- **Build it yourself:** see [CONTRIBUTING.md](CONTRIBUTING.md).

## Join in

Everything happens on GitHub, and everyone is welcome:

- 💡 **Ideas and questions:** [Discussions](../../discussions). Vote with 👍, the top ideas get built first.
- 🐞 **Bugs:** [Issues](../../issues/new/choose). Safety bugs (wrong level, wrong slope) go **privately** via
  [SECURITY.md](SECURITY.md).
- 🛠️ **Code:** pick a [good first issue](../../labels/good%20first%20issue) and open a pull request. Every pull
  request gets real watch screenshots from the simulator.
- 🤖 **With your AI assistant:** Claude, ChatGPT and others can work with this project through the
  [GitHub MCP server](https://github.com/github/github-mcp-server). Ask it to read the discussions, sum up an idea or
  draft an issue. Rules for AI help are in [CONTRIBUTING.md](CONTRIBUTING.md#ai-assistants-welcome);
  agents read [AGENTS.md](AGENTS.md).
- 🗻 **Frag die Uhr (Ask the Watch):** connect our own [MCP server](mcp/README.md) and your assistant sees the
  bulletin and slope map the watch would show for any place in the Alps.

## How it works

Watch (Monkey C, Connect IQ) ⇄ small Python server (`server/`, standard library only) ⇄ public data:
EAWS regions and CAAMLv6 bulletins, Copernicus DEM. Details: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md),
data and licences: [docs/DATA_SOURCES.md](docs/DATA_SOURCES.md).

## Licence

Code: [MIT](LICENSE). Data stays under the licence of its publisher. Privacy: [PRIVACY.md](PRIVACY.md).

**Bulletins shown (all shortened by the app, details in [docs/DATA_SOURCES.md](docs/DATA_SOURCES.md)):**

| Region | Data provided by | Licence |
|---|---|---|
| Tyrol, South Tyrol, Trentino | [Avalanche.report](https://avalanche.report/more/open-data) | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) |
| Carinthia | [Lawinenwarndienst Kärnten, Amt der Kärntner Landesregierung](https://lawinenwarndienst.ktn.gv.at/info/opendata) | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) |
| Salzburg | [Land Salzburg, Lawinenwarndienst Salzburg](https://lawine.salzburg.at/impressum) | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) |
| Styria | [Lawinenwarndienst Steiermark, Amt der Steiermärkischen Landesregierung](https://lawine-steiermark.at/kontakt/nutzungsbedingungen) | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) |
| Lower Austria | [Lawinenwarndienst Niederösterreich, Amt der NÖ Landesregierung](https://www.lawinenwarndienst-niederoesterreich.at/kontakt/open_data_noe.html) | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) |
| Bavaria | [Lawinenwarndienst Bayern](https://lawinenwarndienst.bayern.de/) | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) |
| Aosta Valley, Piedmont, Lombardy, Veneto, Marche | [AINEVA](https://bollettini.aineva.it/more/open-data) | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) |
| Switzerland | [WSL Institute for Snow and Avalanche Research SLF](https://www.slf.ch) | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) |

---

## Deutsch

**Lawinenbericht und Hangneigung am Handgelenk, auf deiner Garmin-Uhr.** Offen gebaut, jede und jeder kann mitmachen,
gern auch mit dem eigenen KI-Assistenten.

> ⚠️ **Nur zur Information.** Die App zeigt den amtlichen Lawinenbericht und die Hangneigung aus einem Geländemodell.
> Der Bericht gilt für eine Region, nicht für den einzelnen Hang. Die Neigung stammt aus Geländedaten ohne
> Schnee. Steile Hänge zeigt die App teils deutlich zu flach an, und vor manchen warnt sie gar nicht. Die App erkennt keine Lawinengefahr und sagt nie, ob ein Hang sicher ist. Sie ersetzt weder
> den Lawinenbericht noch deine eigene Beurteilung vor Ort. Entscheide
> selbst und vor Ort, mit Ausbildung, Ausrüstung und dem aktuellen Bericht. Ohne gültigen Bericht warnt die App vor Hängen ab
> 30°, Hinweise auf Nassschnee kommen nur mit Bericht. Bei Lawinenstufe 1 warnt sie nicht vor steilen Hängen.

> 🧪 **Neue App.** Sie ist bisher nicht auf einer echten Skitour erprobt. Vergleiche sie immer mit dem Originalbericht und
> [melde](../../issues/new/choose) bitte alles, was falsch aussieht.

> 🔔 **Hinweise einschalten.** Garmin schaltet Hinweise von Datenfeldern ab Werk aus. Schalte sie auf der Uhr ein:
> Einstellungen der Aktivität „Skitouren“ > Alarme > Neu hinzufügen > Connect IQ > Skitour Lawinen Buddy. Auch dann
> gilt: Kein Hinweis heißt nicht, dass keine Gefahr besteht.

> ⛰️ **Stell deinen Höhenmesser vor jeder Tour richtig ein.** Die Lawinenstufe hängt von deiner Höhe ab. Seit 0.9.1 vergleicht die
> Uhr ihn mit geladenem Gelände. Weicht er mehr als 150 m ab, steht dort „HÖHE PRÜFEN“, und es gilt die höhere Stufe.
> Seit 0.9.2 zeigt sie nahe der Höhengrenze im Bericht immer die höhere der beiden amtlichen Stufen: 100 m darüber und darunter, an der Waldgrenze 200 m.

**Wo es einen Bericht gibt:** Tirol, Südtirol, Trentino, Salzburg, Kärnten, Steiermark, Niederösterreich, Oberösterreich
(Lawinenwarndienst Oberösterreich, Amt der Oö. Landesregierung), Vorarlberg
([Lawinenwarndienst Vorarlberg](https://at-08.lawinen-warnung.eu)), Bayern
([Lawinenwarndienst Bayern](https://lawinenwarndienst.bayern.de/)), Aostatal, Piemont, Lombardei, Venetien, Marken,
die Schweiz und Frankreich (Quelle: [Météo-France](https://meteofrance.com), Licence Ouverte 2.0, Stand steht auf der Uhr). Einen Bericht gibt es nur für diese Warndienste.
In Frankreich nennt die Uhr nur die Stufe, nicht das Lawinenproblem, und es gibt keine Hinweise auf Nassschnee.
Slowenien kommt später, wir prüfen es noch gegen den amtlichen Bericht. Dort steht auf der Uhr „Kein Bericht“. Die Hangneigung siehst du weiterhin, und
vor Hängen ab 30° warnt die App auch dort.

„Faustregel: Vorsicht ab X°“ und die Hang-Hinweise sind Faustregeln der App und nicht Teil des amtlichen Berichts.

Ein Vollbild-Datenfeld in Garmins Aktivität **Skitouren** (Backcountry Ski): Gefahrenstufe und Lawinenprobleme deiner Region, Hangneigung
hier und voraus, Hinweis auf steile Hänge oberhalb, Hangkarte beim Stehen, Nassschnee-Hinweis, Steigtempo.

**Mitmachen:** Ideen und Fragen in den [Diskussionen](../../discussions) (mit 👍 abstimmen), Fehler als
[Issue](../../issues/new/choose), sicherheitsrelevante Fehler vertraulich über [SECURITY.md](SECURITY.md), Code per
Pull Request. Mit dem MCP-Server [Frag die Uhr](mcp/README.md) sieht dein KI-Assistent, was die Uhr an
einem beliebigen Ort zeigen würde. Deutsch und Englisch sind beide willkommen.
