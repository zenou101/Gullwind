# Wind forecast

Code: `lib/data/wind.dart`, `lib/data/shore.dart`. Measured wind: `lib/data/observed.dart`.

Spots on the coast and spots inland are worked out differently.

## On the coast

Up to version 3.0.0 the app used land wind everywhere. A sea breeze is much stronger at the beach than a few kilometres inland, so coastal wind was often too low.

1. Ground heights at 96 points within 14 km show which directions are open water.
2. The same four models are read twice: at the spot, and at sea.
3. `wind = land + open x (sea - land)`, where `open` is the share of water upwind. Wind off the sea is the wind at sea; wind off the land is the land wind.
4. No airport correction is added. Nothing in this rule was fitted to the measurements below, except the width of the likely range.
5. Gusts are never below 1.4 times the wind. Boats, kayaks and offshore trips get the wind about 10 km out.

If the wind at sea or the shape of the coast is missing, the inland method is used and confidence drops.

### How it was tested

Archived forecasts against hourly readings from 13 coastal Bureau of Meteorology stations in 2026. Each figure is the average over stations.

| | Version 3.0.0 | Now |
|---|--:|--:|
| Average error, 1 day ahead (km/h) | 6.61 | 5.56 |
| Average lean one way, 1 day ahead (km/h) | 4.86 | 3.77 |
| Average error, 3 days ahead (km/h) | 6.92 | 5.98 |
| Measured 30 km/h or more, and forecast so | 66% | 63% |
| Forecast 30 km/h or more, but it was not | 47% | 32% |

- Better at 10 of 13 stations. **It is not better everywhere**: Hillarys (in the lee of a harbour) reads too high, and South Channel and Cape Leeuwin too low.
- About a third of strong-wind hours are still under-forecast, slightly more than before.
- The likely range, checked on stations it was not set from, held 77% of readings (it aims for 80%) and far fewer at some: 49% at South Channel, 59% at Gosford.
- Wide rivers are a weak spot. On 29 December 2026 Melville Water measured 37 km/h while the app's river estimate was 22.

## Inland


1. Download wind from four global models through Open-Meteo.
2. Average them: ECMWF 32%, ICON 32%, UK Met Office 26%, GFS 10%. Direction is averaged as a vector. A missing model is left out and the rest are scaled up.
3. Correct the average, because every model tested read lower than measured wind: `speed = slope x average + constant`.
4. Add a likely range, wider for stronger wind, later days and when the models disagree.
5. Gusts are averaged the same way and never shown below 1.3 times the steady wind. That floor is a rule of thumb, not fitted.

If the four-model download fails, the main Open-Meteo forecast is used with the same correction and no agreement label.

## How it was tested

The inland method was compared with about 81,600 hourly airport readings (Iowa Environmental Mesonet archive) from 20 mostly coastal Australian airports, 1 June to 29 August and 28 September to 26 December 2026. The correction was fitted on some airports and scored on others (four groups in turn).

| Days ahead | Slope | Constant | Average error before (km/h) | Average error now (km/h) |
|--:|--:|--:|--:|--:|
| 1 | 1.188 | 1.71 | 5.65 | 4.36 |
| 2 | 1.170 | 1.92 | 5.74 | 4.50 |
| 3 | 1.159 | 2.03 | 5.83 | 4.61 |
| 5 | 1.108 | 2.64 | 6.27 | 5.03 |

"Before" is the single forecast used up to version 1.1.0. Values between these days are interpolated; beyond day 5 the day 5 correction is used and was not tested.

- Direction error one day ahead fell from 21.1 to 19.7 degrees (wind of 10 km/h or more).
- The likely range held 83 to 84% of readings at every tested lead. The range was checked on the same readings it was set from, so expect slightly less in use.
- One day ahead, winds of 30 km/h or more were forecast 35% of the time they happened, up from 7%. False alarms rose from 24% to 38%. **Most strong-wind hours are still under-forecast**, so read the top of the range as well.

## Limits

- "Best" here means best of the options tested, not better than every other service. Windy and the Bureau of Meteorology were not compared.
- Airports are not beaches, headlands or open water. Some airports kept an error of about 5 km/h in one direction.
- The map corrects land points like inland spots and leaves sea points alone, without the coastal method, so it can differ from the Home screen near the coast.
- For the inland method, autumn, and late winter to early spring (30 August to 27 September), were not tested.

## Measured wind

The Home screen shows the latest reading from the nearest airport if it is within 60 km and under 90 minutes old. It is a measurement at that airport, not at the fishing spot, and it does not change the forecast or the score.
