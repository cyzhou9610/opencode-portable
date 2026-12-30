#!/usr/bin/env python3
"""Migrate the original OpenCode data into an OpenCode-Portable installation.

The original installation is treated as strictly read-only:

* SQLite is opened through a ``file:...?mode=ro&immutable=0`` URI.
* A single read transaction is held while the SQLite backup API copies the
  database, so the copy is a consistent snapshot even while OpenCode is running
  and writing its WAL.
* Nothing is ever created, modified or deleted below the source directories.

Data written by this tool is limited to ``--portable-root`` (and its ``backup``
sub-directory).  See docs/MIGRATION.md for the path mapping and limitations.

Browse MCP stable pairing files (``~/.local/share/browse/browsers.json``,
``browser-tokens.json``, ``relay-token``) are copied to
``<root>\\data\\data\\browse``; ``~/.config/browse/settings.json``,
``~/.local/state/browse`` and runtime files (lock/relays) are never copied.
"""

from __future__ import annotations

import argparse
import fnmatch
import hashlib
import json
import os
import shutil
import sqlite3
import sys
import time
from datetime import datetime, timezone
from pathlib import Path

TOOL_NAME = "migrate"
TOOL_VERSION = "1.1.0"

SESSIONS_CANDIDATES = ("sessions", "session", "session_v2")
MESSAGES_CANDIDATES = ("messages", "message", "session_message")
PARTS_CANDIDATES = ("parts", "part", "session_part")

# Engine data. --with-attachments copies the small history-support dirs;
# --with-worktree is opt-in because it can be ~19.5 GB on this machine.
ATTACHMENT_DIRS = ("snapshot", "tool-output", "shell", "repos")
WORKTREE_DIR = "worktree"
ENGINE_EXTRA_DIRS = ATTACHMENT_DIRS + (WORKTREE_DIR,)

# Service registration/credential files must never travel into the portable
# config: the portable launcher generates its own service.json with a free port.
CONFIG_EXCLUDED_EXACT = ("service.json",)
CONFIG_EXCLUDED_PATTERNS = ("service-*.json",)

# Stable browse MCP pairing files in ~/.local/share/browse. Runtime entries
# (browser-tokens.lock, relays/) and ~/.config/browse/settings.json /
# ~/.local/state/browse are intentionally never migrated.
BROWSE_STABLE_FILES = ("browsers.json", "browser-tokens.json", "relay-token")

CHUNK = 1024 * 1024


class MigrationError(RuntimeError):
    """A controlled, reportable migration failure."""


# ---------------------------------------------------------------------------
# small helpers
# ---------------------------------------------------------------------------


def log(message: str) -> None:
    print(f"[{TOOL_NAME}] {message}", file=sys.stderr, flush=True)


def utc_now() -> datetime:
    return datetime.now(timezone.utc)


def timestamp_compact() -> str:
    return utc_now().strftime("%Y%m%d-%H%M%S")


def timestamp_iso(moment: datetime | None = None) -> str:
    return (moment or utc_now()).isoformat(timespec="seconds")


def unique_path(base: Path) -> Path:
    """Return ``base`` or ``base-02``, ``base-03`` ... if it already exists."""
    if not base.exists():
        return base
    for index in range(2, 1000):
        candidate = base.with_name(f"{base.name}-{index:02d}")
        if not candidate.exists():
            return candidate
    raise MigrationError(f"could not find a free path near {base}")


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
    try:
        for root, _dirs, names in os.walk(path):
            for name in names:
                try:
                    total += (Path(root) / name).stat().st_size
                    files += 1
                except OSError:
                    continue
    except OSError as error:
        return {"exists": path.exists(), "files": files, "bytes": total, "error": str(error)}
    return {"exists": path.exists(), "files": files, "bytes": total}


def sqlite_ro_uri(path: Path) -> str:
    # mode=ro guarantees no writes; immutable=0 keeps WAL reads enabled.
    return path.resolve().as_uri() + "?mode=ro&immutable=0"


def open_sqlite_ro(path: Path) -> sqlite3.Connection:
    connection = sqlite3.connect(sqlite_ro_uri(path), uri=True, timeout=60)
    connection.execute("PRAGMA query_only=ON")
    return connection


def table_names(connection: sqlite3.Connection) -> list[str]:
    rows = connection.execute(
        "SELECT name FROM sqlite_master WHERE type IN ('table', 'view') ORDER BY name"
    ).fetchall()
    return [row[0] for row in rows]


def detect_count_tables(connection: sqlite3.Connection) -> dict:
    """Pick the session/message/part tables used by this schema version."""
    present = set(table_names(connection))
    chosen: dict[str, str | None] = {}
    for key, candidates in (
        ("sessions", SESSIONS_CANDIDATES),
        ("messages", MESSAGES_CANDIDATES),
        ("parts", PARTS_CANDIDATES),
    ):
        chosen[key] = next((name for name in candidates if name in present), None)
    if chosen["sessions"] is None or chosen["messages"] is None:
        raise MigrationError(
            "could not detect session/message tables; actual tables: "
            + ", ".join(sorted(present))
        )
    return chosen


