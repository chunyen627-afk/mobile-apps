"""Read the watch's charging journal status through an authenticated local ADB forward."""
import argparse
from contextlib import closing
import json
from pathlib import Path
import socket
import sqlite3
import subprocess
import time


def run(adb, *args):
    return subprocess.run([adb, *args], capture_output=True, text=True, timeout=8, check=True,
                          creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0)).stdout.strip()


def device(adb, serial, fallback):
    # Match the paired device's hardware serial, including Android's TLS mDNS suffix.
    prefix = "adb-" + serial + "-"
    devices = [line.split("\t")[0] for line in run(adb, "devices").splitlines()
               if line.endswith("\tdevice")]
    for name in devices:
        if name == serial or name.startswith(prefix):
            return name
    for line in run(adb, "mdns", "services").splitlines():
        parts = line.split()
        if len(parts) >= 3 and parts[0].startswith(prefix) and "_adb-tls-connect._tcp" in line:
            address = parts[-1]
            if address not in devices:
                run(adb, "connect", address)
            return address
    if fallback and fallback in devices:
        return fallback
    raise OSError("watch unavailable")


def status(adb, target, after=None):
    port = run(adb, "-s", target, "forward", "tcp:0", "localabstract:watch7bridge.charge.v1")
    if not port.isdigit():
        raise OSError("local forward unavailable")
    try:
        with socket.create_connection(("127.0.0.1", int(port)), timeout=4) as stream:
            with stream.makefile("rb") as reader:
                report = json.loads(reader.readline(2048))
                if after is not None:
                    stream.sendall(after.to_bytes(8, "big"))
                    report["page"] = json.loads(reader.readline(12_000))
        if report.get("version") != 1:
            raise ValueError("unknown monitor version")
        return report
    finally:
        run(adb, "-s", target, "forward", "--remove", "tcp:" + port)


def evaluate(report, state, peek):
    issue = report.get("issue")
    if not issue or not report.get("source"):
        return {"result": "quiet"}
    now = time.time() * 1000
    if not -120_000 <= now - report["at"] <= 12 * 60_000:
        return {"result": "unavailable"}
    if issue["kind"] not in ("flat", "falling"):
        return {"result": "unavailable"}
    with closing(sqlite3.connect(state)) as db, db:
        db.execute("CREATE TABLE IF NOT EXISTS delivered(id INTEGER PRIMARY KEY)")
        if peek:
            seen = db.execute("SELECT 1 FROM delivered WHERE id=?", (issue["id"],)).fetchone()
        else:
            seen = db.execute("INSERT OR IGNORE INTO delivered VALUES (?)", (issue["id"],)).rowcount == 0
        if seen:
            return {"result": "quiet"}
    return {"result": "alert", "kind": issue["kind"], "startPercent": issue["start"],
            "currentPercent": report["level"], "minutes": (report["at"] - issue["since"]) // 60_000,
            "temperatureC": report["temp"] / 10 if report.get("temp") is not None else None}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--config", type=Path, required=True)
    parser.add_argument("--archive", action="store_true", help="copy new charge samples into the private local journal")
    parser.add_argument("--peek", action="store_true", help="do not mark an incident as delivered")
    parser.add_argument("--diagnose", action="store_true", help="show the latest sample without changing delivery state")
    args = parser.parse_args()
    config = json.loads(args.config.read_text(encoding="utf-8-sig"))
    try:
        target = device(config["adb"], config["serial"], config.get("endpoint"))
        state = args.config.with_suffix(".sqlite")
        report = status(config["adb"], target)
        if report.get("instance") != config["instance"]:
            raise ValueError("different watch")
        if args.archive:
            with closing(sqlite3.connect(state)) as db, db:
                db.execute("CREATE TABLE IF NOT EXISTS samples(at INTEGER PRIMARY KEY, percent INTEGER, source INTEGER, status INTEGER, temperature_tenths_c INTEGER)")
                cursor = db.execute("SELECT COALESCE(MAX(at),0) FROM samples").fetchone()[0]
                for _ in range(120):
                    page_report = status(config["adb"], target, cursor)
                    if page_report.get("instance") != config["instance"]:
                        raise ValueError("different watch")
                    page = page_report["page"]
                    rows = page["rows"]
                    if any(len(row) != 5 or row[0] <= cursor for row in rows): raise ValueError("invalid journal cursor")
                    db.executemany("INSERT OR IGNORE INTO samples VALUES (?,?,?,?,?)", rows)
                    if not page["more"]: break
                    if not rows: raise ValueError("empty unfinished page")
                    cursor = rows[-1][0]
        if args.diagnose:
            result = report
        else:
            result = evaluate(report, args.config.with_suffix(".sqlite"), args.peek)
    except (OSError, subprocess.SubprocessError, ValueError, KeyError, sqlite3.Error):
        result = {"result": "unavailable"}
    print(json.dumps(result, ensure_ascii=False))


if __name__ == "__main__":
    main()
