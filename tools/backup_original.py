#!/usr/bin/env python3
"""Create a consistent backup of the original OpenCode user data.

The original installation is strictly read-only: SQLite is opened with a
``mode=ro`` URI and copied through the SQLite backup API while a read
transaction is held.  Optional caches/repos are copied with shutil.

Default destination: ``<project>\\backup\\original-<UTC timestamp>`` where
``<project>`` is two levels above this script (the portable root in the
delivered layout).
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import shutil
import sqlite3
import sys
import time
from datetime import datetime, timezone
from pathlib import Path

TOOL_NAME = "backup_original"
TOOL_VERSION = "1.0.0"

SESSIONS_CANDIDATES = ("sessions", "session", "session_v2")
MESSAGES_CANDIDATES = ("messages", "message", "session_message")
PARTS_CANDIDATES = ("parts", "part", "session_part")
ATTACHMENT_DIRS = ("snapshot", "tool-output", "shell", "repos")
WORKTREE_DIR = "worktree"
ENGINE_EXTRA_DIRS = ATTACHMENT_DIRS + (WORKTREE_DIR,)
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
        candidate = base.with_name(f"{base.name}-{index:02d}")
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
            "mtime_ns": stat.st_mtime_ns,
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


def write_json(path: Path, payload: dict) -> None:
    path.write_text(json.dumps(payload, indent=2, ensure_ascii=False), encoding="utf-8")


def backup_sqlite(source: Path, destination: Path, tables: dict) -> dict:
    """Consistent copy using the SQLite backup API and a read transaction."""
    destination.parent.mkdir(parents=True, exist_ok=True)
    for suffix in ("", "-wal", "-shm"):
        stale = Path(str(destination) + suffix)
        if stale.exists():
            stale.unlink()

    started = time.perf_counter()
    source_connection = open_sqlite_ro(source)
    destination_connection = None
    try:
        source_connection.execute("BEGIN")
        counts_before = counts_for(source_connection, tables)
        destination_connection = sqlite3.connect(str(destination))
        source_connection.backup(destination_connection)
        counts_after = counts_for(source_connection, tables)
        if normalize_counts(counts_before) != normalize_counts(counts_after):
            raise BackupError("source database changed while it was being copied")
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

    duration = time.perf_counter() - started
    result = {
        "source": str(source),
        "backup": str(destination),
        "size": destination.stat().st_size,
        "sha256": sha256_file(destination),
        "integrity_check": integrity,
        "counts": counts_after,
        "duration_seconds": round(duration, 3),
    }
    if integrity != "ok":
        raise BackupError(f"integrity_check failed for {destination}: {integrity}")
    return result


def copy_tree(source: Path, destination: Path) -> dict:
    if destination.exists():
        shutil.rmtree(destination)
    shutil.copytree(source, destination, copy_function=shutil.copy2)
    return dir_stats(destination)


def hash_tree(root: Path) -> list[dict]:
    items: list[dict] = []
    for current, dirs, names in os.walk(root):
        dirs.sort()
        for name in sorted(names):
            path = Path(current) / name
            try:
                items.append(
                    {
                        "path": path.relative_to(root).as_posix(),
                        "size": path.stat().st_size,
                        "sha256": sha256_file(path),
                    }
                )
            except OSError as error:
                items.append(
                    {"path": path.relative_to(root).as_posix(), "error": str(error)}
                )
    return items


def default_source_home() -> Path:
    for variable in ("OPENCODE_BACKUP_SOURCE_HOME", "OPENCODE_MIGRATE_SOURCE_HOME",
                     "USERPROFILE", "HOME"):
        value = os.environ.get(variable)
        if value:
            return Path(value).expanduser()
    return Path.home()


def source_paths(home: Path) -> dict:
    engine = home / ".local" / "share" / "opencode"
    return {
        "home": home,
        "engine": engine,
        "db": engine / "opencode.db",
        "auth": engine / "auth.json",
        "config": home / ".config" / "opencode",
        "cache": home / ".cache" / "opencode",
    }


def ensure_output_outside_source(output: Path, source: dict) -> None:
    resolved = output.resolve()
    for guarded in (
        source["engine"].resolve(),
        source["config"].resolve(),
        source["cache"].resolve(),
    ):
        try:
            resolved.relative_to(guarded)
        except ValueError:
            continue
        raise BackupError(f"refusing to write inside original data: {resolved}")


def requested_engine_dirs(args) -> list[str]:
    if getattr(args, "with_repos", False):
        selected = list(ENGINE_EXTRA_DIRS)
    else:
        selected = []
        if getattr(args, "with_attachments", False):
            selected.extend(ATTACHMENT_DIRS)
        if getattr(args, "with_worktree", False):
            selected.append(WORKTREE_DIR)
    return list(dict.fromkeys(selected))


def copy_optional(
    source: dict, destination: Path, with_cache: bool, engine_dirs: list[str]
) -> dict:
    copied: dict = {}
    if with_cache and source["cache"].exists():
        log("copying cache ...")
        copied["cache"] = copy_tree(source["cache"], destination / "cache" / "opencode")
    if engine_dirs:
        for name in engine_dirs:
            extra = source["engine"] / name
            if extra.exists():
                log(f"copying engine data {name} ...")
                copied.setdefault("engine", {})[name] = copy_tree(
                    extra, destination / "engine" / name
                )
    return copied


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    default_output = Path(__file__).resolve().parent.parent / "backup" / (
        f"original-{timestamp_compact()}"
    )
    parser = argparse.ArgumentParser(
        description="Back up original OpenCode data (DB via SQLite backup API; source read-only)."
    )
    parser.add_argument(
        "--source-home",
        default=str(default_source_home()),
        help="home containing .local/share/opencode and .config/opencode",
    )
    parser.add_argument(
        "--output",
        default=str(default_output),
        help=f"backup directory (default: {default_output})",
    )
    parser.add_argument("--with-cache", action="store_true", help="also back up ~/.cache/opencode")
    parser.add_argument(
        "--with-attachments",
        action="store_true",
        help="also back up snapshot/tool-output/shell/repos (~113 MB); "
        "does not back up worktree",
    )
    parser.add_argument(
        "--with-worktree",
        action="store_true",
        help="also back up worktree (~19.5 GB; opt-in)",
    )
    parser.add_argument(
        "--with-repos",
        action="store_true",
        help="compatibility flag: back up all five engine dirs including worktree",
    )
    parser.add_argument("--dry-run", action="store_true", help="print the plan, write nothing")
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    home = Path(args.source_home).expanduser().resolve()
    source = source_paths(home)
    output = Path(args.output).expanduser().resolve()
    engine_dirs = requested_engine_dirs(args)

    summary = {
        "tool": TOOL_NAME,
        "tool_version": TOOL_VERSION,
        "started_utc": timestamp_iso(),
        "args": {
            "source_home": str(home),
            "output": str(output),
            "with_cache": args.with_cache,
            "with_attachments": args.with_attachments,
            "with_worktree": args.with_worktree,
            "with_repos": args.with_repos,
            "dry_run": args.dry_run,
        },
        "engine_dirs": engine_dirs,
        "status": "error",
    }
    started = time.perf_counter()

    try:
        if not source["db"].exists():
            raise BackupError(f"source database not found: {source['db']}")
        ensure_output_outside_source(output, source)

        connection = open_sqlite_ro(source["db"])
        try:
            tables = detect_count_tables(connection)
            counts = counts_for(connection, tables)
        finally:
            connection.close()

        if args.dry_run:
            summary.update(
                {
                    "status": "dry-run",
                    "dry_run": True,
                    "source": {
                        "home": str(home),
                        "engine": str(source["engine"]),
                        "db": {**file_stat(source["db"]),
                               "wal": file_stat(Path(str(source["db"]) + "-wal")),
                               "shm": file_stat(Path(str(source["db"]) + "-shm"))},
                        "auth": file_stat(source["auth"]),
                        "config": {**file_stat(source["config"]),
                                   **dir_stats(source["config"])} if source["config"].exists() else file_stat(source["config"]),
                        "cache": dir_stats(source["cache"]) if args.with_cache else None,
                        "counts": counts,
                    },
                    "destination": {"output": str(output)},
                    "plan": [
                        f"SQLite backup: {source['db']} -> {output / 'opencode.db'}",
                        f"copy auth: {source['auth']} -> {output / 'auth.json'}"
                        if source["auth"].exists() else "skip auth (not found)",
                        f"copy config: {source['config']} -> {output / 'config'}"
                        if source["config"].exists() else "skip config (not found)",
                    ]
                    + (["copy cache (--with-cache)"] if args.with_cache else [])
                    + (
                        ["copy engine dirs: " + ", ".join(engine_dirs)]
                        if engine_dirs
                        else []
                    )
                    + ["write manifest.json"],
                    "duration_seconds": round(time.perf_counter() - started, 3),
                }
            )
            print(json.dumps(summary, indent=2, ensure_ascii=False))
            return 0

        source_stats_before = {
            "db": file_stat(source["db"]),
            "wal": file_stat(Path(str(source["db"]) + "-wal")),
            "shm": file_stat(Path(str(source["db"]) + "-shm")),
            "auth": file_stat(source["auth"]),
        }

        output.mkdir(parents=True, exist_ok=False)
        log(f"backup directory: {output}")

        db_info = backup_sqlite(source["db"], output / "opencode.db", tables)
        copied: dict = {}
        if source["auth"].exists():
            shutil.copy2(source["auth"], output / "auth.json")
            copied["auth"] = {
                "size": (output / "auth.json").stat().st_size,
                "sha256": sha256_file(output / "auth.json"),
            }
        else:
            log(
                "source auth.json not found; this is normal when credentials live in "
                "opencode.db (credential table); skipping auth file"
            )
        if source["config"].exists():
            copied["config"] = copy_tree(source["config"], output / "config")
            copied["config"]["files_sha256"] = hash_tree(output / "config")
        else:
            log("WARNING: source config directory not found; skipping")
        copied.update(copy_optional(source, output, args.with_cache, engine_dirs))

        source_stats_after = {
            "db": file_stat(source["db"]),
            "wal": file_stat(Path(str(source["db"]) + "-wal")),
            "shm": file_stat(Path(str(source["db"]) + "-shm")),
            "auth": file_stat(source["auth"]),
        }
        source_unchanged = all(
            source_stats_before[key].get("size") == source_stats_after[key].get("size")
            and source_stats_before[key].get("mtime_ns")
            == source_stats_after[key].get("mtime_ns")
            for key in ("db", "wal", "shm")
        )

        manifest = {
            "tool": TOOL_NAME,
            "tool_version": TOOL_VERSION,
            "created_utc": timestamp_iso(),
            "source_home": str(home),
            "source_engine": str(source["engine"]),
            "db": db_info,
            "copied": copied,
            "source_stats_before": source_stats_before,
            "source_stats_after": source_stats_after,
        }
        write_json(output / "manifest.json", manifest)

        summary.update(
            {
                "status": "ok",
                "dry_run": False,
                "source": {
                    "home": str(home),
                    "engine": str(source["engine"]),
                    "db": source_stats_before["db"],
                    "auth": source_stats_before["auth"],
                    "config": file_stat(source["config"]),
                },
                "destination": {
                    "output": str(output),
                    "db": db_info,
                    "copied": copied,
                    "manifest": str(output / "manifest.json"),
                },
                "source_unchanged": source_unchanged,
                "source_stats_before": source_stats_before,
                "source_stats_after": source_stats_after,
                "duration_seconds": round(time.perf_counter() - started, 3),
            }
        )
        print(json.dumps(summary, indent=2, ensure_ascii=False))
        return 0
    except (BackupError, OSError, sqlite3.Error) as error:
        summary["status"] = "error"
        summary["error"] = f"{type(error).__name__}: {error}"
        summary["duration_seconds"] = round(time.perf_counter() - started, 3)
        log(f"ERROR: {summary['error']}")
        print(json.dumps(summary, indent=2, ensure_ascii=False))
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
