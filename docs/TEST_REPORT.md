# Test report, Gullwind 3.0.0 (29 December 2026)

## Automated tests

`flutter analyze`: no issues. `flutter test`: 89 of 89 passed (waves from the nearest open water, kept sea forecasts, sea panel, scoring, wind blend, measured wind, storage upgrade, windows, hazards, missing data, daylight saving, sun and moon, network retries, offline cache, logbook, personalisation, alerts, update check, weather map grid, layouts at three screen sizes and two text scales).

## Emulator tests (Android 10 and Android 15)

Every check passed on both versions ([run](https://github.com/zenou101/Gullwind/actions/runs/52455482371)): install, location refused, live forecast, waves and swell at Fremantle and at Brisbane (which has none in its own sea cell), spoken forecast button, seven-day and day detail, all five map layers, place search, logbook, notification settings, update check, data kept after reinstall, offline, large text, GPS location, and no crashes.

## Waves and swell

A live check on 28 December 2026 through the app's own code found waves and swell for every forecast hour at Fremantle, Geelong, Brisbane (from 27 km away), Port Augusta and Launceston (47 km each), and correctly none at Alice Springs. This checks that data arrives, not that borrowed waves are accurate in sheltered water.

## Wind accuracy

See [WIND.md](WIND.md) for the comparison with airport readings. A single live check on 28 December 2026 compared "wind now" with the nearest airport: Fremantle 34 forecast and 33 measured, Sydney 11 and 13, Darwin 11 and 7, Hobart 13 and 15 km/h. That is a check that the code works, not evidence of accuracy.

## Not tested

- A physical phone, including how smoothly the painted sea and the map animate, and their battery use
- Installing over FishMate 1.x or Gullwind 2.0.0. The signing key and application id match, the version number is higher, and the storage upgrade has a unit test, so it is expected to work
- Sliding along the wind and sea charts on a device (a tap on the sea chart has a unit test), the map's play button and tapping the map
- Delivery of a background notification (only the decision logic has unit tests)
- Audio output
- External links other than one Windy address
- The APK signed with the release key, as distributed (emulator runs use the same build with a test signature)
