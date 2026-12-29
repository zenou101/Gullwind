# Calculation engine

Code: `lib/engine/`. Deterministic: the same forecast always gives the same result.

## Separate assessments

Each hour gets separate answers, and the app shows all of them with a reason.

| Assessment | What goes in | How it is combined |
|---|---|---|
| Fish activity | Tide movement, time of day, pressure trend | Weighted average |
| Weather and sea | Wind, gusts, waves, rain, air temperature, on one scale for every method | Weighted average |
| Ease of fishing | Wind, gusts, waves and rain against what the chosen method can put up with | The **weakest** factor |
| Hazards | Fixed rules, below | Worst one counts |
| Confidence | Model agreement, days ahead, missing or borrowed data | Points, below |

## Overall score

    mix   = 0.35 x fish activity + 0.25 x weather and sea + 0.40 x ease of fishing
    score = the smaller of mix and the lowest ceiling

| Ceiling | When |
|---|---|
| Ease of fishing | Always |
| 25 | Any hazardous condition |
| 49 | Rock, boat, offshore or kayak with no wave forecast |
| 59 | Any caution |
| 69 | Low confidence |

A time is only recommended from 70 up, so a caution, a hazard, missing waves (which is a caution wherever waves matter) or low confidence always stops a recommendation, whatever the fish activity.

## Factors

| Factor | How it is scored (0 to 100) |
|---|---|
| Wind | General: 100 up to 10 km/h, 0 at 50. For the method: 100 at its comfortable speed, 0 at its limit |
| Gusts | General: 18 to 70 km/h. For the method: comfortable wind x 1.4 + 4, to its hazardous gust |
| Waves and swell | Larger of the two. General: 0.5 to 3.5 m. For the method: its own limits, cut 20% for beach and rock when the swell is 13 s or longer |
| Rain | General: 0.1 to 6 mm/h. For the method: 0.5 to 8 mm/h |
| Air temperature | 100 for an apparent 18 to 27 °C, falling outside it |
| Tide and water movement | Modelled sea-level change per hour (35 when slack, 100 at 0.15 m/h) at 75%, ocean current at 25% |
| Time of day | Highest within an hour of sunrise or sunset |
| Pressure trend (3 h) | Falling 1 to 4 hPa: 90; steady: 80; rising 1 to 4: 65; rising more: 45; falling more: 35 |
| Water temperature | Shown, but only scored for a species with a verified range (none yet) |

Casting from a beach, jetty, bank or rocks counts wind blowing in off the water as 10% stronger and wind from behind as 15% lighter. The direction of the shore comes from ground heights around the spot ([WIND.md](WIND.md)).

Wave height is a forecast for open water. It is not a surf height, and the app says so. Rivers and inlets with land between them and that water are not judged on it, except for boats, kayaks and rocks. A spot only counts as sheltered if fewer than three of 16 directions are open water from 1 to 14 km out. Checked at 22 known places: all 13 surf coasts came out exposed. So did Sydney Harbour and St Kilda, which are judged on open-sea waves to be careful.

## Method limits

Wind in km/h, waves in metres.

| Method | Wind comfortable to unfishable | Waves | Caution: wind / gust / waves | Hazardous: wind / gust / waves |
|---|---|---|---|---|
| Beach | 14 to 45 | 1.0 to 2.8 | 30 / 45 / 2.0 | 48 / 63 / 3.0 |
| Jetty | 15 to 45 | 1.0 to 3.0 | 30 / 45 / 2.0 | 48 / 63 / 3.5 |
| River, estuary | 15 to 45 | not used | 30 / 45 / – | 48 / 63 / – |
| Lake, freshwater | 14 to 40 | not used | 30 / 45 / – | 48 / 63 / – |
| Rock | 12 to 35 | 0.6 to 1.8 | 28 / 39 / 1.0 | 40 / 55 / 1.5 |
| Boat | 12 to 35 | 0.6 to 2.0 | 25 / 37 / 1.5 | 37 / 52 / 2.5 |
| Offshore | 12 to 35 | 0.9 to 2.5 | 25 / 37 / 1.8 | 37 / 52 / 2.8 |
| Kayak | 8 to 25 | 0.3 to 1.2 | 20 / 29 / 0.8 | 30 / 40 / 1.3 |

**These limits are judgements.** They were set with the Bureau of Meteorology's strong wind level (26 knots, 48 km/h) in mind, but no published study sets them for fishing, and they were not tuned for each location. They are not safe limits for any person, vessel or place. What is specific to a place is the wind, the shore direction, the shelter and the waves that go into them. Edit them in `profiles.dart`.

Other hazards: thunderstorm codes are hazardous. Cautions are possible thunder (CAPE of 1000 J/kg with 40% rain chance), heavy rain, a likely wind range that reaches the hazardous level, long swell (13 s or more and at least 1 m) at beaches and rocks, offshore wind for kayaks, and a missing wave forecast. Either of the two wave models is enough for a wave caution.

## Confidence

Starts at 100. High is 75 or more, medium 50 or more.

| Taken off | Reason |
|--:|---|
| 5 a day | How far ahead it is |
| 30 / 8 | Wind models disagree / mostly agree |
| 20 | Only one wind forecast, or no wind over the water at the coast |
| 10 | The shape of the coast could not be checked |
| 30 | No wave forecast where waves matter |
| 20 | Waves are only for the open sea, not this sheltered water |
| 15 | Waves come from far away, or the two wave models disagree |
| 20 / 10 | The saved forecast / sea forecast is an old one |

These points are judgements too. Confidence is about the inputs; it is not a chance of being right.

## Missing data

A missing value stays missing. It is never replaced with zero. Only a missing wind forecast leaves an hour without a score.

## Recommended windows

1. Only full hours after the current time.
2. An hour qualifies if it scores 70 or more. Any warning holds an hour to 59, so an hour with one is never recommended.
3. Daylight only (sunrise − 1 h to sunset + 1 h) unless night fishing is on.
4. Windows are two to four consecutive qualifying hours, ranked by
   `0.6 × average + 0.25 × minimum + 0.15 × (100 − 2 × standard deviation)`, plus 1.5 for three hours or 1.0 for four.
5. A day with no window says so, gives the reasons, and never rates above Fair.

A forecast older than 6 hours is labelled stale (no alerts); older than 24 hours it produces no recommendation.

## Ratings

85–100 Excellent, 70–84 Good, 50–69 Fair, 30–49 Poor, 0–29 Very poor.

## Personalisation

After 8 trips with the same method, a time of day with at least 3 trips can move scores by up to ±5 points, according to its fish-per-hour compared with your average. It never changes hazards, missing data or adverse factors.
