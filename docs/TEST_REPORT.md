# Test report, Gullwind 2.0.0 (28 December 2026)

## Automated tests

`flutter analyze`: no issues. `flutter test`: 78 of 78 passed (scoring, wind blend, measured wind, storage upgrade, windows, hazards, missing data, daylight saving, sun and moon, network retries, offline cache, logbook, personalisation, alerts, update check, weather map grid, layouts at three screen sizes and two text scales).

## Emulator tests (Android 10 and Android 15)

Every check passed on both versions for the released build ([run](https://github.com/zenou101/FishMate/actions/runs/52269346206)): install, location refused, live forecast, spoken forecast button, seven-day and day detail, all four weather map layers, place search, logbook, notification settings, update check, data kept after reinstall, offline, large text, GPS location, and no crashes.

## Wind accuracy

See [WIND.md](WIND.md) for the comparison with airport readings. A single live check on 28 December 2026 compared "wind now" with the nearest airport: Fremantle 34 forecast and 33 measured, Sydney 11 and 13, Darwin 11 and 7, Hobart 13 and 15 km/h. That is a check that the code works, not evidence of accuracy.

## Not tested

- A physical phone, including how smoothly the map animates and its battery use
- Installing over FishMate 1.1.0. The signing key and application id match, the version number is higher, and the storage upgrade has a unit test, so it is expected to work
- Sliding along the wind chart, the map's play button and tapping the map
- Delivery of a background notification (only the decision logic has unit tests)
- Audio output
- External links other than one Windy address
- The APK signed with the release key, as distributed (emulator runs use the same build with a test signature)
