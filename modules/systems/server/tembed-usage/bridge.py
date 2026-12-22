#!/usr/bin/env python3
"""Forward subscription counters to a T-Embed. Only CLI tools handle sign-in."""
import argparse
import concurrent.futures
from dataclasses import dataclass
from datetime import datetime, timedelta
from decimal import Decimal, InvalidOperation
from zoneinfo import ZoneInfo
import hashlib
from http.server import BaseHTTPRequestHandler, HTTPServer
import hmac
import json
import math
import os
from pathlib import Path
import re
import select
import signal
import subprocess
import sys
import threading
import tempfile
import time

MAX_GROUPS = 6


def timestamp(value):
    if isinstance(value, str):
        return int(datetime.fromisoformat(value.replace("Z", "+00:00")).timestamp())
    return int(value or 0)


@dataclass(frozen=True)
class Window:
    left: int = -1
    reset: int = 0


@dataclass(frozen=True)
class Group:
    name: str
    short: Window = Window()
    week: Window = Window()
    balance: int = -1  # Millionths, -1 unavailable, -2 unlimited.
    account: str = ""


def balance_of(credits):
    if not credits:
        return -1
    if credits.get("unlimited"):
        return -2
    try:
        value = Decimal(str(credits.get("balance")))
        if value.is_finite() and 0 <= value < 10**10:
            return int(value * 1000000)
    except InvalidOperation:
        pass
    return -1