def count_rows(connection: sqlite3.Connection, table: str) -> int:
    # Table names only come from the fixed candidate lists above.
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
    """Drop table-name metadata so two count snapshots can be compared."""
    return {
        key: counts[key]
        for key in ("sessions", "messages", "parts")
        if key in counts
    }


def write_json(path: Path, payload: dict) -> None:
    path.write_text(json.dumps(payload, indent=2, ensure_ascii=False), encoding="utf-8")


# ---------------------------------------------------------------------------
# SQLite backup
# ---------------------------------------------------------------------------


def backup_sqlite(
    source: Path,
    destination: Path,
    tables: dict | None = None,
    *,
    verify_integrity: bool = True,
) -> dict:
    """Copy ``source`` to ``destination`` using the SQLite backup API.

    A read transaction is opened on the source connection *before* the copy and
    kept open until the copy finishes.  SQLite then uses that snapshot for the
    backup, which avoids count drift on a live database.
    """
    destination.parent.mkdir(parents=True, exist_ok=True)
    for suffix in ("", "-wal", "-shm"):
        stale = Path(str(destination) + suffix)
        if stale.exists():
            stale.unlink()

    started = time.perf_counter()
    source_connection = open_sqlite_ro(source)
    destination_connection = None
    counts_before = None
    counts_after = None
    try:
        source_connection.execute("BEGIN")
        if tables:
            counts_before = counts_for(source_connection, tables)
        destination_connection = sqlite3.connect(str(destination))
        source_connection.backup(destination_connection)
        if tables:
            counts_after = counts_for(source_connection, tables)
            if normalize_counts(counts_before) != normalize_counts(counts_after):
                raise MigrationError(
                    "source database changed while it was being copied; retry when idle"
                )
        integrity = "not-checked"
        if verify_integrity:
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

    # The destination was created with the default rollback journal; a leftover
    # -wal file would be stale and must not travel with the copy.
    for suffix in ("-wal", "-shm"):
        stale = Path(str(destination) + suffix)
        if stale.exists():
            stale.unlink()

    duration = time.perf_counter() - started
    size = destination.stat().st_size
    digest = sha256_file(destination)
    if verify_integrity and integrity != "ok":
        raise MigrationError(f"integrity_check failed for {destination}: {integrity}")
    return {
        "source": str(source),
        "backup": str(destination),
        "size": size,
        "sha256": digest,
        "integrity_check": integrity,
        "counts": counts_after or counts_before,
        "duration_seconds": round(duration, 3),
    }


# ---------------------------------------------------------------------------
# copy helpers (target side only)
# ---------------------------------------------------------------------------


def is_excluded_config_name(name: str) -> bool:
    """True for service registration/credential files (case-insensitive)."""
    lowered = name.lower()
    if lowered in CONFIG_EXCLUDED_EXACT:
        return True
    return any(
        fnmatch.fnmatchcase(lowered, pattern) for pattern in CONFIG_EXCLUDED_PATTERNS
    )


def config_excluded_files(root: Path) -> list[str]:
    excluded: list[str] = []
    if not root.exists():
        return excluded
    for current, dirs, names in os.walk(root):
        dirs.sort()
        for name in sorted(names):
            if is_excluded_config_name(name):
                excluded.append((Path(current) / name).relative_to(root).as_posix())
    return excluded


def copy_tree_atomic(source: Path, destination: Path, ignore=None) -> dict:
    """Copy a directory to a temporary sibling, then rename it into place."""
    destination.parent.mkdir(parents=True, exist_ok=True)
    temporary = unique_path(
        destination.parent / f".{destination.name}.migrate-tmp-{os.getpid()}"
    )
    shutil.copytree(source, temporary, copy_function=shutil.copy2, ignore=ignore)
    if destination.exists():
        shutil.rmtree(destination)
    os.replace(temporary, destination)
    return dir_stats(destination)


def copy_config_atomic(source: Path, destination: Path) -> dict:
    """Copy config but never copy service.json / service-*.json."""
    return copy_tree_atomic(
        source,
        destination,
        ignore=shutil.ignore_patterns(
            *CONFIG_EXCLUDED_EXACT, *CONFIG_EXCLUDED_PATTERNS
        ),
    )


def copy_file_atomic(source: Path, destination: Path) -> dict:
    destination.parent.mkdir(parents=True, exist_ok=True)
    temporary = unique_path(
        destination.parent / f".{destination.name}.migrate-tmp-{os.getpid()}"
    )
    shutil.copy2(source, temporary)
    if destination.exists():
        destination.unlink()
    os.replace(temporary, destination)
    return {"size": destination.stat().st_size, "sha256": sha256_file(destination)}


def hash_tree(root: Path, skip_name=None) -> list[dict]:
    items: list[dict] = []
    for current, dirs, names in os.walk(root):
        dirs.sort()
        for name in sorted(names):
            if skip_name is not None and skip_name(name):
                continue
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


