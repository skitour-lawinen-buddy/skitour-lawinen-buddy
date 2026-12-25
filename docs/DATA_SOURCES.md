# Data sources and licences

This repository contains **code only**. The server fetches all data live from its publishers; no bulletin or
elevation data is stored in the repository.

## Avalanche bulletins

Regions and bulletins come through the European Avalanche Warning Services (EAWS) infrastructure:
regions from `regions.avalanches.org` (CC0), bulletins in CAAMLv6 from `static.avalanche.report`.

The public app (`?pub=1`) only shows bulletins whose publisher allows public display
(`PUBLIC_OK` in `server/skimate_api.py`). Checked at the publishers' own pages on 22 December 2026:

| Service | Region codes | Licence / terms | Public app |
|---|---|---|---|
| Avalanche.report (Tyrol, South Tyrol, Trentino) | AT-07, IT-32-BZ, IT-32-TN | CC BY 4.0 | ✅ |
| Carinthia | AT-02 | CC BY 4.0 | ✅ |
| Salzburg | AT-05 | CC BY 4.0 | ✅ |
| AINEVA (Italian regions) | IT-21, IT-23, IT-25, IT-34, IT-57 | CC BY 4.0 | ✅ |
| SLF (Switzerland) | CH | CC BY 4.0, visible link to slf.ch | ✅ |
| Météo-France | FR | [Etalab Open Licence 2.0](https://www.etalab.gouv.fr/licence-ouverte-open-licence/), source named with time of issue | ✅ since 25 December 2026, all 35 massifs compared by hand with the official files on two days |
| ARSO (Slovenia) | SI | Reuse with source named (see note) | ⏳ licence fine, still being checked against the official bulletin |
| Bavaria | DE-BY | CC BY 4.0, [terms of use](https://lawinenwarndienst.bayern.de/presse/#caaml), source "Lawinenwarndienst Bayern" with link | ✅ |
| Styria | AT-06 | CC BY 4.0 ([terms](https://lawine-steiermark.at/kontakt/nutzungsbedingungen)) | ✅ |
| Lower Austria | AT-03 | CC BY 4.0 ([terms](https://www.lawinenwarndienst-niederoesterreich.at/kontakt/open_data_noe.html)) | ✅ |
| Upper Austria | AT-04 | CC BY 4.0 ([terms](https://oberoesterreich.avalanche-warnings.eu/open_data.html), checked on 23 December 2026). Daten bereitgestellt vom Lawinenwarndienst Oberösterreich, Amt der Oö. Landesregierung | ✅ |
| Vorarlberg | AT-08 | With permission of the [Lawinenwarndienst Vorarlberg](https://at-08.lawinen-warnung.eu) (24 December 2026), no CC licence. Conditions: name and link the source, show time of issue and end of validity, never show expired bulletins as current, show the official danger level unchanged, state that the app replaces neither the bulletin nor your own assessment | ✅ |

**Note on Slovenia:** ARSO states that information on meteo.arso.gov.si "is public and available for reuse" if the source
is named (Source: ARSO). This is a general statement for the whole site; avalanche bulletins are not named explicitly
and there is no named licence.

**Note on France:** the bulletins come without structured avalanche problems, so the watch shows "siehe Bericht" (see
bulletin) instead. Between 4 pm and 6 pm local time two bulletins are valid at once. The server then uses the higher level of the two everywhere.

Can you help get a licence for a missing region? See issues labelled `licence`.

The watch always shows the publisher of the bulletin it displays.
It shows a shortened version (levels, elevations, problems); the original bulletin of the warning service is authoritative.

**The danger level is never lowered.** The watch shows the published level for your elevation, also on aspects the
bulletin does not name. If a service publishes different levels for morning and afternoon, the watch shows the higher one.

**Our own hints are not part of the bulletin.** "Faustregel: Vorsicht ab X°" (rule of thumb: caution from X°), the slope alerts and the grey area on
the map are rules of thumb of this app, not information from the warning services.

**Expired bulletins are never shown.** The server does not deliver them and the watch drops them when their validity ends.

## Terrain

**Copernicus DEM GLO-30**, read tile by tile from the AWS Open Data bucket `copernicus-dem-30m`.

> Copernicus DEM GLO-30, © DLR e.V. 2010-2014 and © Airbus Defence and Space GmbH 2014-2018 provided under
> COPERNICUS by the European Union and ESA

GLO-30 is a surface model: it includes forest and has no snow. Slope angles can be off by several degrees,
especially at forest edges and on small terrain features.

**How good is it?** On 22 December 2026 we compared the slope angles with the official slope map of swisstopo, 7,500 cells in
twelve areas of the Swiss Alps. The 30 m model smooths steep ground: 22 % of the cells above 30° were shown as less than 30°. The
server therefore adds up to 3° on steep ground, and the slope hint also looks at neighbouring cells. Checked in twelve other areas:
11 % of the ground above 30° is still shown too flat (22 % above 40°), and 8 % is shown too steep. Walking towards a slope above
35°, the hint was missing in about 1 % of the cases, above 40° in about 3 %. These numbers are for Switzerland; elsewhere it can
be worse. **No hint does not mean no steep slope.**
