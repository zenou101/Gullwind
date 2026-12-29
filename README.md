# Gullwind

Formerly FishMate.

An Android app that shows Australian recreational fishers the best upcoming time to go fishing, in large plain text, with the reasons and any weather hazard.

- Seven-day forecast from [Open-Meteo](https://open-meteo.com/) (weather and marine), no account or API key
- Wind blended from four weather models, with the wind at sea for coastal spots, checked against measurements ([how, and how accurate](docs/WIND.md))
- Transparent scoring worked out on the phone, with separate profiles for ten fishing methods
- Weather hazards judged separately and overriding good scores
- Saved spots, logbook, optional alerts, spoken forecast, offline cache
- No adverts, subscriptions, tracking or server

**Gullwind estimates fishing suitability. It is not a chance of catching fish, and it never says that conditions are safe.** Check official Bureau of Meteorology warnings before leaving.

## Install

1. On your Android phone (7.0 or later), open the [latest release](https://github.com/zenou101/Gullwind/releases/latest).
2. Download `Gullwind-<version>.apk`.
3. Open the file. Android asks you to allow installs from your browser; allow it, then tap **Install**.

Each release includes a `.sha256` checksum. Updates install over the top and keep your data, because every release is signed with the same key.

## Documentation

- [How the score works](docs/ALGORITHM.md)
- [Wind forecast and accuracy](docs/WIND.md)
- [Data sources and attribution](docs/DATA_SOURCES.md)
- [Privacy](docs/PRIVACY.md)
- [Architecture and dependencies](docs/ARCHITECTURE.md)
- [Building, testing and releasing](docs/BUILDING.md)
- [Test report](docs/TEST_REPORT.md)
- [Release notes](CHANGELOG.md)

## Known limitations

- **Official warnings are not fetched.** The Bureau of Meteorology website blocks automated access, so the app says warnings are unchecked and links to them.
- **No official tide predictions.** No permitted keyless source was found. The app shows modelled sea level, labelled as such, and links to the Bureau's tide pages. It is often wrong in rivers and harbours.
- **Most species have no configured preferences.** Only Australian herring, pink snapper, black bream, yellowfin bream, tailor and yellowtail kingfish have facts from pages that were read, and none of them states a water temperature or time-of-day preference. Choosing a species does not currently change scores.
- Forecasts are modelled, on a grid of several kilometres. Local conditions differ.
- The direction a spot faces is worked out from ground heights, so breakwaters and small headlands are missed.
- **Wave heights are for open water, not surf.** Method limits are judgements, not measured thresholds.
- Android may delay or skip background checks, especially with battery saving on.
- Official fisheries and Bureau links could not all be checked automatically (several sites refuse automated requests). Tap them to confirm they open.
- The Windy links use an address format that Windy does not formally document. It opened correctly at Fremantle on 28 December 2026.
- iOS has not been built or tested.