def hash_config_tree(root: Path) -> list[dict]:
    return hash_tree(root, skip_name=is_excluded_config_name)


def count_files_under(path: Path) -> int:
    if path.is_file():
        return 1
    if not path.is_dir():
        return 0
    total = 0
    for _current, _dirs, names in os.walk(path):
        total += len(names)
    return total


def extension_counts(config_root: Path | None) -> dict:
    """Plugin/extension counts copied from the OpenCode config directory."""
    if config_root is None or not config_root.exists():
        return {
            "plugins": 0,
            "plugins_override": 0,
            "skills": 0,
            "agents": 0,
            "cli_json": 0,
        }
    return {
        "plugins": count_files_under(config_root / "plugins"),
        "plugins_override": count_files_under(config_root / "plugins-override"),
        "skills": count_files_under(config_root / "skills"),
        "agents": count_files_under(config_root / "agents"),
        "cli_json": 1 if (config_root / "cli.json").is_file() else 0,
    }


def browse_source_files(source: dict) -> list[dict]:
    """Inventory of the stable browse pairing files that will be migrated."""
    browse = source["browse"]
    items = []
    for name in BROWSE_STABLE_FILES:
        path = browse / name
        if not path.is_file():
            continue
        stat = path.stat()
        items.append(
            {
                "name": name,
                "path": str(path),
                "size": stat.st_size,
                "sha256": sha256_file(path),
            }
        )
    return items


def browse_other_entries(source: dict) -> list[str]:
    """Runtime/non-stable entries present in the source browse dir (not copied)."""
    browse = source["browse"]
    if not browse.is_dir():
        return []
    return sorted(
        path.name for path in browse.iterdir() if path.name not in BROWSE_STABLE_FILES
    )


def migrate_browse(source: dict, target: dict) -> dict:
    """Copy only stable browse pairing files into <root>\\data\\data\\browse."""
    files = []
    for name in BROWSE_STABLE_FILES:
        src = source["browse"] / name
        if not src.is_file():
            continue
        dest = target["browse"] / name
        info = copy_file_atomic(src, dest)
        if info["sha256"] != sha256_file(src):
            raise MigrationError(f"browse file hash mismatch after copy: {dest}")
        files.append(
            {
                "name": name,
                "source": str(src),
                "destination": str(dest),
                "size": info["size"],
                "sha256": info["sha256"],
            }
        )
    skipped_entries = browse_other_entries(source)
    if not files:
        log("source browse pairing files not found; skipping browse migration")
        return {
            "status": "skipped",
            "source": str(source["browse"]),
            "target": str(target["browse"]),
            "files": [],
            "migrated_names": [],
            "skipped_entries": skipped_entries,
        }
    log("copied browse pairing files: " + ", ".join(item["name"] for item in files))
    return {
        "status": "migrated",
        "source": str(source["browse"]),
        "target": str(target["browse"]),
        "files": files,
        "migrated_names": [item["name"] for item in files],
        "skipped_entries": skipped_entries,
    }


# ---------------------------------------------------------------------------
# argument / path plumbing
# ---------------------------------------------------------------------------


def default_portable_root() -> Path:
    # tools/migrate.py -> <portable-root> in the delivered layout.
    return Path(__file__).resolve().parent.parent


def default_source_home() -> Path:
    for variable in ("OPENCODE_MIGRATE_SOURCE_HOME", "USERPROFILE", "HOME"):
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
        "browse": home / ".local" / "share" / "browse",
    }


def target_paths(root: Path) -> dict:
    data = root / "data"
    engine = data / "data" / "opencode"
    return {
        "root": root,
        "data": data,
        "engine": engine,
        "db": engine / "opencode.db",
        "auth": engine / "auth.json",
        "config": data / "config" / "opencode",
        "cache": data / "cache" / "opencode",
        "browse": data / "data" / "browse",
        "backup": root / "backup",
    }


def ensure_outside_source(path: Path, source: dict) -> None:
    resolved = path.resolve()
    protected = [
        source["engine"].resolve(),
        source["config"].resolve(),
        source["cache"].resolve(),
        source["browse"].resolve(),
    ]
    for guarded in protected:
        try:
            resolved.relative_to(guarded)
        except ValueError:
            continue
        raise MigrationError(
            f"refusing to write inside the original OpenCode data directory: {resolved}"
        )


def requested_engine_dirs(args) -> list[str]:
    """Directories requested by --with-attachments / --with-worktree / --with-repos."""
    if getattr(args, "with_repos", False):
        selected = list(ENGINE_EXTRA_DIRS)
    else:
        selected = []
        if getattr(args, "with_attachments", False):
            selected.extend(ATTACHMENT_DIRS)
        if getattr(args, "with_worktree", False):
            selected.append(WORKTREE_DIR)
    # Deduplicate while preserving order.
    return list(dict.fromkeys(selected))


