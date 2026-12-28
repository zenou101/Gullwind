# Data sources

| Data | Source | Notes |
|---|---|---|
| Weather | `api.open-meteo.com/v1/forecast` ([docs](https://open-meteo.com/en/docs)) | 8 days plus 1 past day, hourly |
| Wind | the same weather address with four models | ECMWF, ICON, UK Met Office, GFS; see [WIND.md](WIND.md) |
| Measured wind | `aviationweather.gov/api/data/metar` ([docs](https://aviationweather.gov/data/api/)) | Nearest airport report, no key |
| Marine | `marine-api.open-meteo.com/v1/marine` ([docs](https://open-meteo.com/en/docs/marine-weather-api)) | Waves, swell, sea temperature, modelled sea level and currents. A second request for 40 nearby points when the spot itself has no waves |
| Map values | the same weather and marine addresses, 63 points at once | Wind, waves, swell, rain, temperature; 3 days |
| Map pictures | `tile.openstreetmap.org` ([usage policy](https://operations.osmfoundation.org/policies/tiles/)) | © OpenStreetMap contributors |
| Place search | `geocoding-api.open-meteo.com/v1/search` | Australia only; GeoNames data |
| Sun and moon | Calculated on the phone | Meeus low-precision formulas, as published by SunCalc (BSD-2-Clause) |
| Species facts | Fisheries pages listed in `lib/data/species.dart` | Only facts stated on the page |
| Updates | GitHub Releases API | Public, unauthenticated |

Open-Meteo data is licensed CC BY 4.0. The free service is for non-commercial use (no adverts or subscriptions) and allows under 10,000 calls a day, 5,000 an hour and 600 a minute per address. Each map load counts as at least 63 of those calls, so the map only reloads when you move outside the area it holds. Gullwind caches forecasts, refreshes automatically only when they are over an hour old, and backs off on errors. Marine models include those of Copernicus Marine, ECMWF, NOAA NCEP, DWD and Copernicus C3S.

Links only, nothing read by the app: Bureau of Meteorology (warnings, tides), Windy, state and territory fisheries pages. Sea level from Open-Meteo is measured from mean sea level, is unreliable near coasts and inland, and is not suitable for navigation.
