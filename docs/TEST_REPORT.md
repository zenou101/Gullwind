# Test report, Gullwind 3.1.0 (29 December 2026)

## Automated tests

`flutter analyze`: no issues. `flutter test`: 132 of 132 passed. New in this version: the coastal wind rule, separate assessments and ceilings, each fishing method, explanations, confidence, wave fallbacks, seven real coastlines, services failing one at a time and together, a connection that never answers, slow services, a day-old cache, forecasts that contradict each other, changes of method and place, and tablet and desktop sizes.

## Emulator tests (Android 10 and Android 15)

All 17 checks passed on both versions ([run](https://github.com/zenou101/Gullwind/actions/runs/52472018916)): install, location refused, live forecast with the five assessments, waves at Fremantle and at Brisbane (borrowed from 28 km away), spoken forecast button, day detail, all five map layers, place search, logbook, notification settings, update check, data kept after reinstall, offline, large text, small-phone and tablet sizes, GPS location, and no crashes. An earlier run failed three checks because the test script stopped scrolling too early on the longer pages.

## Accuracy against measurements

| | Before | Now | Measured against |
|---|--:|--:|---|
| Coastal wind error, 1 day ahead | 6.61 km/h | 5.56 km/h | 13 coastal stations, 2026 |
| Coastal wind error, 3 days ahead | 6.92 km/h | 5.98 km/h | the same |
| False strong-wind forecasts | 47% | 32% | the same |
| Strong wind that was forecast | 66% | 63% | the same (slightly worse) |
| Hours of 30 km/h or more recommended for beach fishing | 36% | 11% | the same, all else assumed favourable |
| Waves of 2 m or more flagged | 78% | 92% | 22 wave buoys, short-range archive |
| False large-wave cautions | 28% | 44% | the same (worse, chosen on purpose) |

Better at 10 of 13 wind stations, not all. Details and limits are in [WIND.md](WIND.md) and [DATA_SOURCES.md](DATA_SOURCES.md). **Whether the score predicts fishing success was not tested**: no catch records were available.

## 29 December 2026, Perth

The Bureau had a Strong Wind Warning for Perth Local Waters. For Scarborough jetty at 7 PM, version 3.0.0 said 73, Good, with no warning. The new one said 43, Poor, strong gusts. Boats got 0, dangerously strong wind. Nothing in the app refers to this date or place.

| 7 PM, jetty | Scarborough | Cottesloe | Trigg | Woodman Point | Fremantle | Hillarys |
|---|--:|--:|--:|--:|--:|--:|
| Score now | 43 | 46 | 42 | 41 | 44 | 50 |

At 2:30 PM the app's estimate for the shore was 28 to 30 km/h; the Bureau measured 30 at Swanbourne and Hillarys. The old estimate was 23.

## Live checks at other places

Exposed: Cape Leeuwin, Bondi. Sheltered: Sydney Harbour, St Kilda, Noosa River, Brisbane River. Inland: Lake Eildon. The first run wrongly called Bondi and Cape Leeuwin sheltered, which would have ignored their waves. That was fixed. Bondi was then checked again live. For Cape Leeuwin the coast was rechecked with the app's own height data, but the full forecast was not run again, because the weather service was limiting requests.

## Not tested

- A physical phone, including smoothness and battery use
- Installing over an earlier version. The signing key and application id match, the version number is higher, and the storage upgrade has a unit test
- Wave errors several days ahead, and surf height at any beach
- The method limits (how much wind is too much for a jetty). They are judgements
- Sliding along the charts on a device, the map's play button and tapping the map
- Delivery of a background notification, and audio output
- External links other than one Windy address
- Desktop apps. Wide layouts were drawn in tests, but only Android is built
- The APK signed with the release key (emulator runs use the same build with a test signature)