def find_target_conflicts(
    target: dict, with_cache: bool, engine_dirs: list[str]
) -> list[str]:
    conflicts: list[str] = []
    for key in ("db", "auth"):
        if target[key].exists():
            conflicts.append(str(target[key]))
    for suffix in ("-wal", "-shm"):
        path = Path(str(target["db"]) + suffix)
        if path.exists():
            conflicts.append(str(path))
    config_path = target["config"]
    if config_path.exists() and any(config_path.iterdir()):
        conflicts.append(str(config_path))
    browse_path = target["browse"]
    if browse_path.exists() and (browse_path.is_file() or any(browse_path.iterdir())):
        conflicts.append(str(browse_path))
    if with_cache and target["cache"].exists() and any(target["cache"].iterdir()):
        conflicts.append(str(target["cache"]))
    if engine_dirs:
        for name in engine_dirs:
            path = target["engine"] / name
            if path.exists() and any(path.iterdir()):
                conflicts.append(str(path))
    return conflicts


# ---------------------------------------------------------------------------
# backup of original data / pre-migration target
# ---------------------------------------------------------------------------


def backup_source_data(
    source: dict,
    target: dict,
    tables: dict,
    with_cache: bool,
    engine_dirs: list[str],
) -> dict:
    destination = unique_path(target["backup"] / f"original-{timestamp_compact()}")
    destination.mkdir(parents=True)
    log(f"backing up original data to {destination}")

    db_info = backup_sqlite(source["db"], destination / "opencode.db", tables)

    copied = {}
    if source["auth"].exists():
        copied["auth"] = copy_file_atomic(source["auth"], destination / "auth.json")
    if source["config"].exists():
        copy_config_atomic(source["config"], destination / "config")
        copied["config"] = hash_config_tree(destination / "config")
        copied["config_excluded"] = config_excluded_files(source["config"])
    if with_cache and source["cache"].exists():
        copy_tree_atomic(source["cache"], destination / "cache" / "opencode")
        copied["cache"] = dir_stats(destination / "cache" / "opencode")
    browse_files = browse_source_files(source)
    if browse_files:
        browse_backup = destination / "browse"
        browse_backup.mkdir(parents=True, exist_ok=True)
        copied["browse"] = []
        for item in browse_files:
            info = copy_file_atomic(Path(item["path"]), browse_backup / item["name"])
            copied["browse"].append({"name": item["name"], **info})
    if engine_dirs:
        for name in engine_dirs:
            extra = source["engine"] / name
            if extra.exists():
                log(f"backing up engine data {name} ...")
                copy_tree_atomic(extra, destination / "engine" / name)
                copied.setdefault("engine_extras", {})[name] = dir_stats(
                    destination / "engine" / name
                )

    manifest = {
        "tool": TOOL_NAME,
        "tool_version": TOOL_VERSION,
        "created_utc": timestamp_iso(),
        "source_home": str(source["home"]),
        "source_engine": str(source["engine"]),
        "db": db_info,
        "copied": copied,
    }
    write_json(destination / "manifest.json", manifest)
    return {"path": str(destination), "manifest": str(destination / "manifest.json"), "db": db_info}


def backup_existing_target(
    target: dict, with_cache: bool, engine_dirs: list[str]
) -> dict:
    destination = unique_path(target["backup"] / f"portable-pre-migrate-{timestamp_compact()}")
    destination.mkdir(parents=True)
    log(f"backing up existing portable data to {destination}")

    backup = {}
    if target["db"].exists():
        # Do not require a clean integrity check here: the point is to preserve
        # whatever is currently there before it is replaced.
        backup["db"] = backup_sqlite(
            target["db"], destination / "opencode.db", None, verify_integrity=False
        )
    if target["auth"].exists():
        shutil.copy2(target["auth"], destination / "auth.json")
        backup["auth"] = True
    if target["config"].exists():
        copy_tree_atomic(target["config"], destination / "config")
        backup["config"] = True
    if with_cache and target["cache"].exists():
        copy_tree_atomic(target["cache"], destination / "cache" / "opencode")
        backup["cache"] = True
    if target["browse"].exists():
        if target["browse"].is_dir():
            copy_tree_atomic(target["browse"], destination / "browse")
            backup["browse"] = dir_stats(destination / "browse")
        else:
            shutil.copy2(target["browse"], destination / "browse")
            backup["browse"] = True
    if engine_dirs:
        for name in engine_dirs:
            extra = target["engine"] / name
            if extra.exists():
                copy_tree_atomic(extra, destination / "engine" / name)
                backup.setdefault("engine_extras", {})[name] = True

    write_json(
        destination / "manifest.json",
        {
            "tool": TOOL_NAME,
            "tool_version": TOOL_VERSION,
            "created_utc": timestamp_iso(),
            "reason": "target existed and --force was used",
            "portable_root": str(target["root"]),
            "backup": backup,
        },
    )
    return {"path": str(destination), "content": backup}


