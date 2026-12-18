#!/usr/bin/env python3
"""Keep a working Wi-Fi connection; evaluate alternatives only when useful."""

import argparse
from concurrent.futures import ThreadPoolExecutor
from dataclasses import asdict, dataclass
import fcntl
import json
import os
from pathlib import Path
import re
import statistics
import subprocess
import sys
import time
import uuid


INTERVAL = 30
SPEED_INTERVAL = 900
SPEED_BYTES = 262144
MIN_MBPS = 1.5
# Optional preferred phone hotspot SSID (e.g. export WIFI_AUTOSWITCH_HOTSPOT="MyPhone")
HOTSPOT = os.environ.get("WIFI_AUTOSWITCH_HOTSPOT", "")
# Per-SSID score adjustments, e.g. {"MyPhone": 50, "SlowPublicWiFi": -50}
PREFERRED = {HOTSPOT: 50} if HOTSPOT else {}
STATE_DIR = Path.home() / ".local/state/wifi-autoswitch"
RUNTIME = Path(os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}"))
HTTPS_TARGETS = (
    ("https://www.gstatic.com/generate_204", "204"),
    ("https://cp.cloudflare.com/generate_204", "204"),
)


def run(*args, timeout=15):
    try:
        return subprocess.run(args, capture_output=True, text=True, timeout=timeout,
                              env={**os.environ, "LC_ALL": "C"})
    except subprocess.TimeoutExpired:
        return subprocess.CompletedProcess(args, 124, "", "timeout")


def log(message):
    print(message, flush=True)
    run("logger", "-t", "wifi-autoswitch", "--", message)


def fields(line):
    result, value, escaped = [], "", False
    for char in line:
        if escaped:
            value += char
            escaped = False
        elif char == "\\":
            escaped = True
        elif char == ":":
            result.append(value)
            value = ""
        else:
            value += char
    result.append(value)
    return result


def active():
    # Scan results can temporarily omit the active AP. Use device state instead.
    result = run("nmcli", "-t", "-f", "DEVICE,TYPE,STATE,CONNECTION,CON-UUID", "device")
    if result.returncode:
        return None
    for line in result.stdout.splitlines():
        device, kind, state, name, connection_uuid = fields(line)
        if kind == "wifi" and state == "connected" and connection_uuid:
            return device, connection_uuid, name
    return None


def candidates(device, current_uuid, *, hotspot_only=False):
    scan = run("nmcli", "-t", "-f", "SSID,SIGNAL", "device", "wifi", "list",
               "ifname", device, "--rescan", "yes", timeout=25)
    if scan.returncode:
        return []
    signals = {}
    for line in scan.stdout.splitlines():
        ssid, signal = fields(line)
        if ssid and signal.isdigit():
            signals[ssid] = max(signals.get(ssid, 0), int(signal))
    if hotspot_only:
        signals = {HOTSPOT: signals[HOTSPOT]} if signals.get(HOTSPOT) else {}
    if not signals:
        return []
    profiles = run("nmcli", "-t", "-f", "UUID,TYPE,AUTOCONNECT", "connection", "show")
    found = []
    for line in profiles.stdout.splitlines():
        connection_uuid, kind, automatic = fields(line)
        if kind != "802-11-wireless" or automatic != "yes" or connection_uuid == current_uuid:
            continue
        ssid_result = run("nmcli", "-g", "802-11-wireless.ssid", "connection", "show",
                          "uuid", connection_uuid)
        ssid = fields(ssid_result.stdout.rstrip("\n"))[0]
        signal = signals.get(ssid, 0)
        if signal > 0 and (ssid == HOTSPOT or signal >= 35):
            found.append((connection_uuid, ssid, signal))
    return sorted(found, key=lambda item: PREFERRED.get(item[1], 0) + item[2] / 4,
                  reverse=True)


@dataclass
class Quality:
    online: bool
    latency: float | None = None
    jitter: float | None = None
    loss: float | None = None
    mbps: float | None = None

    def bad(self):
        return (not self.online or
                (self.latency is not None and self.latency > 350) or
                (self.jitter is not None and self.jitter > 120) or
                (self.loss is not None and self.loss >= 30) or
                (self.mbps is not None and self.mbps < MIN_MBPS))

    def score(self):
        if not self.online:
            return 0
        return (100 - min(self.latency or 0, 1000) / 20 -
                min(self.jitter or 0, 500) / 10 - (self.loss or 0) / 2 -
                (25 if self.mbps is not None and self.mbps < MIN_MBPS else 0))


