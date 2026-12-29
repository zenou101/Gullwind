# nagi.

**Know when to cast.** Formerly Gullwind and FishMate.

A weather map for Australian recreational fishers that also says when to go, with the reasons and any weather hazard.

**Open it now: [zenou101.github.io/Gullwind](https://zenou101.github.io/Gullwind/)** (any phone, tablet or computer, nothing to install). There is also an Android app.

- Moving maps of wind, gusts, rain, radar, waves, swell, currents, sea temperature, cloud, pressure and air temperature
- Hour-by-hour tables, charts, a comparison of forecast models, air quality, UV and upper-air winds for any place
- Seven-day forecast from [Open-Meteo](https://open-meteo.com/) (weather and marine), no account or API key
- Wind blended from four weather models, with the wind at sea for coastal spots, checked against measurements ([how, and how accurate](docs/WIND.md))
- Transparent scoring worked out on your device, with separate profiles for ten fishing methods
- Weather hazards judged separately and overriding good scores
- Saved spots and an offline copy; the Android app adds a logbook, alerts, a spoken forecast and measured airport wind
- No adverts, subscriptions, tracking or accounts

**nagi estimates fishing suitability. It is not a chance of catching fish, and it never says that conditions are safe.** Check official Bureau of Meteorology warnings before leaving.

## Install the Android app

1. On your Android phone (7.0 or later), open the [latest release](https://github.com/zenou101/Gullwind/releases/latest).
2. Download `nagi-<version>.apk`.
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

- **Not available free of charge, so not included:** satellite pictures, cyclone tracks, webcams, live flights, pollen for Australia, and the Bureau's own ACCESS model.
- The maps are renewed every three hours by a scheduled GitHub job. GitHub pauses such jobs after 60 days without activity in the repository. The app falls back to direct downloads if the maps are more than 18 hours old.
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
