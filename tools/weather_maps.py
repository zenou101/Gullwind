"""Prepares the weather maps: small pictures whose colours hold numbers.

    python tools/weather_maps.py OUT_DIR [--steps N]

Reads the open archive of Open-Meteo (AWS Open Data, CC BY 4.0), cuts out the
seas around Australia, blends the wind models and writes one PNG per layer and
time step, with a manifest.json that says how to read them. Nothing is made
up: a step whose source is missing is left out of the manifest.

Encoding, per pixel (north-west corner first):
    wind   R,G  east and north wind + 128 km/h      B  gusts, km/h
    air    R    (temperature + 15 C) * 3.8          G  cloud, % * 2.55
           B    sqrt(rain in mm over the last 3 h) * 25
    press  R    (sea-level pressure - 960 hPa) * 2.55
    wave   R,G  way the waves travel, * 10 per metre + 128   B  255 where known
    swell  the same for the swell
    more   seconds between waves * 10, between swells * 10, CAPE in J/kg / 20
    models wind speed from each of WIND, km/h (the last two only in points/)
    ocean  R,G  current * 12.7 per km/h + 128       B  sea temperature, C * 7

The same numbers are also cut the other way, one small picture per area with
the whole week in it, so the page can build a forecast for a place from one
file. points/<row>_<column>.png holds 8 by 8 grid cells and one more on every
side: 100 pixels a row. The rows go layer by layer in the order of BANDS, each
step by step, each step band by band. Then the tide for every hour as (metres + 8) * 100, high bytes and then low bytes.
"""

import json
import math
import sys
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta, timezone
from pathlib import Path

import numpy as np
import requests
from omfiles import OmFileReader
from PIL import Image

try:  # Uses the computer's own certificates where that package is installed.
    import truststore

    truststore.inject_into_ssl()
except ImportError:
    pass

ROOT = "https://openmeteo.s3.amazonaws.com/data_spatial/"
WEST, EAST, SOUTH, NORTH, STEP = 95.0, 177.0, -52.0, 0.0, 0.25
LON = np.arange(WEST, EAST + STEP / 2, STEP)
LAT = np.arange(NORTH, SOUTH - STEP / 2, -STEP)
# The app's own weights, from lib/data/wind.dart. ICON is archived only on a
# triangular grid, so the maps blend the other three.
WIND = {"ecmwf_ifs025": 0.32, "ukmo_global_deterministic_10km": 0.26, "ncep_gfs013": 0.10}
local = threading.local()


