# Test report, FishMate 1.1.0 (28 December 2026)

## Automated tests

`flutter analyze`: no issues. `flutter test`: 67 of 67 passed (scoring, windows, hazards, missing data, daylight saving, sun and moon, network retries, offline cache, logbook, personalisation, alerts, update check, weather map grid, layouts at three screen sizes and two text scales).

## Emulator tests (Android 10 and Android 15)

Every check passed on both versions for the released build ([run](https://github.com/zenou101/FishMate/actions/runs/52252778503)): install, location refused, live forecast, spoken forecast button, seven-day and day detail, weather map (wind with animation on, waves with it off), place search, logbook, notification settings, update check, data kept after reinstall, offline, large text, GPS location, and no crashes.

## Not tested

- A physical phone, including how smoothly the map animates and its battery use
- The rain and temperature map layers on screen, the map's play button and tapping the map
- Delivery of a background notification (only the decision logic has unit tests)
- Audio output
- Installing 1.1.0 over 1.0.0 (same signing key and a higher version number, so it is expected to work)
- External links other than one Windy address
- The APK signed with the release key, as distributed (emulator runs use the same build with a test signature)
