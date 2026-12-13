#!/usr/bin/env python3
"""T2 local test: backup_portable.py against the migrated synthetic fixture.

Run after t2_test_migrate.py. Writes only below test-data/t2-*.
"""

from __future__ import annotations

import hashlib
import json
import shutil
import sqlite3
import subprocess
import sys
import time
import zipfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parent
TOOL = PROJECT / "tools" / "backup_portable.py"
PORTABLE = HERE / "t2-target"
OUT_DIR = HERE / "t2-backups"
EXTRACT_DIR = HERE / "t2-unzip"


def log(message: str) -> None:
    print(f"[test-backup-portable] {message}", flush=True)


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def run(args: list[str]) -> tuple[int, dict]:
    command = [sys.executable, str(TOOL)] + args
    log("run: " + " ".join(command))
    completed = subprocess.run(command, capture_output=True, text=True, encoding="utf-8")
    if completed.stderr:
        print(completed.stderr.rstrip())
    try:
        payload = json.loads(completed.stdout)
    except json.JSONDecodeError:
        print("STDOUT:\n" + completed.stdout)
        raise
    return completed.returncode, payload


def verify_archive(path: Path, expected_db_sha: str | None) -> list[str]:
    failures: list[str] = []
    with zipfile.ZipFile(path) as archive:
        names = set(archive.namelist())
        if "data/data/opencode/opencode.db" not in names:
            failures.append("zip is missing data/data/opencode/opencode.db")
        if "_backup_manifest.json" not in names:
            failures.append("zip is missing _backup_manifest.json")
        for name in names:
            if name.endswith("-wal") or name.endswith("-shm"):
                failures.append(f"zip contains inconsistent SQLite sidecar: {name}")
        manifest = json.loads(archive.read("_backup_manifest.json"))
        db_info = manifest.get("database")
        if not db_info:
            failures.append("manifest has no database info")
        else:
            if db_info.get("integrity_check") != "ok":
                failures.append("manifest database integrity is not ok")
            if expected_db_sha and db_info.get("sha256") != expected_db_sha:
                failures.append("manifest database sha256 mismatch")
        if archive.testzip() is not None:
            failures.append("zip CRC test failed")
    return failures


def main() -> int:
    if not PORTABLE.joinpath("data").is_dir():
        print("run t2_test_migrate.py first")
        return 2
    if OUT_DIR.exists():
        shutil.rmtree(OUT_DIR)
    if EXTRACT_DIR.exists():
        shutil.rmtree(EXTRACT_DIR)
    OUT_DIR.mkdir(parents=True)

    failures: list[str] = []

    # dry-run creates nothing
    dry_output = OUT_DIR / "dry-run.zip"
    code, dry = run(
        [
            "--portable-root",
            str(PORTABLE),
            "--output",
            str(dry_output),
            "--dry-run",
        ]
    )
    log(f"dry-run exit={code} status={dry.get('status')} estimate={dry.get('archive')}")
    if code != 0 or dry.get("status") != "dry-run":
        failures.append("dry-run failed")
    if dry_output.exists():
        failures.append("dry-run created a zip")

    # real backup with CRC verification
    first = OUT_DIR / "portable-20261213-000001.zip"
    code, result = run(
        [
            "--portable-root",
            str(PORTABLE),
            "--output",
            str(first),
            "--verify",
        ]
    )
    log(
        f"backup exit={code} status={result.get('status')} "
        f"size={result.get('archive', {}).get('size')} "
        f"sha256={result.get('archive', {}).get('sha256')}"
    )
    if code != 0 or result.get("status") != "ok":
        failures.append("backup did not succeed")
    if not first.exists():
        failures.append("backup zip missing")
    else:
        if result.get("archive", {}).get("size") != first.stat().st_size:
            failures.append("reported zip size mismatch")
        if result.get("archive", {}).get("sha256") != sha256_file(first):
            failures.append("reported zip sha256 mismatch")
        if not result.get("archive", {}).get("crc_verified"):
            failures.append("CRC verification was not reported")
        db_info = result.get("database") or {}
        failures.extend(verify_archive(first, db_info.get("sha256")))

        # extract the database copy and verify it independently
        EXTRACT_DIR.mkdir(parents=True)
        with zipfile.ZipFile(first) as archive:
            archive.extract("data/data/opencode/opencode.db", EXTRACT_DIR)
        extracted_db = EXTRACT_DIR / "data" / "data" / "opencode" / "opencode.db"
        connection = sqlite3.connect(
            "file:" + extracted_db.resolve().as_posix() + "?mode=ro", uri=True
        )
        try:
            counts = {
                "sessions": connection.execute("SELECT COUNT(*) FROM sessions").fetchone()[0],
                "messages": connection.execute("SELECT COUNT(*) FROM messages").fetchone()[0],
                "parts": connection.execute("SELECT COUNT(*) FROM parts").fetchone()[0],
                "integrity": connection.execute("PRAGMA integrity_check").fetchone()[0],
            }
        finally:
            connection.close()
        log(f"extracted db: {counts}")
        if counts != {"sessions": 4, "messages": 11, "parts": 13, "integrity": "ok"}:
            failures.append("extracted database verification failed")
        if db_info.get("sha256") != sha256_file(extracted_db):
            failures.append("extracted database hash does not match manifest")

    # --keep N: create two more archives, keep only the newest two
    time.sleep(1.1)
    second = OUT_DIR / "portable-20261213-000002.zip"
    code, _ = run(
        ["--portable-root", str(PORTABLE), "--output", str(second), "--verify"]
    )
    if code != 0:
        failures.append("second backup failed")
    time.sleep(1.1)
    third = OUT_DIR / "portable-20261213-000003.zip"
    code, keep_result = run(
        [
            "--portable-root",
            str(PORTABLE),
            "--output",
            str(third),
            "--verify",
            "--keep",
            "2",
        ]
    )
    log(
        f"keep exit={code} removed={keep_result.get('removed')} "
        f"remaining={[p.name for p in sorted(OUT_DIR.glob('portable-*.zip'))]}"
    )
    if code != 0:
        failures.append("third backup with --keep failed")
    if first.exists():
        failures.append("--keep 2 did not remove the oldest archive")
    if not second.exists() or not third.exists():
        failures.append("--keep 2 removed the wrong archives")

    if failures:
        print("\nFAIL")
        for failure in failures:
            print(" - " + failure)
        return 1
    print("\nPASS: backup_portable dry-run, zip verification, SQLite copy, --keep")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
