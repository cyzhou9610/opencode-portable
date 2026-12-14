#!/usr/bin/env python3
"""Back up an OpenCode-Portable ``data`` directory into a zip archive.

The portable SQLite database is copied through the SQLite backup API into a
temporary file first, so the zip never contains a database plus a mismatched
WAL file.  The rest of ``data`` is added as-is.  Files locked by a running
portable app are reported and skipped; close the portable app for a complete
backup.

Default archive: ``<portable-root>\\backup\\portable-<UTC timestamp>.zip``.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import shutil
import sqlite3
import sys
import tempfile
import time
import zipfile
from datetime import datetime, timezone
from pathlib import Path

TOOL_NAME = "backup_portable"
TOOL_VERSION = "1.0.0"

SESSIONS_CANDIDATES = ("sessions", "session", "session_v2")
MESSAGES_CANDIDATES = ("messages", "message", "session_message")
PARTS_CANDIDATES = ("parts", "part", "session_part")
CHUNK = 1024 * 1024


class BackupError(RuntimeError):
    pass


def log(message: str) -> None:
    print(f"[{TOOL_NAME}] {message}", file=sys.stderr, flush=True)


def utc_now() -> datetime:
    return datetime.now(timezone.utc)


def timestamp_compact() -> str:
    return utc_now().strftime("%Y%m%d-%H%M%S")


def timestamp_iso(moment: datetime | None = None) -> str:
    return (moment or utc_now()).isoformat(timespec="seconds")


def unique_path(base: Path) -> Path:
    if not base.exists():
        return base
    for index in range(2, 1000):
        candidate = base.with_name(f"{base.stem}-{index:02d}{base.suffix}")
        if not candidate.exists():
            return candidate
    raise BackupError(f"could not find a free path near {base}")


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(CHUNK), b""):
            digest.update(chunk)
    return digest.hexdigest()


def file_stat(path: Path) -> dict:
    try:
        stat = path.stat()
        return {
            "path": str(path),
            "exists": True,
            "size": stat.st_size,
            "mtime_utc": datetime.fromtimestamp(stat.st_mtime, timezone.utc).isoformat(
                timespec="seconds"
            ),
        }
    except FileNotFoundError:
        return {"path": str(path), "exists": False}


def dir_stats(path: Path) -> dict:
    files = 0
    total = 0
    for current, _dirs, names in os.walk(path):
        for name in names:
            try:
                total += (Path(current) / name).stat().st_size
                files += 1
            except OSError:
                continue
    return {"exists": path.exists(), "files": files, "bytes": total}


def sqlite_ro_uri(path: Path) -> str:
    return path.resolve().as_uri() + "?mode=ro&immutable=0"


def open_sqlite_ro(path: Path) -> sqlite3.Connection:
    connection = sqlite3.connect(sqlite_ro_uri(path), uri=True, timeout=60)
    connection.execute("PRAGMA query_only=ON")
    return connection


def detect_count_tables(connection: sqlite3.Connection) -> dict:
    rows = connection.execute(
        "SELECT name FROM sqlite_master WHERE type IN ('table', 'view')"
    ).fetchall()
    present = {row[0] for row in rows}
    chosen: dict[str, str | None] = {}
    for key, candidates in (
        ("sessions", SESSIONS_CANDIDATES),
        ("messages", MESSAGES_CANDIDATES),
        ("parts", PARTS_CANDIDATES),
    ):
        chosen[key] = next((name for name in candidates if name in present), None)
    if chosen["sessions"] is None or chosen["messages"] is None:
        raise BackupError(
            "could not detect session/message tables; actual tables: "
            + ", ".join(sorted(present))
        )
    return chosen


def count_rows(connection: sqlite3.Connection, table: str) -> int:
    quoted = table.replace('"', '""')
    return int(connection.execute(f'SELECT COUNT(*) FROM "{quoted}"').fetchone()[0])


def counts_for(connection: sqlite3.Connection, tables: dict) -> dict:
    return {
        "sessions_table": tables["sessions"],
        "sessions": count_rows(connection, tables["sessions"]),
        "messages_table": tables["messages"],
        "messages": count_rows(connection, tables["messages"]),
        "parts_table": tables.get("parts"),
        "parts": count_rows(connection, tables["parts"]) if tables.get("parts") else None,
    }


def normalize_counts(counts: dict) -> dict:
    return {key: counts[key] for key in ("sessions", "messages", "parts") if key in counts}


def backup_sqlite(source: Path, destination: Path, tables: dict | None) -> dict:
    destination.parent.mkdir(parents=True, exist_ok=True)
    started = time.perf_counter()
    source_connection = open_sqlite_ro(source)
    destination_connection = None
    counts = None
    counts_after = None
    try:
        source_connection.execute("BEGIN")
        if tables:
            counts = counts_for(source_connection, tables)
        destination_connection = sqlite3.connect(str(destination))
        source_connection.backup(destination_connection)
        if tables:
            counts_after = counts_for(source_connection, tables)
            if normalize_counts(counts) != normalize_counts(counts_after):
                raise BackupError("portable database changed while it was being copied")
        integrity = str(
            destination_connection.execute("PRAGMA integrity_check").fetchone()[0]
        )
    finally:
        try:
            source_connection.execute("ROLLBACK")
        except sqlite3.Error:
            pass
        source_connection.close()
        if destination_connection is not None:
            destination_connection.close()

    for suffix in ("-wal", "-shm"):
        stale = Path(str(destination) + suffix)
        if stale.exists():
            stale.unlink()

    result = {
        "source": str(source),
        "backup": str(destination),
        "size": destination.stat().st_size,
        "sha256": sha256_file(destination),
        "integrity_check": integrity,
        "counts": counts_after or counts,
        "duration_seconds": round(time.perf_counter() - started, 3),
    }
    if integrity != "ok":
        raise BackupError(f"integrity_check failed for the database copy: {integrity}")
    return result


def default_portable_root() -> Path:
    return Path(__file__).resolve().parent.parent


def walk_data(data: Path, db: Path, extra_skip: set[Path]) -> tuple[list[tuple[Path, str]], int]:
    """Return (files, total_bytes) for the data tree excluding live DB files."""
    skip = {
        db,
        Path(str(db) + "-wal"),
        Path(str(db) + "-shm"),
        *extra_skip,
    }
    files: list[tuple[Path, str]] = []
    total = 0
    for current, dirs, names in os.walk(data):
        dirs.sort()
        for name in sorted(names):
            path = Path(current) / name
            if path in skip:
                continue
            try:
                total += path.stat().st_size
            except OSError:
                continue
            files.append((path, path.relative_to(data.parent).as_posix()))
    return files, total


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Back up portable data to a zip (database copied via SQLite backup API)."
    )
    parser.add_argument(
        "--portable-root",
        default=str(default_portable_root()),
        help="portable installation root (default: two levels above this script)",
    )
    parser.add_argument(
        "--output",
        default=None,
        help="zip path (default: <portable-root>/backup/portable-<UTC timestamp>.zip)",
    )
    parser.add_argument(
        "--keep",
        type=int,
        default=None,
        metavar="N",
        help="after a successful backup, keep only the newest N portable-*.zip archives",
    )
    parser.add_argument("--dry-run", action="store_true", help="print the plan, write nothing")
    parser.add_argument(
        "--verify",
        action="store_true",
        help="read the finished zip back and run CRC verification (slower)",
    )
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    root = Path(args.portable_root).expanduser().resolve()
    data = root / "data"
    db = data / "data" / "opencode" / "opencode.db"
    if args.output:
        output = Path(args.output).expanduser().resolve()
    else:
        output = unique_path(root / "backup" / f"portable-{timestamp_compact()}.zip")
    backup_dir = output.parent

    summary = {
        "tool": TOOL_NAME,
        "tool_version": TOOL_VERSION,
        "started_utc": timestamp_iso(),
        "args": {
            "portable_root": str(root),
            "output": str(output),
            "keep": args.keep,
            "dry_run": args.dry_run,
            "verify": args.verify,
        },
        "status": "error",
    }
    started = time.perf_counter()
    partial_zip: Path | None = None

    try:
        if not data.is_dir():
            raise BackupError(f"portable data directory not found: {data}")
        if args.keep is not None and args.keep < 1:
            raise BackupError("--keep must be at least 1")
        if args.output and output.exists():
            raise BackupError(f"output already exists: {output}")

        db_tables = None
        db_counts = None
        if db.exists():
            connection = open_sqlite_ro(db)
            try:
                db_tables = detect_count_tables(connection)
                db_counts = counts_for(connection, db_tables)
            except BackupError as error:
                log(f"WARNING: {error}")
                db_tables = None
            finally:
                connection.close()

        if args.dry_run:
            files, total = walk_data(data, db, set())
            summary.update(
                {
                    "status": "dry-run",
                    "dry_run": True,
                    "data_dir": str(data),
                    "database": {**file_stat(db), "counts": db_counts},
                    "archive": {
                        "path": str(output),
                        "files": len(files) + (1 if db.exists() else 0) + 1,
                        "bytes_estimate": total + (db.stat().st_size if db.exists() else 0),
                    },
                    "keep": args.keep,
                    "duration_seconds": round(time.perf_counter() - started, 3),
                }
            )
            print(json.dumps(summary, indent=2, ensure_ascii=False))
            return 0

        backup_dir.mkdir(parents=True, exist_ok=True)
        temporary_dir = Path(
            tempfile.mkdtemp(prefix=".portable-backup-tmp-", dir=str(backup_dir))
        )
        partial_zip = output.with_name(output.name + ".partial")
        if partial_zip.exists():
            partial_zip.unlink()

        db_info = None
        skipped: list[dict] = []
        added = 0
        added_bytes = 0
        try:
            if db.exists():
                log("copying portable database via SQLite backup API ...")
                db_info = backup_sqlite(db, temporary_dir / "opencode.db", db_tables)
            else:
                log("WARNING: portable database not found; archive will not contain opencode.db")

            files, _total = walk_data(data, db, {output, partial_zip})
            manifest = {
                "tool": TOOL_NAME,
                "tool_version": TOOL_VERSION,
                "created_utc": timestamp_iso(),
                "portable_root": str(root),
                "data_dir": str(data),
                "database": db_info,
                "database_absent": not db.exists(),
            }
            manifest_path = temporary_dir / "_backup_manifest.json"
            manifest_path.write_text(
                json.dumps(manifest, indent=2, ensure_ascii=False), encoding="utf-8"
            )

            log(f"writing {output.name} ({len(files)} data files) ...")
            with zipfile.ZipFile(
                partial_zip, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6
            ) as archive:
                if db_info is not None:
                    archive.write(
                        temporary_dir / "opencode.db",
                        "data/data/opencode/opencode.db",
                    )
                    added += 1
                    added_bytes += (temporary_dir / "opencode.db").stat().st_size
                archive.write(manifest_path, "_backup_manifest.json")
                added += 1
                added_bytes += manifest_path.stat().st_size
                for path, arcname in files:
                    try:
                        archive.write(path, arcname)
                        added += 1
                        added_bytes += path.stat().st_size
                    except OSError as error:
                        skipped.append({"path": str(path), "error": str(error)})
                        log(f"WARNING: skipped locked/unreadable file {path}: {error}")

            os.replace(partial_zip, output)
        finally:
            shutil.rmtree(temporary_dir, ignore_errors=True)

        size = output.stat().st_size
        digest = sha256_file(output)
        with zipfile.ZipFile(output, "r") as archive:
            entries = archive.namelist()
            bad_entry = None
            if args.verify:
                log("verifying archive CRC ...")
                bad_entry = archive.testzip()
        if bad_entry is not None:
            raise BackupError(f"zip CRC verification failed at {bad_entry}")

        removed: list[str] = []
        if args.keep is not None:
            archives = sorted(
                backup_dir.glob("portable-*.zip"),
                key=lambda item: (item.stat().st_mtime_ns, item.name),
                reverse=True,
            )
            for old in archives[args.keep:]:
                if old.resolve() == output.resolve():
                    continue
                old.unlink()
                removed.append(str(old))

        summary.update(
            {
                "status": "ok-with-skips" if skipped else "ok",
                "dry_run": False,
                "data_dir": str(data),
                "archive": {
                    "path": str(output),
                    "size": size,
                    "sha256": digest,
                    "entries": len(entries),
                    "files_added": added,
                    "bytes_added": added_bytes,
                    "crc_verified": bool(args.verify),
                },
                "database": db_info,
                "skipped": skipped,
                "keep": args.keep,
                "removed": removed,
                "duration_seconds": round(time.perf_counter() - started, 3),
            }
        )
        if skipped:
            log(
                f"WARNING: {len(skipped)} file(s) were skipped; "
                "close the portable app and retry for a complete backup"
            )
        print(json.dumps(summary, indent=2, ensure_ascii=False))
        return 0
    except (BackupError, OSError, sqlite3.Error, zipfile.BadZipFile) as error:
        if partial_zip is not None and partial_zip.exists():
            try:
                partial_zip.unlink()
            except OSError:
                pass
        summary["status"] = "error"
        summary["error"] = f"{type(error).__name__}: {error}"
        summary["duration_seconds"] = round(time.perf_counter() - started, 3)
        log(f"ERROR: {summary['error']}")
        print(json.dumps(summary, indent=2, ensure_ascii=False))
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