class Ledger:
    """Count observed decreases only. Never count a top-up as spending."""
    def __init__(self, folder=None):
        self.file = Path(folder)/"credits.json" if folder else None
        self.state = {}
        if self.file and self.file.exists():
            self.state = json.loads(self.file.read_text())

    def update(self, group, now):
        if group.balance < 0:
            return
        day = datetime.fromtimestamp(now, ZoneInfo("America/Detroit")).date()
        today = day.isoformat()
        state = self.state
        if state.get("account") != group.account:
            state = {"account": group.account, "days": {}}
        days = state["days"]
        days.setdefault(today, 0)
        gap = now - state.get("last", 0)
        if 0 < gap <= 360 and "balance" in state:
            days[today] += max(0, state["balance"] - group.balance)
        else:
            state["partial"] = today
        state.update(last=now, balance=group.balance, today=today,
                     days={k:v for k,v in days.items() if k >= (day-timedelta(days=7)).isoformat()})
        self.state = state
        if self.file:
            temp = self.file.with_suffix(".tmp")
            temp.write_text(json.dumps(state))
            temp.replace(self.file)

    def fields(self, group):
        if group.balance < 0:
            return [group.balance, -1, -1, 0] + [-1]*7
        state = self.state
        day = datetime.fromisoformat(state["today"]).date()
        dates = [(day-timedelta(days=i)).isoformat() for i in range(7,-1,-1)]
        full = [state["days"][d] for d in dates[:-1]
                if d in state["days"] and d > state.get("partial", "")]
        bars = [state["days"].get(d,-1) for d in dates[1:]]
        cents = lambda n: (n+5000)//10000 if n >= 0 else -1
        return [cents(group.balance), cents(bars[-1]), cents(sum(full)//len(full)) if full else -1,
                int(state.get("partial") == state["today"]), *map(cents, bars)]


def number(value, maximum):
    return type(value) in (int, float) and math.isfinite(value) and 0 <= value <= maximum


def percent(value):
    # Reserve 0 for exhausted quotas, 100 for truly full ones.
    return 0 if value <= 0 else 100 if value >= 100 else max(1, min(99, round(value)))


def codex_group(limits, account=""):
    if not limits or (limits.get("limit_id") or limits.get("limitId") or "codex") != "codex":
        return None
    windows = {}
    for key in ("primary", "secondary"):
        bucket = limits.get(key) or {}
        minutes = bucket.get("window_minutes", bucket.get("windowDurationMins"))
        used = bucket.get("used_percent", bucket.get("usedPercent"))
        if minutes in (300, 10080) and number(used, 100):
            reset = timestamp(bucket.get("resets_at", bucket.get("resetsAt")))
            windows[minutes] = Window(percent(100 - used), reset)
    if windows:
        return Group("Codex", windows.get(300, Window()), windows.get(10080, Window()),
                     balance_of(limits.get("credits")), hashlib.sha256(account.encode()).hexdigest())


def agy_groups(result):
    data = result.get("command", {}).get("data", result)
    groups = []
    for item in data.get("groups", []):
        windows = {}
        name = item.get("name") or item.get("display_name") or item.get("group_name") or ""
        for bucket in item.get("buckets", []):
            key = bucket.get("window")
            fraction = bucket.get("remaining_fraction")
            if key not in ("5h", "weekly") or not number(fraction, 1):
                continue
            windows[key] = Window(percent(100 * fraction), timestamp(bucket.get("reset_time")))
            if not name:
                name = str(bucket.get("id", "")).rsplit("-", 1)[0]
        if not windows:
            continue
        if name.lower() == "3p" or ("claude" in name.lower() and "gpt" in name.lower()):
            name = "Claude / GPT"
        name = re.sub(r" models?$", "", name, flags=re.I).strip()
        name = re.sub(r"[^A-Za-z0-9 +./_-]", "", name)[:20] or "Group " + str(len(groups)+1)
        groups.append(Group(name, windows.get("5h", Window()), windows.get("weekly", Window())))
    # Keep the home gauge tied to Gemini even when another pool is lower.
    groups.sort(key=lambda g: (g.short.left < 0, "gemini" not in g.name.lower()))
    return groups[:MAX_GROUPS]


def stop_child(proc):
    if proc.poll() is None:
        os.killpg(proc.pid, signal.SIGTERM)
        try:
            proc.wait(1)
        except subprocess.TimeoutExpired:
            os.killpg(proc.pid, signal.SIGKILL)
            proc.wait()


def cli_read(argv, cwd, timeout=25):
    with subprocess.Popen(argv, cwd=cwd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                          stderr=subprocess.DEVNULL, start_new_session=True) as proc:
        try:
            output = proc.communicate(timeout=timeout)[0]
            if proc.returncode:
                raise RuntimeError(f"{argv[0]} exited {proc.returncode}")
            return output.strip()
        finally:
            stop_child(proc)


def read_agy():
    with tempfile.TemporaryDirectory() as cwd:
        version = re.fullmatch(rb"v?(\d+)\.(\d+)\.(\d+)", cli_read(["agy", "--version"], cwd))
        if not version or tuple(map(int, version.groups())) < (1, 1, 11):
            raise RuntimeError("agy 1.1.11+ required")
        if tuple(map(int, version.groups())) >= (1, 5, 22):
            raw = cli_read(["agy", "usage", "--json"], cwd)
        else:
            models = cli_read(["agy", "models"], cwd)
            if not models or b"sign in" in models.lower():
                raise RuntimeError("Sign in with agy")
            raw = cli_read(["agy", "--log-file", os.devnull, "--output-format", "json", "-p=/usage"], cwd)
        groups = agy_groups(json.loads(raw))
        if not groups:
            raise RuntimeError("No Antigravity quota windows")
        return groups


def read_codex():
    with tempfile.TemporaryDirectory() as cwd, subprocess.Popen(
        ["codex", "app-server"], cwd=cwd, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL, start_new_session=True,
    ) as proc:
        def send(method, params, req=None):
            msg = {"method": method, "params": params}
            if req is not None:
                msg["id"] = req
            proc.stdin.write(json.dumps(msg).encode() + b"\n")
            proc.stdin.flush()

        try:
            send("initialize", {"clientInfo": {"name": "tembed_usage", "version": "1.0"}}, 0)
            end = time.monotonic() + 20
            pending = b""
            while select.select([proc.stdout], [], [], max(0, end-time.monotonic()))[0]:
                chunk = os.read(proc.stdout.fileno(), 65536)
                if not chunk:
                    break
                pending += chunk
                while b"\n" in pending:
                    line, pending = pending.split(b"\n", 1)
                    msg = json.loads(line)
                    if "error" in msg:
                        raise RuntimeError("Codex rate limits unavailable")
                    if msg.get("id") == 0:
                        send("initialized", {})
                        send("account/rateLimits/read", {}, 1)
                    elif msg.get("id") == 1:
                        result = msg["result"]
                        group = codex_group((result.get("rateLimitsByLimitId") or {}).get("codex")
                                            or result.get("rateLimits"), result.get("accountId") or "")
                        if not group:
                            raise RuntimeError("No Codex subscription windows")
                        return group
            raise RuntimeError("Codex app-server unavailable")
        finally:
            stop_child(proc)


class Feed:
    """Keep the polling schedule independent of clients and HTTP request volume."""
    def __init__(self, folder=None):
        self.ledger = Ledger(folder)
        self.groups = [[Group("Codex")], []]
        self.stamps = [0, 0]
        self.history = {}
        self.lock = threading.Lock()

    def record(self, index, result, now):
        with self.lock:
            if index == 0:
                self.ledger.update(result[0], now)
            self.groups[index] = result
            self.stamps[index] = now
            for group in result:
                key = (index, group.name)
                samples = self.history.setdefault(key, {})
                if group.short.left >= 0:
                    samples[now // 600] = group.short.left
                self.history[key] = {k: v for k, v in samples.items() if k > now // 600 - 30}

    def poll(self, index):
        fn = (read_codex, read_agy)[index]
        while True:
            try:
                result = fn()
                self.record(index, result if index else [result], int(time.time()))
            except Exception as err:
                print(f"{fn.__name__} failed ({type(err).__name__}). Check CLI sign-in.",
                      file=sys.stderr, flush=True)
            time.sleep(120)

    def packet(self, credits=False):
        with self.lock:
            now = int(time.time())
            fields = ["Q1", now, *self.stamps]
            if credits:
                fields[0] = "Q2"
                fields.extend(self.ledger.fields(self.groups[0][0]))
            for i, groups in enumerate(self.groups):
                for group in groups:
                    samples = self.history.get((i, group.name), {})
                    trend = "".join(f"{samples.get(k, 255):02x}" for k in range(now//600-29, now//600+1))
                    fields += [group.name, group.short.left, group.short.reset,
                               group.week.left, group.week.reset, trend]
            return ("|".join(map(str, fields)) + "\n").encode("ascii")


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass  # Never log request headers or caller-controlled input.

    def do_GET(self):
        if self.path != "/v1/tembed-usage":
            self.send_error(404)
            return
        auth = self.headers.get("Authorization", "").encode("latin1")
        if not hmac.compare_digest(auth, self.server.auth):
            self.send_error(401)
            return
        packet = self.server.feed.packet(self.headers.get("X-Viewer-Version") == "2")
        self.send_response(200)
        self.send_header("Content-Type", "text/plain")
        self.send_header("Cache-Control", "private, no-store")
        self.send_header("Content-Length", str(len(packet)))
        self.end_headers()
        self.wfile.write(packet)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    if args.check:
        success = True
        with concurrent.futures.ThreadPoolExecutor(2) as pool:
            for job in [pool.submit(read_codex), pool.submit(read_agy)]:
                try:
                    print(job.result())
                except Exception as err:
                    print(type(err).__name__, str(err)[:120], file=sys.stderr)
                    success = False
        return 0 if success else 1

    key = (Path(os.environ["CREDENTIALS_DIRECTORY"]) / "viewer-key").read_bytes().strip()
    if not re.fullmatch(b"[0-9a-f]{64}", key):
        raise SystemExit("Invalid viewer key")
    with HTTPServer(("127.0.0.1", 8798), Handler) as server:
        server.auth = b"Bearer " + key
        server.feed = Feed(os.environ.get("STATE_DIRECTORY"))
        for i in range(2):
            threading.Thread(target=server.feed.poll, args=(i,), daemon=True).start()
        server.serve_forever()


if __name__ == "__main__":
    sys.exit(main())
