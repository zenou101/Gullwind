# Data sources

| Data | Source | Notes |
|---|---|---|
| Weather | `api.open-meteo.com/v1/forecast` ([docs](https://open-meteo.com/en/docs)) | 8 days plus 1 past day, hourly |
| Wind | the same weather address with four models | ECMWF, ICON, UK Met Office, GFS, at the spot and at two points at sea; see [WIND.md](WIND.md) |
| Shape of the coast | `api.open-meteo.com/v1/elevation` | 96 heights within 14 km, asked once per spot and kept |
| Measured wind | `aviationweather.gov/api/data/metar` ([docs](https://aviationweather.gov/data/api/)) | Nearest airport report, no key |
| Marine | `marine-api.open-meteo.com/v1/marine` ([docs](https://open-meteo.com/en/docs/marine-weather-api)) | Waves, swell, sea temperature, modelled sea level and currents. A second wave model (ECMWF WAM) for comparison and swell period. If the spot has no waves, 40 nearby points are tried |
| Heights between the spot and those points | the elevation address | So that water on the far side of land is not chosen over water the spot faces |
| Map values | Open-Meteo's open data archive ([docs](https://github.com/open-meteo/open-data)), prepared by `tools/weather_maps.py` | Turned into pictures of all Australia by GitHub every three hours and published with the website: wind, gusts, rain, cloud, temperature, pressure, waves, swell, sea temperature, currents; 7 days in 3-hour steps, 0.25 degree grid |
| Map values, when those are unavailable | the same weather and marine addresses, 63 points at once | Also used for a single model and for air quality |
| Rain radar | `api.rainviewer.com` | Past two hours only |
| Map pictures, app | `tile.openstreetmap.org` ([usage policy](https://operations.osmfoundation.org/policies/tiles/)) | © OpenStreetMap contributors |
| Map, website | `openfreemap.org` | © OpenMapTiles, data from OpenStreetMap |
| Place search | `geocoding-api.open-meteo.com/v1/search` | Australia only; GeoNames data |
| Sun and moon | Calculated on the phone | Meeus low-precision formulas, as published by SunCalc (BSD-2-Clause) |
| Species facts | Fisheries pages listed in `lib/data/species.dart` | Only facts stated on the page |
| Updates | GitHub Releases API | Public, unauthenticated |

Open-Meteo data is licensed CC BY 4.0. The free service is for non-commercial use (no adverts or subscriptions) and allows under 10,000 calls a day, 5,000 an hour and 600 a minute per address. The prepared maps use none of those calls. A fallback map load counts as at least 63 of them. nagi caches forecasts, refreshes automatically only when they are over an hour old, and backs off on errors. Marine models include those of Copernicus Marine, ECMWF, NOAA NCEP, DWD and Copernicus C3S.

## Waves and their fallbacks

1. The forecast for the spot's own sea cell.
2. If that has no waves (bays, rivers, some coasts), the nearest of 40 points up to 65 km away, counting each kilometre of land in between as three more. The screen gives the distance.
3. If the first model has nothing, the second model.
4. If the sea download fails, the last one, for up to 24 hours and labelled with its age.
5. Otherwise there is no wave forecast. The app says why, lowers its confidence and stops recommending beaches, jetties, rocks and boats. It never puts in a zero.

Checked against 22 wave buoys in 2026 (about 131,000 hours): the main model was 0.24 m out on average, and 90% of hours were within about 0.5 m. The archive holds short-range forecasts, so **errors several days ahead were not measured and will be larger**. Waves of 2 m or more were flagged 92% of the time using either model, up from 78%, at the cost of more false cautions (44%, up from 28%). Buoys float in open water. No measurement of breaking surf was available, so surf height is not estimated.

Links only, nothing read by the app: Bureau of Meteorology (warnings, tides), Windy, state and territory fisheries pages. Sea level from Open-Meteo is measured from mean sea level, is unreliable near coasts and inland, and is not suitable for navigation.