class Remote:
    """Reads a file over HTTP in blocks, so neighbours arrive together."""

    BLOCK = 1 << 18

    def __init__(self):
        self.blocks = {}

    def get(self, method, url, **kw):
        if not hasattr(local, "session"):
            local.session = requests.Session()
        for attempt in range(4):
            try:
                r = local.session.request(method, url, timeout=30, **kw)
                if r.status_code == 404:
                    raise FileNotFoundError(url)
                r.raise_for_status()
                return r
            except requests.RequestException:
                if attempt == 3:
                    raise
                time.sleep(1 << attempt)

    def size(self, path):
        self.total = int(self.get("HEAD", path).headers["content-length"])
        return self.total

    def cat_file(self, path, start=None, end=None, **_):
        parts = []
        for b in range(start // self.BLOCK, (end - 1) // self.BLOCK + 1):
            if b not in self.blocks:
                a = b * self.BLOCK
                last = min(a + self.BLOCK, self.total) - 1
                self.blocks[b] = self.get("GET", path, headers={"Range": f"bytes={a}-{last}"}).content
            parts.append(self.blocks[b])
        off = start - start // self.BLOCK * self.BLOCK
        return b"".join(parts)[off : off + end - start]


class Model:
    def __init__(self, name):
        self.name = name
        meta = Remote().get("GET", f"{ROOT}{name}/latest.json").json()
        run = datetime.fromisoformat(meta["reference_time"].replace("Z", "+00:00"))
        self.run = run
        self.folder = f"{ROOT}{name}/{run:%Y/%m/%d/%H%M}Z/"
        self.times = {datetime.fromisoformat(t.replace("Z", "+00:00")) for t in meta["valid_times"]}
        box = meta["crs_wkt"].split("BBOX[")[1].split("]")[0]
        self.south, self.west, self.north, self.east = map(float, box.split(","))

    def read(self, when, names):
        """The named fields on our grid, or None if this run has no such time."""
        if when not in self.times:
            return None
        try:
            f = OmFileReader.from_fsspec(Remote(), f"{self.folder}{when:%Y-%m-%dT%H%M}.om")
            return [self.cut(f.get_child_by_name(n)) for n in names]
        except FileNotFoundError:
            return None

    def cut(self, var):
        rows, cols = var.shape
        dy = (self.north - self.south) / (rows - 1)
        dx = (self.east - self.west) / (cols - 1)
        y, x = (LAT - self.south) / dy, (LON - self.west) / dx
        y0, x0 = max(0, int(y.min())), int(x.min())
        data = np.asarray(var[y0 : min(rows, int(y.max()) + 2), x0 : min(cols, int(x.max()) + 2)], dtype=np.float32)
        return bilinear(data, y - y0, x - x0)


def bilinear(d, y, x):
    """Averages the neighbours that exist, so coasts keep their sea values."""
    yi, xi = np.clip(y.astype(int), 0, d.shape[0] - 2), np.clip(x.astype(int), 0, d.shape[1] - 2)
    fy, fx = (y - yi)[:, None], (x - xi)[None, :]
    total, weight = 0.0, 0.0
    for j, wy in ((0, 1 - fy), (1, fy)):
        for i, wx in ((0, 1 - fx), (1, fx)):
            v = d[np.ix_(yi + j, xi + i)]
            w = np.where(np.isnan(v), 0, wy * wx)
            total, weight = total + np.nan_to_num(v) * w, weight + w
    with np.errstate(invalid="ignore", divide="ignore"):
        return np.where(weight > 0.3, total / weight, np.nan)


def spread(a, times=6):
    """Carries sea values a little way inland, so colours reach the coast."""
    a = a.copy()
    for _ in range(times):
        p = np.pad(a, 1, constant_values=np.nan)
        near = np.stack([p[1 + j : p.shape[0] - 1 + j, 1 + i : p.shape[1] - 1 + i] for j in (-1, 0, 1) for i in (-1, 0, 1)])
        count = (~np.isnan(near)).sum(0)
        mean = np.nansum(near, 0) / np.maximum(count, 1)
        a = np.where(np.isnan(a) & (count > 0), mean, a)
    return a


def travel(size, comes_from):
    """East and north parts of something that comes from a direction."""
    r = np.radians(comes_from)
    return -size * np.sin(r), -size * np.cos(r)


def byte(a, empty=0):
    return np.clip(np.nan_to_num(np.round(a), nan=empty), 0, 255).astype(np.uint8)


def save(path, *bands):
    path.parent.mkdir(parents=True, exist_ok=True)
    image = Image.fromarray(bands[0], "L") if len(bands) == 1 else Image.fromarray(np.dstack(bands), "RGB")
    image.save(path, optimize=True)


def wind(models, when, own=None):
    speeds = east = north = weight = 0.0
    for name, w in WIND.items():
        direct = name.startswith("ukmo")
        names = ["wind_speed_10m", "wind_direction_10m"] if direct else ["wind_u_component_10m", "wind_v_component_10m"]
        got = models[name].read(when, names)
        if got is None:
            continue
        u, v = travel(got[0], got[1]) if direct else got
        s = np.hypot(u, v) * 3.6
        speeds, weight = speeds + s * w, weight + w
        if own is not None:
            own[name] = byte(s)
        east, north = east + u * 3.6 * w, north + v * 3.6 * w
    if not isinstance(speeds, np.ndarray):
        return None
    speed, length = speeds / weight, np.maximum(np.hypot(east, north), 1e-6)
    gusts = [g[0] * 3.6 for m in ("ncep_gfs025", "ukmo_global_deterministic_10km") if (g := models[m].read(when, ["wind_gusts_10m"]))]
    if not gusts:
        return None
    gust = np.maximum(np.mean(gusts, 0), speed * 1.3)
    return byte(east / length * speed + 128, 128), byte(north / length * speed + 128, 128), byte(gust)


def first(models, names, when, fields):
    for n in names:
        if got := models[n].read(when, fields):
            return got
    return None


def rain(models, when):
    """Rain over the three hours before [when], in mm."""
    if got := models["ecmwf_ifs025"].read(when, ["precipitation"]):
        return got[0]
    gfs = models["ncep_gfs013"]
    if when - timedelta(hours=1) not in gfs.times:  # Three-hourly by then.
        got = gfs.read(when, ["precipitation"])
        return got and got[0]
    hours = [gfs.read(when - timedelta(hours=h), ["precipitation"]) for h in range(3)]
    return None if None in hours else sum(h[0] for h in hours)


def air(models, when):
    got = first(models, ["ecmwf_ifs025", "ncep_gfs013"], when, ["temperature_2m", "cloud_cover"])
    wet = rain(models, when)
    if got is None or wet is None:
        return None
    return byte((got[0] + 15) * 3.8), byte(got[1] * 2.55), byte(np.sqrt(np.maximum(wet, 0)) * 25)


def press(models, when):
    got = first(models, ["ecmwf_ifs025", "ncep_gfs025"], when, ["pressure_msl"])
    return got and (byte((got[0] - 960) * 2.55),)


def waves(kind):
    def make(models, when):
        got = models["meteofrance_wave"].read(when, [f"{kind}_height", f"{kind}_direction"])
        if got is None:
            return None
        # Unlike the service, the archive says which way waves go, not where
        # they come from (checked against it at six places).
        u, v = travel(got[0], got[1] + 180)
        return byte(spread(u) * 10 + 128, 128), byte(spread(v) * 10 + 128, 128), byte(~np.isnan(got[0]) * 255)

    return make


def ocean(models, when):
    flow = models["meteofrance_currents"].read(when, ["ocean_u_current", "ocean_v_current"])
    warm = models["meteofrance_sea_surface_temperature"]
    # Sea temperature comes every six hours and hardly changes between.
    heat = warm.read(min(warm.times, key=lambda t: abs(t - when)), ["sea_surface_temperature"])
    if flow is None or heat is None:
        return None
    u, v = (byte(spread(x) * 3.6 * 12.7 + 128, 128) for x in flow)
    return u, v, byte(spread(heat[0]) * 7)


def more(models, when):
    """Seconds between waves and between swells, and the energy for storms."""
    gap = models["meteofrance_wave"].read(when, ["wave_period", "swell_wave_period"])
    cape = models["ncep_gfs025"].read(when, ["cape"])
    if gap is None or cape is None:
        return None
    return byte(spread(gap[0]) * 10), byte(spread(gap[1]) * 10), byte(cape[0] / 20)


def tide(models, when):
    got = models["meteofrance_currents"].read(when, ["sea_level_height_msl"])
    if got is None:
        return None
    level = np.clip(np.nan_to_num((spread(got[0]) + 8) * 100), 0, 65535).astype(np.uint16)
    return (level >> 8).astype(np.uint8), (level & 255).astype(np.uint8)


def points(folder, bands, tides):
    """Writes the week for each area of water and coast people fish in."""
    folder.mkdir(parents=True)
    week = np.pad(np.concatenate([bands, tides]), ((0, 0), (1, 9), (1, 9)), mode="edge")
    jobs = []
    for r in range(4, 24):  # 8 S to 48 S
        for c in range(4, 36):  # 103 E to 167 E
            jobs.append((r, c, week[:, r * 8 : r * 8 + 10, c * 8 : c * 8 + 10].reshape(len(week), 100)))

    def write(j):
        Image.fromarray(np.ascontiguousarray(j[2]), "L").save(folder / f"{j[0]}_{j[1]}.png", optimize=True)

    with ThreadPoolExecutor(4) as pool:
        list(pool.map(write, jobs))


LAYERS = {"wind": wind, "air": air, "press": press, "wave": waves("wave"), "swell": waves("swell_wave"), "ocean": ocean}
BANDS = {**{l: 3 for l in LAYERS}, "press": 1, "more": 3, "models": 3}
SOURCES = [*WIND, "ncep_gfs025", "meteofrance_wave", "meteofrance_currents", "meteofrance_sea_surface_temperature"]


def main(out, steps):
    began = time.time()
    now = datetime.now(timezone.utc)
    start = now.replace(hour=now.hour // 3 * 3, minute=0, second=0, microsecond=0)
    times = [start + timedelta(hours=3 * i) for i in range(steps)]
    with ThreadPoolExecutor(8) as pool:
        models = dict(zip(SOURCES, pool.map(Model, SOURCES)))
    version = f"{now:%Y%m%d%H%M}"

    made, high = {}, {}

    def job(task):
        layer, i = task
        try:
            if layer == "tide":
                got = tide(models, start + timedelta(hours=i))
                if got:
                    high[i] = got
                return None
            if layer == "more":
                made[layer, i] = more(models, times[i])
                return None
            if layer == "wind":
                own = {}
                bands = wind(models, times[i], own)
                if len(own) == len(WIND):
                    made["models", i] = tuple(own.values())
            else:
                bands = LAYERS[layer](models, times[i])
        except Exception as e:  # One broken file must not cost the whole update.
            print(f"{layer} {times[i]:%d %Hh}: {e!r}"[:300], flush=True)
            return None
        if not bands:
            return None
        made[layer, i] = bands
        save(out / version / layer / f"{i}.png", *bands)
        return layer, i

    hours = (steps - 1) * 3 + 1
    with ThreadPoolExecutor(20) as pool:
        tasks = [(l, i) for i in range(steps) for l in [*LAYERS, "more"]] + [("tide", i) for i in range(hours)]
        done = [d for d in pool.map(job, tasks) if d]
    # Where something is missing the numbers are 0, and the lists say so.
    empty = np.zeros((len(LAT), len(LON)), np.uint8)
    points(
        out / version / "points",
        np.stack([b for l, n in BANDS.items() for i in range(steps) for b in np.stack(made.get((l, i)) or [empty] * n)]
                 ).reshape(-1, len(LAT), len(LON)),
        np.stack([high[i][k] if i in high else empty for k in (0, 1) for i in range(hours)]),
    )
    have = {l: sorted(i for k, i in done if k == l) for l in LAYERS}
    manifest = {
        "version": version,
        "generated": int(now.timestamp()),
        "times": [int(t.timestamp()) for t in times],
        "bounds": [WEST, SOUTH, EAST, NORTH],
        "size": [len(LON), len(LAT)],
        "layers": have,
        "bands": BANDS,
        "more": sorted(i for l, i in made if l == "more" and made[l, i]),
        "tide": sorted(high),
        "models": sorted(i for l, i in made if l == "models"),
        "runs": {n: int(m.run.timestamp()) for n, m in models.items()},
    }
    (out / "manifest.json").write_text(json.dumps(manifest, separators=(",", ":")))
    total = sum(f.stat().st_size for f in out.rglob("*.png"))
    print({l: len(v) for l, v in have.items()}, f"{total / 1e6:.1f} MB in {time.time() - began:.0f} s", flush=True)
    # Wind is the point of the map: without most of it, keep the last good set.
    return 0 if len(have["wind"]) >= steps * 0.7 else 1


if __name__ == "__main__":
    n = int(sys.argv[sys.argv.index("--steps") + 1]) if "--steps" in sys.argv else 57
    sys.exit(main(Path(sys.argv[1]), n))
