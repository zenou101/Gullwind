# Building, testing and releasing

## Requirements

Flutter 3.50.4 (stable), JDK 21 and the Android SDK (API 37).

    flutter pub get
    flutter analyze
    flutter test
    flutter build apk --release

Without release credentials the APK carries a debug signature, which is fine for testing but not for distribution.

## Device test

With an emulator or a spare phone attached over adb (this clears the app's data on it):

    python3 tools/device_test.py build/app/outputs/flutter-apk/app-release.apk shots

## Continuous integration

`build.yml` runs analysis, tests and an APK build, then the device test on Android 10 and Android 15 emulators, and uploads screenshots.

## Version numbers

`version: X.Y.Z+N` in `pubspec.yaml`. Raise `N` for every release; Android refuses to update to a lower one. Add notes to `CHANGELOG.md`. The tag is `vX.Y.Z` and the asset must be named `Gullwind-X.Y.Z.apk`, which the in-app update check expects. Versions 1.0.0 and 1.1.0 look for `FishMate-X.Y.Z.apk`, so upload the same file under that name too. The application id stays `au.fishmate.fishmate`; changing it would stop updates installing over older copies.

## Signing

The release key lives outside the repository, in `FishMate-signing` in the owner's user folder (`fishmate-release.keystore` and `password.txt`, alias `fishmate`). **Back this folder up.** Without it, existing installs cannot be updated.

To sign a downloaded CI build by hand:

    apksigner sign --ks fishmate-release.keystore --ks-key-alias fishmate --ks-pass file:password.txt --out Gullwind-X.Y.Z.apk app-release.apk
    apksigner verify --print-certs Gullwind-X.Y.Z.apk

To let GitHub publish releases on tag pushes, run `tools/set-signing-secrets.ps1` once.
