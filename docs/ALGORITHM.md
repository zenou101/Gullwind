# Calculation engine

Code: `lib/engine/`. Deterministic: the same forecast always gives the same result.

## Hourly score

    score = sum(factor score × weight) / sum(weights of factors that applied)

| Factor | How it is scored (0 to 100) |
|---|---|
| Wind | 100 up to the method's comfortable speed, falling in a straight line to 0 at its limit |
| Gusts | Same, with both thresholds raised (+10 and +20 km/h) |
| Waves and swell | Larger of wave and swell height, same ramp; reduced 20% for beach and rock when swell period is 14 s or more |
| Tide and water movement | Modelled sea-level change per hour (35 when slack, 100 at 0.15 m/h) at 75%, ocean current at 25% |
| Time of day | 100 within 1 h of sunrise or sunset, then 85, 70, and 55 (day) or 45 (night) |
| Water temperature | Only for a species with a verified range (none yet) |
| Pressure trend (3 h) | Falling 1 to 4 hPa: 90; steady: 80; rising 1 to 4: 65; rising more: 45; falling more than 4: 35 |
| Rain | 100 at 0.1 mm/h or less, 0 at 6 mm/h |
| Air temperature | 100 for an apparent 18 to 27 °C, falling outside it |

Wind and gusts here, and in the hazard rules below, are the blended and corrected values from [WIND.md](WIND.md). They usually read higher than in version 1.1.0, so windy days score lower than before.

## Weights

| Factor | Beach | Jetty | River | Estuary | Rock | Lake/Fresh | Boat | Offshore | Kayak |
|---|--:|--:|--:|--:|--:|--:|--:|--:|--:|
| Wind | 25 | 25 | 15 | 18 | 22 | 20 | 30 | 30 | 35 |
| Gusts | 5 | 5 | 5 | 5 | 8 | 8 | 10 | 12 | 15 |
| Tide | 25 | 25 | 30 | 30 | 20 | – | 15 | 5 | 15 |
| Waves | 20 | 10 | – | – | 35 | – | 30 | 38 | 30 |
| Time of day | 15 | 20 | 20 | 20 | 12 | 30 | 10 | 8 | 10 |
| Water temp | 10 | 10 | 25 | 17 | – | – | 10 | 10 | – |
| Pressure | 5 | 5 | 10 | 8 | 5 | 17 | 5 | 7 | 5 |
| Rain | 8 | 8 | 10 | 10 | 8 | 15 | 6 | 5 | 6 |
| Air temp | 4 | 4 | 5 | 4 | 3 | 10 | – | – | – |

These are preliminary heuristics, not scientific catch probabilities. Edit them in `profiles.dart`.

## Missing data

Each method names essential factors. If wave or tide data is missing (inland, or away from the model's sea cells), the hour is scored from the factors that exist and labelled "weather only". For rock, boat, offshore and kayak fishing, unknown waves cap the score at 69, so the hour is never recommended. Only a missing wind forecast leaves an hour without a score.

- Beach, jetty, rock: wind, gusts, waves, tide
- Boat, offshore, kayak: wind, gusts, waves
- Estuary: wind, gusts, tide
- River, lake, freshwater: wind, gusts

Other missing factors are left out of the average and listed in the score breakdown. Tide, sea temperature and current come only from a marine grid point within 30 km. If that point has no waves, which happens in bays and rivers, the app checks 40 points around the spot, at 8 to 60 km, and uses waves from the nearest one that has them, up to 65 km away. The screen says so when it is more than 15 km. Sheltered water is usually calmer than that, so the score errs on the careful side.

## Hazards (override suitability)

| | Caution (wind km/h / waves m) | Hazardous (wind / gusts / waves) |
|---|---|---|
| Beach | 37 / 2.0 | 48 / 63 / 3.0 |
| Jetty | 37 / 2.0 | 48 / 63 / 3.5 |
| River, estuary | 37 / – | 48 / 63 / – |
| Lake, freshwater | 35 / – | 48 / 63 / – |
| Rock | 30 / 1.0 | 40 / 55 / 1.5 |
| Boat | 30 / 1.5 | 40 / 55 / 2.5 |
| Offshore | 30 / 1.8 | 40 / 55 / 2.8 |
| Kayak | 20 / 0.8 | 30 / 40 / 1.3 |

Thunderstorm weather codes (95 and above) are hazardous. CAPE of 1000 J/kg or more with at least 40% rain chance, heavy rain, long-period swell and missing wave data are cautions. These are cautious app rules, not safe limits.

## Recommended windows

1. Only full hours after the current time.
2. An hour qualifies if it scores 70 or more, is not hazardous, and no wind, gust, wave or rain factor is below 25.
3. Daylight only (sunrise − 1 h to sunset + 1 h) unless night fishing is on.
4. Windows are two to four consecutive qualifying hours, ranked by
   `0.6 × average + 0.25 × minimum + 0.15 × (100 − 2 × standard deviation)`, plus 1.5 for three hours or 1.0 for four.
5. A day with no window says so, gives the reasons, and never rates above Fair.

A forecast older than 6 hours is labelled stale (no alerts); older than 24 hours it produces no recommendation.

## Ratings

85–100 Excellent, 70–84 Good, 50–69 Fair, 30–49 Poor, 0–29 Very poor.

## Personalisation

After 8 trips with the same method, a time of day with at least 3 trips can move scores by up to ±5 points, according to its fish-per-hour compared with your average. It never changes hazards, missing data or adverse factors.