def ping(host):
    result = run("ping", "-n", "-c", "3", "-i", "0.3", "-W", "2", host, timeout=8)
    samples = [float(value) for value in re.findall(r"time[=<]([\d.]+)", result.stdout)]
    if not samples:
        return None
    return (statistics.median(samples),
            statistics.pstdev(samples), (3 - len(samples)) * 100 / 3)


def https(target):
    url, expected = target
    result = run("curl", "--noproxy", "*", "--silent", "--max-time", "5",
                 "--connect-timeout", "3", "-o", "/dev/null", "-w",
                 "%{http_code} %{time_total}", url, timeout=7)
    parts = result.stdout.split()
    if result.returncode == 0 and len(parts) == 2 and parts[0] == expected:
        return float(parts[1]) * 1000
    return None


def download():
    # A bounded small transfer detects severe slowness, not maximum line speed.
    result = run("curl", "--noproxy", "*", "--silent", "--fail", "--max-time", "8",
                 "--connect-timeout", "3", "--max-filesize", str(SPEED_BYTES),
                 "-o", "/dev/null", "-w", "%{http_code} %{size_download} %{time_total}",
                 f"https://speed.cloudflare.com/__down?bytes={SPEED_BYTES}", timeout=10)
    parts = result.stdout.split()
    if len(parts) == 3 and parts[0] == "200":
        size, seconds = float(parts[1]), float(parts[2])
        if seconds > 0 and (size == SPEED_BYTES or (result.returncode == 28 and size > 0)):
            return size * 8 / seconds / 1_000_000
    # A blocked test server is unknown speed, not proof that Wi-Fi is broken.
    return None


def measure(with_speed=False):
    with ThreadPoolExecutor(max_workers=4) as pool:
        pings = list(pool.map(ping, ("1.1.1.1", "8.8.8.8")))
        web = list(pool.map(https, HTTPS_TARGETS))
    reachable = [value for value in pings if value is not None]
    online = any(value is not None for value in web)
    if reachable:
        latency, jitter, loss = min(reachable, key=lambda item: item[2] * 10 + item[0])
    else:
        # ICMP may be filtered. Successful HTTPS keeps the connection healthy.
        latency, jitter, loss = None, None, None
    return Quality(online, latency, jitter, loss, download() if with_speed and online else None)


def connect(connection_uuid, device):
    return run("nmcli", "--wait", "20", "connection", "up", "uuid", connection_uuid,
               "ifname", device, timeout=25).returncode == 0


def rollback(marker):
    if not marker.exists():
        return
    data = json.loads(marker.read_text())
    current = active()
    if current is None or current[1] == data["candidate"]:
        log(f"Restoring previous Wi-Fi: {data['previous']}")
        for _ in range(2):
            if connect(data["previous"], data["device"]):
                break
            time.sleep(5)
    else:
        log("Rollback skipped: connection was changed separately")
    marker.unlink(missing_ok=True)


def watchdog(marker):
    time.sleep(150)
    rollback(marker)


def acceptable(before, after, preferred=False):
    if not after.online:
        return False
    # Turning on the phone hotspot explicitly requests using it, even if slower.
    if preferred:
        return True
    if not before.online:
        return True
    # Never retain a known slow candidate or regress from a healthy connection.
    if after.mbps is not None and after.mbps < MIN_MBPS:
        return False
    if before.mbps is not None and after.mbps is not None:
        if after.mbps < before.mbps * 0.7:
            return False
    return after.score() >= before.score() + 10 or (
        before.bad() and not after.bad())


def switch_reasons(ssid, quality, bad_count, settled):
    prefer_hotspot = bool(HOTSPOT) and ssid != HOTSPOT
    recovery = (bad_count >= 3 and (settled or not quality.online) and
                (not HOTSPOT or ssid != HOTSPOT or not quality.online))
    return recovery, prefer_hotspot