def clear_target_conflicts(
    target: dict, with_cache: bool, engine_dirs: list[str]
) -> None:
    for path in (target["db"], Path(str(target["db"]) + "-wal"), Path(str(target["db"]) + "-shm")):
        if path.exists():
            path.unlink()
    if target["auth"].exists():
        target["auth"].unlink()
    if target["config"].exists():
        shutil.rmtree(target["config"])
    if target["browse"].exists():
        if target["browse"].is_dir():
            shutil.rmtree(target["browse"])
        else:
            target["browse"].unlink()
    if with_cache and target["cache"].exists():
        shutil.rmtree(target["cache"])
    if engine_dirs:
        for name in engine_dirs:
            extra = target["engine"] / name
            if extra.exists():
                shutil.rmtree(extra)


# ---------------------------------------------------------------------------
# dry run / main flow
# ---------------------------------------------------------------------------


def build_plan(
    args,
    source: dict,
    target: dict,
    tables: dict | None,
    conflicts: list[str],
    engine_dirs: list[str],
) -> list[str]:
    plan = []
    if source["auth"].exists():
        plan.append(f"copy auth: {source['auth']} -> {target['auth']}")
    else:
        plan.append("skip auth: source auth.json not found")
    if source["config"].exists():
        plan.append(f"copy config: {source['config']} -> {target['config']}")
        plan.append(
            "exclude service registration files from config: service.json, service-*.json"
        )
    else:
        plan.append("skip config: source config directory not found")
    browse_files = browse_source_files(source)
    if browse_files:
        plan.append(
            "copy browse pairing files: "
            + ", ".join(item["name"] for item in browse_files)
            + f" -> {target['browse']}"
        )
    else:
        plan.append("skip browse pairing files: source browse files not found")
    if not args.skip_backup:
        plan.insert(0, f"backup original data -> {target['backup']}\\original-<UTC timestamp>")
    if conflicts:
        plan.append("backup existing portable data -> backup\\portable-pre-migrate-<UTC timestamp>")
        plan.append("replace conflicting portable files (--force)")
    plan.append(
        f"copy database via SQLite backup API: {source['db']} -> {target['db']}"
    )
    if args.with_cache:
        plan.append(f"copy cache: {source['cache']} -> {target['cache']} (optional)")
    if engine_dirs:
        for name in engine_dirs:
            if (source["engine"] / name).exists():
                plan.append(
                    f"copy engine data: {source['engine'] / name} -> "
                    f"{target['engine'] / name} (optional)"
                )
    plan.append("verify session/message/part counts and PRAGMA integrity_check")
    return plan


def dry_run(args, source: dict, target: dict, summary: dict) -> dict:
    if not source["db"].exists():
        raise MigrationError(f"source database not found: {source['db']}")
    ensure_outside_source(target["root"], source)

    connection = open_sqlite_ro(source["db"])
    try:
        tables = detect_count_tables(connection)
        counts = counts_for(connection, tables)
    finally:
        connection.close()

    engine_dirs = requested_engine_dirs(args)
    conflicts = find_target_conflicts(target, args.with_cache, engine_dirs)
    if conflicts and not args.force:
        raise MigrationError(
            "destination already contains data (use --force to replace after a backup): "
            + ", ".join(conflicts)
        )

    browse_files = browse_source_files(source)
    inventory = {
        "db": {**file_stat(source["db"]), "sha256": None,
               "note": "dry-run: database is hashed from the backup copy during a real run"},
        "auth": {**file_stat(source["auth"]),
                 "sha256": sha256_file(source["auth"]) if source["auth"].exists() else None},
        "config": hash_config_tree(source["config"]) if source["config"].exists() else [],
        "browse": {
            "exists": source["browse"].is_dir(),
            "stable_files": browse_files,
            "other_entries": browse_other_entries(source),
        },
    }
    if source["db"].exists():
        inventory["db"].update(
            {
                "wal": file_stat(Path(str(source["db"]) + "-wal")),
                "shm": file_stat(Path(str(source["db"]) + "-shm")),
            }
        )

    summary.update(
        {
            "status": "dry-run",
            "dry_run": True,
            "source": {
                "home": str(source["home"]),
                "engine": str(source["engine"]),
                "db": {**file_stat(source["db"]), "wal": file_stat(Path(str(source["db"]) + "-wal"))},
                "auth": file_stat(source["auth"]),
                "config": file_stat(source["config"]),
                "counts": counts,
            },
            "destination": {
                "portable_root": str(target["root"]),
                "db": str(target["db"]),
                "auth": str(target["auth"]),
                "config": str(target["config"]),
                "browse": str(target["browse"]),
            },
            "extensions": {
                "source": extension_counts(source["config"]),
                "destination": None,
            },
            "browse": {
                "status": "planned" if browse_files else "skipped",
                "source": str(source["browse"]),
                "target": str(target["browse"]),
                "files": browse_files,
                "migrated_names": [item["name"] for item in browse_files],
                "skipped_entries": browse_other_entries(source),
            },
            "source_inventory": inventory,
            "config_excluded": config_excluded_files(source["config"])
            if source["config"].exists()
            else [],
            "target_conflicts": conflicts,
            "plan": build_plan(args, source, target, tables, conflicts, engine_dirs),
            "backup_path": None,
            "duration_seconds": None,
        }
    )
    return summary


