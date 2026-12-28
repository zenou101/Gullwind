# Test report, FishMate 1.0.0 (28 December 2026)

## Automated tests

`flutter analyze`: no issues. `flutter test`: 62 of 62 passed (scoring, windows, hazards, missing data, daylight saving, sun and moon, network retries, offline cache, logbook, personalisation, alerts, update check, layouts at three screen sizes and two text scales).

## Emulator tests (Android 10 and Android 15, GitHub Actions)

**The released APK (commit 6842662) had not finished its emulator run when it was published.** See the [Actions page](https://github.com/zenou101/FishMate/actions/runs/52245118410) for that run.

The last completed run was one commit earlier, on both Android versions:

| Check | Result |
|---|---|
| Install and first launch | Passed |
| Location permission refused | Passed |
| Live forecast for a popular place | Passed |
| Spoken forecast button | Passed (no error shown; audio not listened to) |
| Seven-day and day detail | Passed |
| Logbook entry with no fish | Passed |
| Notification permission and settings | Passed |
| Update check | Passed |
| Data kept after reinstalling over the top | Passed |
| Offline, cached forecast | Passed on Android 15; failed on Android 10 because the test did not scroll back up far enough |
| Large system text | Passed |
| GPS location | Failed: the location was added, but the test's text match was case-sensitive |
| Search from the Spots tab | Failed: the app stayed on Spots. Changed in the released commit, not yet verified |
| Crashes or "not responding" in the log | None |

**Update:** the released 1.0.0 run finished later the same day and passed every check above on Android 10 and Android 15.

## Not tested

- A physical phone
- Delivery of a background notification (only the decision logic has unit tests)
- Audio output
- Upgrading from an earlier version (this is the first)
- External links other than one Windy address
- The APK signed with the release key, as distributed (emulator runs use the same build with a test signature)
