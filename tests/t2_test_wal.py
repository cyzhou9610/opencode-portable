#!/usr/bin/env python3
"""T2 test: migrate a live WAL-mode source (sidecar handling + snapshot counts)."""

from __future__ import annotations

import json
import os
import shutil
import sqlite3
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parent
MIGRATE = PROJECT / "tools" / "migrate.py"
FIXTURE = HERE / "t2-wal-fixture"
TARGET = HERE / "t2-wal-target"

PRODUCER = r"""
import pathlib, sqlite3, sys, time
db, ready, stop = sys.argv[1], sys.argv[2], sys.argv[3]
connection = sqlite3.connect(db)
connection.execute("PRAGMA journal_mode=WAL")
connection.execute("PRAGMA wal_autocheckpoint=0")
connection.execute("CREATE TABLE sessions (id TEXT PRIMARY KEY, title TEXT)")
connection.execute("CREATE TABLE messages (id TEXT PRIMARY KEY, session_id TEXT, data TEXT)")
connection.execute("CREATE TABLE parts (id TEXT PRIMARY KEY, message_id TEXT)")
for index in range(3):
    connection.execute("INSERT INTO sessions VALUES (?, ?)", (f"ses_{index}", f"wal {index}"))
for index in range(7):
    connection.execute("INSERT INTO messages VALUES (?, ?, ?)", (f"msg_{index}", f"ses_{index % 3}", "wal body"))
for index in range(9):
    connection.execute("INSERT INTO parts VALUES (?, ?)", (f"prt_{index}", f"msg_{index % 7}"))
connection.commit()
pathlib.Path(ready).write_text("ready", encoding="utf-8")
while not pathlib.Path(stop).exists():
    time.sleep(0.05)
connection.close()
"""


def sha256_file(path: Path) -> str:
    import hashlib

    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def main() -> int:
    for path in (FIXTURE, TARGET):
        if path.exists():
            shutil.rmtree(path)
    home = FIXTURE / "home"
    engine = home / ".local" / "share" / "opencode"
    engine.mkdir(parents=True)
    ready = FIXTURE / "ready.flag"
    stop = FIXTURE / "stop.flag"
    producer = subprocess.Popen(
        [sys.executable, "-c", PRODUCER, str(engine / "opencode.db"), str(ready), str(stop)]
    )
    try:
        for _ in range(200):
            if ready.exists():
                break
            time.sleep(0.05)
        if not ready.exists():
            print("producer did not start")
            return 1
        wal = Path(str(engine / "opencode.db") + "-wal")
        print("source wal exists:", wal.exists(), "size:", wal.stat().st_size)
        before = {
            "db": (engine / "opencode.db").stat().st_mtime_ns,
            "wal": wal.stat().st_mtime_ns,
        }
        command = [
            sys.executable,
            str(MIGRATE),
            "--portable-root",
            str(TARGET),
            "--source-home",
            str(home),
        ]
        print("run:", " ".join(command))
        completed = subprocess.run(command, capture_output=True, text=True, encoding="utf-8")
        result = json.loads(completed.stdout)
        print("exit:", completed.returncode, "status:", result.get("status"))
        print("source counts:", result.get("source", {}).get("counts"))
        print("target counts:", result.get("destination", {}).get("counts"))
        print("source_unchanged:", result.get("source_unchanged"))
        after = {
            "db": (engine / "opencode.db").stat().st_mtime_ns,
            "wal": wal.stat().st_mtime_ns,
        }
        print("source mtimes unchanged:", before == after)
        target_db = TARGET / "data" / "data" / "opencode" / "opencode.db"
        target_wal = Path(str(target_db) + "-wal")
        target_shm = Path(str(target_db) + "-shm")
        print("target sidecars after migrate:", target_wal.exists(), target_shm.exists())
        if target_wal.exists() or target_shm.exists():
            print("target sidecars were not cleaned by migrate")
            return 1
        connection = sqlite3.connect("file:" + target_db.as_posix() + "?mode=ro", uri=True)
        try:
            counts = connection.execute(
                "SELECT (SELECT COUNT(*) FROM sessions),"
                "(SELECT COUNT(*) FROM messages),"
                "(SELECT COUNT(*) FROM parts)"
            ).fetchone()
            integrity = connection.execute("PRAGMA integrity_check").fetchone()[0]
        finally:
            connection.close()
        print("target direct counts:", counts, "integrity:", integrity)
        # Our own verification connection may have created sidecars; clean them.
        for sidecar in (target_wal, target_shm):
            if sidecar.exists():
                sidecar.unlink()
        if completed.returncode != 0:
            print(completed.stderr)
            return 1
        if counts != (3, 7, 9) or integrity != "ok":
            return 1
        if before != after:
            print("source mtime changed")
            return 1
        print("PASS: WAL source snapshot + target sidecar cleanup")
        return 0
    finally:
        stop.write_text("stop", encoding="utf-8")
        producer.wait(timeout=10)


if __name__ == "__main__":
    raise SystemExit(main())