def run_migration(args, source: dict, target: dict, summary: dict) -> dict:
    started = time.perf_counter()
    if not source["db"].exists():
        raise MigrationError(f"source database not found: {source['db']}")
    ensure_outside_source(target["root"], source)

    # Probe the schema and take a first, cheap count snapshot.
    connection = open_sqlite_ro(source["db"])
    try:
        tables = detect_count_tables(connection)
        initial_counts = counts_for(connection, tables)
        log(f"detected tables: {tables}")
        log(
            "source counts: "
            f"sessions={initial_counts['sessions']} "
            f"messages={initial_counts['messages']} "
            f"parts={initial_counts['parts']}"
        )
    finally:
        connection.close()

    engine_dirs = requested_engine_dirs(args)
    conflicts = find_target_conflicts(target, args.with_cache, engine_dirs)
    if conflicts and not args.force:
        raise MigrationError(
            "destination already contains data (use --force to replace after a backup): "
            + ", ".join(conflicts)
        )

    config_inventory = (
        hash_config_tree(source["config"]) if source["config"].exists() else []
    )
    config_excluded = (
        config_excluded_files(source["config"]) if source["config"].exists() else []
    )
    source_browse_before = browse_source_files(source)
    extensions_source = extension_counts(source["config"])
    log(
        "source extensions: "
        + ", ".join(f"{key}={value}" for key, value in extensions_source.items())
    )
    source_stats_before = {
        "db": file_stat(source["db"]),
        "wal": file_stat(Path(str(source["db"]) + "-wal")),
        "shm": file_stat(Path(str(source["db"]) + "-shm")),
        "auth": file_stat(source["auth"]),
        "config_files": {item["path"]: item for item in config_inventory},
        "browse_files": {item["name"]: item["sha256"] for item in source_browse_before},
    }
    inventory = {
        "db": {**source_stats_before["db"], "wal": source_stats_before["wal"],
               "shm": source_stats_before["shm"], "sha256": None},
        "auth": {**source_stats_before["auth"],
                 "sha256": sha256_file(source["auth"]) if source["auth"].exists() else None},
        "config": config_inventory,
        "browse": {
            "exists": source["browse"].is_dir(),
            "stable_files": source_browse_before,
            "other_entries": browse_other_entries(source),
        },
    }

    # 1. Back up the original data first (unless explicitly skipped), before any
    #    target file is touched.
    target["backup"].mkdir(parents=True, exist_ok=True)
    original_backup = None
    if not args.skip_backup:
        original_backup = backup_source_data(
            source, target, tables, args.with_cache, engine_dirs
        )
    else:
        log("WARNING: --skip-backup used; no copy of the original data is created")

    # 2. Target directory and conflict handling.
    target["config"].parent.mkdir(parents=True, exist_ok=True)
    target["engine"].mkdir(parents=True, exist_ok=True)
    pre_migration_backup = None
    if conflicts:
        pre_migration_backup = backup_existing_target(
            target, args.with_cache, engine_dirs
        )
        clear_target_conflicts(target, args.with_cache, engine_dirs)
        log("existing portable files were backed up and cleared")

    # 3. Consistent SQLite copy, verified before it replaces the target.
    temporary_db = unique_path(
        target["engine"] / f".opencode.db.migrate-{timestamp_compact()}-{os.getpid()}.tmp"
    )
    db_info = backup_sqlite(source["db"], temporary_db, tables)
    source_counts = db_info["counts"]
    inventory["db"]["sha256"] = db_info["sha256"]

    temporary_target = sqlite3.connect(sqlite_ro_uri(temporary_db), uri=True)
    try:
        target_counts = counts_for(temporary_target, tables)
        temporary_integrity = str(
            temporary_target.execute("PRAGMA integrity_check").fetchone()[0]
        )
    finally:
        temporary_target.close()

    if normalize_counts(source_counts) != normalize_counts(target_counts):
        failed_copy = unique_path(
            target["backup"] / f"failed-migrate-{timestamp_compact()}.db"
        )
        if not failed_copy.parent.exists():
            failed_copy.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(temporary_db, failed_copy)
        raise MigrationError(
            "row counts do not match after the SQLite copy; "
            f"target copy kept at {failed_copy}"
        )
    if temporary_integrity != "ok":
        failed_copy = unique_path(
            target["backup"] / f"failed-migrate-integrity-{timestamp_compact()}.db"
        )
        if not failed_copy.parent.exists():
            failed_copy.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(temporary_db, failed_copy)
        raise MigrationError(
            f"target integrity_check failed ({temporary_integrity}); "
            f"target copy kept at {failed_copy}"
        )

    for suffix in ("-wal", "-shm"):
        stale = Path(str(target["db"]) + suffix)
        if stale.exists():
            stale.unlink()
    os.replace(temporary_db, target["db"])
    log(f"database copied to {target['db']}")

    # 4. Auth and configuration.
    auth_info = None
    if source["auth"].exists():
        auth_info = copy_file_atomic(source["auth"], target["auth"])
    else:
        log(
            "source auth.json not found; this is normal when credentials live in "
            "opencode.db (credential table); skipping auth file"
        )
    config_info = None
    if source["config"].exists():
        config_info = copy_config_atomic(source["config"], target["config"])
        if config_excluded:
            log(
                "excluded service registration files from config: "
                + ", ".join(config_excluded)
            )
    else:
        log("WARNING: source config directory not found; skipping")

    # 4b. Browse MCP stable pairing files (never settings/state/lock/relays).
    browse_info = migrate_browse(source, target)

    # 5. Optional cache / attachments / worktree.
    optional = {}
    if args.with_cache:
        if source["cache"].exists():
            log("copying cache ...")
            optional["cache"] = copy_tree_atomic(source["cache"], target["cache"])
        else:
            log("WARNING: --with-cache requested but source cache does not exist")
    if engine_dirs:
        optional["engine"] = {}
        for name in engine_dirs:
            extra = source["engine"] / name
            if extra.exists():
                log(f"copying engine data {name} ...")
                optional["engine"][name] = copy_tree_atomic(
                    extra, target["engine"] / name
                )

    # 6. Final verification against the same source snapshot counts.
    final_connection = sqlite3.connect(sqlite_ro_uri(target["db"]), uri=True)
    try:
        final_counts = counts_for(final_connection, tables)
        final_integrity = str(
            final_connection.execute("PRAGMA integrity_check").fetchone()[0]
        )
    finally:
        final_connection.close()

    if normalize_counts(final_counts) != normalize_counts(source_counts):
        failed_copy = unique_path(
            target["backup"] / f"failed-migrate-final-{timestamp_compact()}.db"
        )
        if not failed_copy.parent.exists():
            failed_copy.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(target["db"], failed_copy)
        raise MigrationError(
            "final row counts do not match the source snapshot; "
            f"target copy kept at {failed_copy}"
        )
    if final_integrity != "ok":
        failed_copy = unique_path(
            target["backup"] / f"failed-migrate-final-integrity-{timestamp_compact()}.db"
        )
        if not failed_copy.parent.exists():
            failed_copy.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(target["db"], failed_copy)
        raise MigrationError(
            f"final integrity_check failed ({final_integrity}); "
            f"target copy kept at {failed_copy}"
        )

    # Opening a WAL-mode database read-only can create empty -wal/-shm files.
    # They belong to our verification connection, not to the migrated data.
    for suffix in ("-wal", "-shm"):
        stale = Path(str(target["db"]) + suffix)
        if stale.exists():
            stale.unlink()
    target_db_sha = sha256_file(target["db"])
    if target_db_sha != db_info["sha256"]:
        failed_copy = unique_path(
            target["backup"] / f"failed-migrate-hash-{timestamp_compact()}.db"
        )
        if not failed_copy.parent.exists():
            failed_copy.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(target["db"], failed_copy)
        raise MigrationError(
            "target database hash differs from the verified SQLite copy; "
            f"target copy kept at {failed_copy}"
        )

    auth_hash_match = None
    if source["auth"].exists():
        auth_hash_match = sha256_file(source["auth"]) == sha256_file(target["auth"])
    config_files_match = None
    if source["config"].exists():
        source_hashes = {
            item["path"]: item.get("sha256")
            for item in inventory["config"]
            if "sha256" in item
        }
        target_hashes = {
            item["path"]: item.get("sha256") for item in hash_config_tree(target["config"])
        }
        config_files_match = source_hashes == target_hashes
        target_excluded = config_excluded_files(target["config"])
        if target_excluded:
            log(
                "ERROR: service registration files unexpectedly present in target config: "
                + ", ".join(target_excluded)
            )
            config_files_match = False

    if auth_hash_match is False:
        raise MigrationError("auth.json hash differs between source and destination")
    if config_files_match is False:
        raise MigrationError("config files differ between source and destination")

    # 7. Evidence that the source was only read.
    source_browse_after = browse_source_files(source)
    source_stats_after = {
        "db": file_stat(source["db"]),
        "wal": file_stat(Path(str(source["db"]) + "-wal")),
        "shm": file_stat(Path(str(source["db"]) + "-shm")),
        "auth": file_stat(source["auth"]),
        "config_files": {
            item["path"]: item.get("sha256")
            for item in (
                hash_config_tree(source["config"]) if source["config"].exists() else []
            )
            if "sha256" in item
        },
        "browse_files": {item["name"]: item["sha256"] for item in source_browse_after},
    }
    source_hashes_before = {
        item["path"]: item.get("sha256")
        for item in inventory["config"]
        if "sha256" in item
    }
    source_unchanged = all(
        source_stats_before[key].get("size") == source_stats_after[key].get("size")
        and source_stats_before[key].get("mtime_ns") == source_stats_after[key].get("mtime_ns")
        for key in ("db", "wal", "shm")
    )
    if source["auth"].exists():
        source_unchanged = source_unchanged and (
            inventory["auth"].get("sha256") == sha256_file(source["auth"])
        )
    if source["config"].exists():
        source_unchanged = source_unchanged and (
            source_hashes_before == source_stats_after["config_files"]
        )
    source_unchanged = source_unchanged and (
        source_stats_before["browse_files"] == source_stats_after["browse_files"]
    )

    target_db_stat = file_stat(target["db"])
    extensions_destination = extension_counts(target["config"])
    duration = time.perf_counter() - started
    summary.update(
        {
            "status": "ok",
            "dry_run": False,
            "source": {
                "home": str(source["home"]),
                "engine": str(source["engine"]),
                "db": source_stats_before["db"],
                "auth": source_stats_before["auth"],
                "config": file_stat(source["config"]),
                "counts": source_counts,
            },
            "destination": {
                "portable_root": str(target["root"]),
                "db": str(target["db"]),
                "auth": str(target["auth"]),
                "config": str(target["config"]),
                "browse": str(target["browse"]),
                "db_stat": target_db_stat,
                "db_sha256": target_db_sha,
                "auth_sha256": auth_info["sha256"] if auth_info else None,
                "config": config_info,
                "optional": optional,
                "counts": final_counts,
                "integrity_check": final_integrity,
                "auth_sha256_match": auth_hash_match,
                "config_files_match": config_files_match,
                "config_excluded": config_excluded_files(target["config"])
                if target["config"].exists()
                else [],
                "extensions": extensions_destination,
                "browse": browse_info,
            },
            "extensions": {
                "source": extensions_source,
                "destination": extensions_destination,
            },
            "browse": browse_info,
            "source_inventory": inventory,
            "config_excluded": config_excluded,
            "backup_path": original_backup["path"] if original_backup else None,
            "backup_manifest": original_backup["manifest"] if original_backup else None,
            "pre_migration_backup": pre_migration_backup,
            "db_backup": db_info,
            "source_unchanged": source_unchanged,
            "source_stats_before": source_stats_before,
            "source_stats_after": source_stats_after,
            "duration_seconds": round(duration, 3),
        }
    )
    return summary


# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Migrate original OpenCode data into an OpenCode-Portable layout "
        "(source is opened read-only)."
    )
    parser.add_argument(
        "--portable-root",
        default=str(default_portable_root()),
        help="portable installation root (default: two levels above this script)",
    )
    parser.add_argument(
        "--source-home",
        default=str(default_source_home()),
        help="home directory containing .local/share/opencode, .config/opencode and "
        ".local/share/browse (default: OPENCODE_MIGRATE_SOURCE_HOME, USERPROFILE or HOME)",
    )
    parser.add_argument("--with-cache", action="store_true", help="also copy ~/.cache/opencode")
    parser.add_argument(
        "--with-attachments",
        action="store_true",
        help="copy snapshot/tool-output/shell/repos (~113 MB on this machine); "
        "does not copy worktree",
    )
    parser.add_argument(
        "--with-worktree",
        action="store_true",
        help="copy worktree as well (~19.5 GB on this machine; opt-in)",
    )
    parser.add_argument(
        "--with-repos",
        action="store_true",
        help="compatibility flag: copy all five engine dirs including worktree "
        "(equivalent to --with-attachments --with-worktree; can be tens of GB)",
    )
    parser.add_argument("--dry-run", action="store_true", help="print the plan, write nothing")
    parser.add_argument(
        "--force",
        action="store_true",
        help="replace an existing portable target after backing it up",
    )
    parser.add_argument(
        "--skip-backup",
        action="store_true",
        help="do not back up the original data first (not recommended)",
    )
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    root = Path(args.portable_root).expanduser().resolve()
    home = Path(args.source_home).expanduser().resolve()
    source = source_paths(home)
    target = target_paths(root)

    summary = {
        "tool": TOOL_NAME,
        "tool_version": TOOL_VERSION,
        "started_utc": timestamp_iso(),
        "args": {
            "portable_root": str(root),
            "source_home": str(home),
            "with_cache": args.with_cache,
            "with_attachments": args.with_attachments,
            "with_worktree": args.with_worktree,
            "with_repos": args.with_repos,
            "dry_run": args.dry_run,
            "force": args.force,
            "skip_backup": args.skip_backup,
        },
        "engine_dirs": requested_engine_dirs(args),
        "status": "error",
    }

    try:
        if args.dry_run:
            dry_run(args, source, target, summary)
        else:
            run_migration(args, source, target, summary)
    except (MigrationError, OSError, sqlite3.Error) as error:
        summary["status"] = "error"
        summary["error"] = f"{type(error).__name__}: {error}"
        log(f"ERROR: {summary['error']}")
        print(json.dumps(summary, indent=2, ensure_ascii=False))
        return 1

    summary["finished_utc"] = timestamp_iso()
    print(json.dumps(summary, indent=2, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