def trial(current, candidate, before):
    device, previous_uuid, previous_name = current
    connection_uuid, name, _ = candidate
    marker = RUNTIME / f"wifi-autoswitch-{uuid.uuid4().hex}.json"
    marker.write_text(json.dumps({"device": device, "previous": previous_uuid,
                                  "candidate": connection_uuid}))
    # nohup + a separate session keep rollback alive if the controller crashes.
    guard = subprocess.Popen(["nohup", sys.executable, str(Path(__file__).resolve()),
                              "--watchdog", str(marker)], start_new_session=True,
                             stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                             stderr=subprocess.DEVNULL)
    log(f"Testing '{name}' from '{previous_name}'; automatic rollback armed (150s)")
    accepted = False
    started = time.monotonic()
    try:
        if not connect(connection_uuid, device):
            return False
        # The existing VPN dispatcher may need up to 44 seconds to recover.
        time.sleep(45)
        first = measure()
        time.sleep(5)
        second = measure(with_speed=True)
        now = active()
        if now is None or now[1] != connection_uuid:
            return False
        preferred = name == HOTSPOT and previous_name != HOTSPOT
        accepted = (marker.exists() and time.monotonic() - started < 135 and
                    acceptable(before, first, preferred) and
                    acceptable(before, second, preferred))
        log(f"Trial '{name}': {json.dumps(asdict(second))}; accepted={accepted}")
        if accepted:
            marker.unlink(missing_ok=True)
        return accepted
    finally:
        if not accepted:
            rollback(marker)
        if not marker.exists():
            guard.terminate()
            guard.wait(timeout=5)


def write_status(current, quality, bad_count, speed_due):
    STATE_DIR.mkdir(parents=True, exist_ok=True)
    data = {"updated": time.time(), "connection": current,
            "quality": asdict(quality), "bad_samples": bad_count,
            "next_speed_test_in": max(0, round(speed_due - time.monotonic()))}
    temporary = STATE_DIR / "status.tmp"
    temporary.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n")
    temporary.replace(STATE_DIR / "status.json")


def daemon():
    with (RUNTIME / "wifi-autoswitch.lock").open("w") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return
        log("Quality-based Wi-Fi controller started; healthy connections are retained")
        last_uuid, last_change, speed_due = None, time.monotonic(), 0
        bad_count, speed, rejected = 0, None, {}
        while True:
            try:
                current = active()
                if current is None:
                    # Leave disconnections, manual disconnects and radio-off to NM.
                    last_uuid, bad_count = None, 0
                    time.sleep(INTERVAL)
                    continue
                if current[1] != last_uuid:
                    last_uuid, last_change = current[1], time.monotonic()
                    bad_count, speed, speed_due = 0, None, 0
                testing_speed = time.monotonic() >= speed_due
                quality = measure(testing_speed)
                if active() != current:
                    continue
                if testing_speed:
                    speed = quality.mbps
                    speed_due = time.monotonic() + SPEED_INTERVAL
                quality.mbps = speed
                bad_count = bad_count + 1 if quality.bad() else 0
                write_status(current, quality, bad_count, speed_due)
                # Respect a manual choice/startup for three minutes, unless offline.
                settled = time.monotonic() - last_change >= 180
                recovery, prefer_hotspot = switch_reasons(
                    current[2], quality, bad_count, settled)
                if recovery or prefer_hotspot:
                    for candidate in candidates(current[0], current[1], hotspot_only=not recovery):
                        if rejected.get(candidate[0], 0) > time.monotonic():
                            continue
                        if active() != current:
                            break
                        before = measure(with_speed=True)
                        if active() != current:
                            break
                        if recovery and not before.bad() and not prefer_hotspot:
                            # A transient problem has already cleared.
                            bad_count, speed = 0, before.mbps
                            speed_due = time.monotonic() + SPEED_INTERVAL
                            break
                        accepted = trial(current, candidate, before)
                        if not accepted:
                            cooldown = 120 if candidate[1] == HOTSPOT else 1800
                            rejected[candidate[0]] = time.monotonic() + cooldown
                        now = active()
                        last_uuid = now[1] if now else None
                        last_change = time.monotonic() + 120  # Five-minute dwell.
                        bad_count, speed, speed_due = 0, None, 0
                        break  # At most one trial per decision.
                time.sleep(INTERVAL)
            except Exception as error:
                log(f"Wi-Fi check failed: {type(error).__name__}: {error}")
                time.sleep(INTERVAL)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--probe", action="store_true", help="Measure only; never switch")
    parser.add_argument("--watchdog", type=Path)
    args = parser.parse_args()
    if args.watchdog:
        watchdog(args.watchdog)
    elif args.probe:
        print(json.dumps({"connection": active(), "quality": asdict(measure(True))},
                         ensure_ascii=False, indent=2))
    else:
        daemon()
