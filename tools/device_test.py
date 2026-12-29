"""Drives the real APK on an emulator or phone over adb.

Usage: python3 tools/device_test.py <apk> <screenshot-dir>
It clears the app's data, so only run it on a test device.
"""
import os
import re
import subprocess
import sys
import threading
import time
import xml.etree.ElementTree as ET

APP = "au.fishmate.fishmate"
apk, shots = sys.argv[1], sys.argv[2]
os.makedirs(shots, exist_ok=True)
results = []


def adb(*args, check=True, binary=False):
    p = subprocess.run(["adb", *args], capture_output=True, timeout=180)
    if check and p.returncode:
        raise RuntimeError(f"adb {' '.join(args)}: {p.stderr.decode(errors='replace')}")
    return p.stdout if binary else p.stdout.decode(errors="replace")


def sh(cmd, check=False):
    return adb("shell", cmd, check=check)


def nodes():
    for _ in range(4):
        sh("rm -f /sdcard/ui.xml")
        sh("uiautomator dump /sdcard/ui.xml")
        xml = sh("cat /sdcard/ui.xml")
        if xml.startswith("<?xml"):
            out = []
            for n in ET.fromstring(xml).iter("node"):
                label = " ".join(x for x in (n.get("text"), n.get("content-desc"), n.get("hint")) if x)
                x1, y1, x2, y2 = map(int, re.findall(r"-?\d+", n.get("bounds")))
                out.append((label.replace("\n", " "), (x1 + x2) // 2, (y1 + y2) // 2))
            return out
        time.sleep(1)
    return []


def find(pattern, wait=20, scroll=False):
    end = time.time() + wait
    swipes = 0
    while True:
        seen = nodes()
        # A slow emulator can raise "isn't responding" over anything.
        for label, x, y in seen:
            if label.strip() == "Wait":
                sh(f"input tap {x} {y}")
        for label, x, y in seen:
            if re.search(pattern, label, re.I):
                return x, y
        if scroll and swipes < 16:
            sh("input swipe 500 1600 500 700 300")
            swipes += 1
        elif time.time() > end:
            raise AssertionError(f"not found on screen: {pattern}")
        time.sleep(1)


def tap(pattern, **kw):
    x, y = find(pattern, **kw)
    sh(f"input tap {x} {y}")
    time.sleep(1.5)


def shot(name):
    with open(os.path.join(shots, name + ".png"), "wb") as f:
        f.write(adb("exec-out", "screencap", "-p", binary=True))


def launch():
    sh(f"am start -W -n {APP}/.MainActivity", check=True)
    time.sleep(3)


def restart():
    sh(f"am force-stop {APP}")
    for package in ("com.android.permissioncontroller", "com.google.android.permissioncontroller",
                    "com.android.packageinstaller", "com.google.android.packageinstaller"):
        sh(f"am force-stop {package}")
    launch()


def today():
    """The app opens on the map; the spot's own page is the second tab."""
    restart()
    tap(r"Today.*Tab 2 of 5", wait=90)


def layer(name):
    """Chooses a map layer, from the full list if its button does not fit."""
    try:
        tap(f"^{name}", wait=3)
    except AssertionError:
        tap("^More$")
        tap(f"^{name}")
    time.sleep(3)
    find(HOUR, wait=90)
    time.sleep(3)


HOUR = r"\d:\d\d [AP]M"  # the time bar shows an hour once data arrives


def step(name, fn):
    try:
        fn()
        results.append((name, "PASS", ""))
    except Exception as e:  # keep going so one failure does not hide the rest
        results.append((name, "FAIL", str(e)[:300]))
        shot("fail-" + re.sub(r"\W+", "-", name))
    print(results[-1], flush=True)


def install():
    adb("uninstall", APP, check=False)
    adb("install", apk)
    launch()
    find("Where do you fish", wait=60)
    shot("01-welcome")


def gps_denied():
    tap("Use my location")
    tap(r"^(don.t allow|deny)$")
    try:
        find("does not have permission", wait=10)
    except AssertionError:
        # The message leaves after 12 seconds, and reading the screen can take
        # longer than that on Android 10. Ask, and refuse, once more.
        tap("Use my location")
        if any(re.search(r"^(don.t allow|deny)$", n[0], re.I) for n in nodes()):
            tap(r"^(don.t allow|deny)$")
        find("does not have permission", wait=20)
    shot("02-location-refused")


def popular_place():
    today()
    tap(r"^Fremantle$", wait=40)
    find("Best time to go|No favourable time|Not enough information", wait=60)
    shot("03-home")
    find("Ease of fishing", scroll=True)
    find("Confidence", scroll=True)
    shot("03a-assessment")
    find("Likely .* to ", scroll=True)
    sh("input swipe 500 1500 500 700 600")
    time.sleep(1)
    shot("03b-wind")
    find("Swell from the", scroll=True)
    sh("input swipe 500 1500 500 900 600")
    time.sleep(1)
    shot("03c-sea")
    find("Weather data by Open-Meteo", scroll=True)
    shot("04-home-bottom")


def sheltered_spot():
    # The model has no waves in Brisbane's own sea cell, so they must come
    # from the nearest water that has them.
    today()
    tap(r"Fremantle.*tap to change", wait=30)
    tap("Search for a place")
    find(r"^Search$", wait=15)
    time.sleep(2)
    sh("input text Brisbane")
    sh("input keyevent 66")
    tap(r"^Brisbane.*Queensland", wait=30)
    tap(r"Today.*Tab 2 of 5")
    find("Brisbane.*tap to change", wait=30)
    shot("21-brisbane")
    find("nearest open water|for the open sea", scroll=True, wait=30)
    shot("22-brisbane-sea")


def voice():
    today()
    tap("Hear the forecast", scroll=True, wait=30)
    time.sleep(1)
    shot("05-voice")
    labels = " ".join(n[0] for n in nodes())
    if "could not read the forecast" in labels:
        raise AssertionError("text-to-speech unavailable on this image (error message shown correctly)")
    if "Stop speaking" in labels:
        tap("Stop speaking")


def forecast_and_day():
    restart()
    tap(r"Week.*Tab 3 of 5")
    find("next 7 days")
    shot("06-forecast")
    tap(r"^Tomorrow")
    find("Why |No favourable time", wait=15)
    shot("07a-day-top")
    find("Wind tomorrow at", scroll=True, wait=15)
    find("Hour by hour", scroll=True, wait=15)
    shot("07-day")
    sh("input swipe 500 1600 500 900 300")
    find("Sun and moon", scroll=True, wait=30)
    shot("08-day-detail")


def weather_map():
    # Once with animations on, once with them off (streaks are then still).
    sh("settings put global animator_duration_scale 1")
    try:
        today()
        find("tap to change", wait=40)
        shot("23-home-moving")
        tap(r"Map.*Tab 1 of 5")
        find(HOUR, wait=60)
        time.sleep(10)  # let the map pictures finish
        shot("14-map-wind")
    finally:
        sh("settings put global animator_duration_scale 0")
    restart()
    find(HOUR, wait=60)
    for i, name in enumerate(("Waves", "Swell", "Rain", "Temp", "Sea temp", "Current", "Pressure", "Clouds", "Gusts", "Radar", "Air")):
        layer(name)
        shot(f"18-map-{i:02}-{name.lower().replace(' ', '-')}")
        if any("could not be" in n[0] for n in nodes()):
            raise AssertionError(f"{name} map failed to load")


def map_playback():
    restart()
    find(HOUR, wait=60)
    def shown():
        for _ in range(10):  # a moving screen cannot always be read
            for n in nodes():
                if re.search(HOUR, n[0], re.I):
                    return n[0]
            time.sleep(1)
        raise AssertionError("no time on the map")
    before = shown()
    # The button is not looked up again: a playing map cannot be read.
    x, y = find("^Play forecast")
    sh(f"input tap {x} {y}")
    time.sleep(8)
    sh(f"input tap {x} {y}")
    time.sleep(3)
    after = shown()
    shot("19-map-played")
    if before == after:
        raise AssertionError(f"the map did not move on from {before}")


def search():
    restart()
    tap(r"Spots.*Tab 4 of 5")
    tap("Search for a place")
    find(r"^Search$", wait=15)
    time.sleep(2)  # the text box takes focus by itself
    sh("input text Mandurah")
    sh("input keyevent 66")
    tap(r"^Mandurah.*Western Australia", wait=30)
    find("^Mandurah", wait=30)
    shot("09-search-result")


def logbook():
    restart()
    tap(r"Logbook.*Tab 5 of 5")
    tap("Record a fishing trip")
    find("How many fish|New trip")
    tap("Save trip", scroll=True)
    find("1 trip, 0 with fish", wait=20)
    shot("10-logbook")


def notifications():
    restart()
    tap(r"^Settings$")
    shot("11-settings")
    tap("Tell me about excellent conditions", scroll=True)
    if int(sh("getprop ro.build.version.sdk").strip()) >= 33:
        tap(r"^allow$")
    find("Alert me when the score", scroll=True, wait=15)
    shot("12-notifications-on")


def update_check():
    restart()
    tap(r"^Settings$")
    tap("Check for updates", scroll=True)
    find("No published release|latest version|Update available|could not be checked|Could not reach", wait=30)
    shot("13-update-check")


def persistence_and_upgrade():
    adb("install", "-r", apk)
    launch()
    find("Mandurah", wait=40)
    shot("17-after-update")
    tap(r"Logbook.*Tab 5 of 5")
    find("1 trip", wait=15)


def offline():
    sh("svc wifi disable")
    sh("svc data disable")
    try:
        time.sleep(3)
        today()
        find("Mandurah.*tap to change", wait=30)
        tap("Refresh forecast", scroll=True, wait=30)
        time.sleep(12)
        for _ in range(12):  # back to the top, where the notice is
            sh("input swipe 500 700 500 1900 200")
        find("No internet|took too long|Showing the saved forecast", scroll=False, wait=30)
        shot("14-offline")
    finally:
        sh("svc wifi enable")
        sh("svc data enable")


def large_text():
    sh("settings put system font_scale 1.6")
    try:
        today()
        find("Mandurah.*tap to change", wait=30)
        shot("15-large-text")
    finally:
        sh("settings put system font_scale 1.0")


def screen_sizes():
    # The same phone told to be a small phone, then a tablet.
    try:
        for name, size in (("small", "640x1136"), ("tablet", "1600x2560")):
            sh(f"wm size {size}")
            sh("wm density 320")
            today()
            find("tap to change", wait=40)
            time.sleep(3)
            shot(f"24-{name}-home")
            tap(r"Week.*Tab 3 of 5")
            time.sleep(2)
            shot(f"25-{name}-forecast")
            tap(r"Map.*Tab 1 of 5")
            find(HOUR, wait=60)
            time.sleep(6)
            shot(f"26-{name}-map")
            tap(r"Spots.*Tab 4 of 5")
            find("Add by coordinates", wait=20)
            shot(f"27-{name}-spots")
    finally:
        sh("wm size reset")
        sh("wm density reset")


def gps_granted():
    sh(f"pm clear {APP}", check=True)
    sh(f"pm grant {APP} android.permission.ACCESS_FINE_LOCATION", check=True)
    sh(f"pm grant {APP} android.permission.ACCESS_COARSE_LOCATION", check=True)
    sh("settings put secure location_mode 3")
    done = threading.Event()

    def feed():  # an emulator only reports a position while one is being sent
        while not done.is_set():
            adb("emu", "geo", "fix", "115.746", "-32.056", check=False)
            time.sleep(1)

    thread = threading.Thread(target=feed)
    thread.start()
    try:
        time.sleep(5)
        launch()
        tap("Use my location", wait=40)
        seen = []
        end = time.time() + 60
        while time.time() < end:
            labels = [n[0] for n in nodes() if n[0]]
            if any(re.search(r"My location", x, re.I) for x in labels):
                shot("16-gps")
                return
            seen += [x for x in labels if re.search("location|permission|Australia", x, re.I) and x not in seen]
            time.sleep(1)
        raise AssertionError("no GPS spot; messages seen: " + " / ".join(seen))
    finally:
        done.set()
        thread.join()


adb("wait-for-device")
sh("settings put secure immersive_mode_confirmations confirmed")
# Let the freshly booted system settle, and keep its own "not responding"
# dialogs off the screen. Crashes and ANRs are still read from logcat.
sh("settings put global hide_error_dialogs 1")
time.sleep(45)
adb("logcat", "-c", check=False)
for fn in (install, gps_denied, popular_place, sheltered_spot, voice, forecast_and_day, weather_map, map_playback, search, logbook, notifications,
           update_check, persistence_and_upgrade, offline, large_text, screen_sizes, gps_granted):
    step(fn.__name__, fn)

crashes = [l for l in adb("logcat", "-d", check=False).splitlines() if "FATAL EXCEPTION" in l or f"ANR in {APP}" in l]
results.append(("no crashes in logcat", "FAIL" if crashes else "PASS", " | ".join(crashes[:3])))
with open(os.path.join(shots, "results.md"), "w") as f:
    f.write("| Step | Result | Detail |\n|---|---|---|\n")
    for r in results:
        f.write("| " + " | ".join(r) + " |\n")
with open(os.path.join(shots, "logcat.txt"), "w", encoding="utf-8") as f:
    f.write(adb("logcat", "-d", "-s", "flutter:V", "AndroidRuntime:E", check=False))
print(open(os.path.join(shots, "results.md")).read())
# A missing speech engine on an emulator image is reported but does not fail the run.
sys.exit(1 if any(r[1] == "FAIL" and r[0] != "voice" for r in results) else 0)
