# Test report, nagi 4.0.0 (30 December 2026)

## Automated tests

`flutter analyze`: no issues. `flutter test`: 138 of 138 passed.

## Emulator tests (Android 10 and Android 15)

[This run](https://github.com/zenou101/nagi/actions/runs/52544490762) installed the app and used it: location refused, live forecast, borrowed waves, spoken forecast button, week and day pages, all twelve map layers, map playback, search, logbook, notification settings, update check, data kept after reinstall, offline, large text, small-phone and tablet sizes, GPS, and crashes in the log.

- Android 15: 18 of 18 passed.
- Android 10: 16 of 18 passed. "Location refused" and "screen sizes" failed because the test tool did not find text in time. The screenshots taken at that moment show the text on screen. The script now waits longer.

Earlier runs of this version found faults that are now fixed: no coastline or town names when street map pictures did not arrive, a dark map while they loaded, a dotted coastline, and Australia half hidden behind the panel on first opening.

## Website

Checked in Chrome at 1440 x 860 and at phone size, on the published site unless noted.

- Opens in 1.6 to 2.6 seconds; dragging the map ran at 84 to 171 frames a second on one desktop PC
- Search, layers, tables, playback, settings, knots and large text
- On a local copy: location button, saved places, opening without internet, and recovering when it returns
- "Compare models", "High up" and the full place forecast were checked **with made-up answers only**, because the test PC had used up the weather service's free daily limit. Until the limit resets the site shows a forecast made from the prepared maps
- Prepared maps were compared with the weather service at six places: wave height, direction, currents and sea temperature agreed closely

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

- The website in Safari, Firefox or on a real phone or iPad
- A physical phone, including smoothness and battery use
- Installing over an earlier version. The signing key and application id match, the version number is higher, and the storage upgrade has a unit test
- Wave errors several days ahead, and surf height at any beach
- The method limits (how much wind is too much for a jetty). They are judgements
- Sliding along the charts on a device, and tapping the map for a forecast there
- Delivery of a background notification, and audio output
- External links other than one Windy address
- Desktop apps. Wide layouts were drawn in tests, but only Android is built
- The APK signed with the release key (emulator runs use the same build with a test signature)
