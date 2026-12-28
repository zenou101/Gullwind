# Wind forecast

Code: `lib/data/wind.dart`. Measured wind: `lib/data/observed.dart`.

## Method

1. Download wind from four global models through Open-Meteo.
2. Average them: ECMWF 32%, ICON 32%, UK Met Office 26%, GFS 10%. Direction is averaged as a vector. A missing model is left out and the rest are scaled up.
3. Correct the average, because every model tested read lower than measured wind: `speed = slope x average + constant`.
4. Add a likely range, wider for stronger wind, later days and when the models disagree.
5. Gusts are averaged the same way and never shown below 1.3 times the steady wind. That floor is a rule of thumb, not fitted.

If the four-model download fails, the main Open-Meteo forecast is used with the same correction and no agreement label.

## How it was tested

Archived forecasts were compared with about 81,600 hourly airport readings (Iowa Environmental Mesonet archive) from 20 mostly coastal Australian airports, 1 June to 29 August and 28 September to 26 December 2026. The correction was fitted on some airports and scored on others (four groups in turn).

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
- The correction is not applied to map points at sea level, because it was measured on land. The map and the Home screen can therefore differ near the coast.
- Autumn, and late winter to early spring (30 August to 27 September), were not tested.

## Measured wind

The Home screen shows the latest reading from the nearest airport if it is within 60 km and under 90 minutes old. It is a measurement at that airport, not at the fishing spot, and it does not change the forecast or the score.
