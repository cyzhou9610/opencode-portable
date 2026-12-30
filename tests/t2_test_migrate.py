#!/usr/bin/env python3
"""T2 local test: migrate.py against a synthetic source (no real user data touched).

Run from anywhere:
    python test-data/t2_test_migrate.py

Writes only below test-data/t2-*.
"""

from __future__ import annotations

import hashlib
import json
import os
import shutil
import sqlite3
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parent
MIGRATE = PROJECT / "tools" / "migrate.py"
FIXTURE = HERE / "t2-fixture"
TARGET = HERE / "t2-target"
FIXTURE2 = HERE / "t2-fixture-new-schema"


def log(message: str) -> None:
    print(f"[test-migrate] {message}", flush=True)


def reset(path: Path) -> None:
    if path.exists():
        shutil.rmtree(path)


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def inventory(root: Path) -> dict:
    items = {}
    for current, _dirs, names in os.walk(root):
        for name in names:
            path = Path(current) / name
            stat = path.stat()
            items[path.relative_to(root).as_posix()] = {
                "size": stat.st_size,
                "mtime_ns": stat.st_mtime_ns,
                "sha256": sha256_file(path),
            }
    return items


def make_engine_db(path: Path, sessions: int, messages: int, parts: int, schema: str = "legacy") -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    connection = sqlite3.connect(path)
    if schema == "legacy":
        connection.execute("CREATE TABLE sessions (id TEXT PRIMARY KEY, title TEXT)")
        connection.execute(
            "CREATE TABLE messages (id TEXT PRIMARY KEY, session_id TEXT, content TEXT)"
        )
        connection.execute("CREATE TABLE parts (id TEXT PRIMARY KEY, message_id TEXT)")
    else:
        connection.execute("CREATE TABLE session_v2 (id TEXT PRIMARY KEY, title TEXT)")
        connection.execute(
            "CREATE TABLE session_message (id TEXT PRIMARY KEY, session_id TEXT, data TEXT)"
        )
        connection.execute("CREATE TABLE session_part (id TEXT PRIMARY KEY, message_id TEXT)")
    for index in range(sessions):
        connection.execute(
            f"INSERT INTO {'sessions' if schema == 'legacy' else 'session_v2'} VALUES (?, ?)",
            (f"ses_{index:04d}", f"session {index}"),
        )
    for index in range(messages):
        connection.execute(
            f"INSERT INTO {'messages' if schema == 'legacy' else 'session_message'} VALUES (?, ?, ?)",
            (f"msg_{index:05d}", f"ses_{index % max(sessions, 1):04d}", f"message {index}"),
        )
    for index in range(parts):
        connection.execute(
            f"INSERT INTO {'parts' if schema == 'legacy' else 'session_part'} VALUES (?, ?)",
            (f"prt_{index:05d}", f"msg_{index % max(messages, 1):05d}"),
        )
    connection.commit()
    connection.close()


def build_fixture() -> dict:
    reset(FIXTURE)
    home = FIXTURE / "home"
    engine = home / ".local" / "share" / "opencode"
    config = home / ".config" / "opencode"
    cache = home / ".cache" / "opencode"
    engine.mkdir(parents=True)
    config.mkdir(parents=True)
    cache.mkdir(parents=True)

    make_engine_db(engine / "opencode.db", 4, 11, 13)
    (engine / "auth.json").write_text(
        json.dumps({"opencode-go": {"type": "api", "key": "sk-test-not-real"}}, indent=2),
        encoding="utf-8",
    )
    (engine / "repos").mkdir()
    (engine / "repos" / "repo-marker.txt").write_text("repos copy test\n", encoding="utf-8")
    for name, marker in (
        ("snapshot", "snapshot.txt"),
        ("tool-output", "output.txt"),
        ("shell", "shell.txt"),
        ("worktree", "worktree.txt"),
    ):
        (engine / name).mkdir()
        (engine / name / marker).write_text(f"{name} marker\n", encoding="utf-8")
    (config / "opencode.json").write_text('{"model": "test/model"}\n', encoding="utf-8")
    (config / "agents").mkdir()
    (config / "agents" / "developer.md").write_text("# developer\n", encoding="utf-8")
    (config / "skills" / "demo").mkdir(parents=True)
    (config / "skills" / "demo" / "SKILL.md").write_text("# demo skill\n", encoding="utf-8")
    pet_skill = config / "skills" / "pet-status"
    (pet_skill / "scripts").mkdir(parents=True)
    (pet_skill / "SKILL.md").write_text("# pet-status skill\n", encoding="utf-8")
    (pet_skill / "scripts" / "pet_status.cjs").write_text(
        "// pet status helper\n", encoding="utf-8"
    )
    (config / "plugins" / "demo").mkdir(parents=True)
    (config / "plugins" / "demo" / "plugin.toml").write_text(
        'name = "demo"\n', encoding="utf-8"
    )
    (config / "plugins" / "demo" / "plugin.json").write_text(
        '{"name": "demo"}\n', encoding="utf-8"
    )
    (config / "plugins-override").mkdir()
    (config / "plugins-override" / "override.json").write_text(
        '{"override": true}\n', encoding="utf-8"
    )
    (config / "cli.json").write_text('{"plugins": ["demo"]}\n', encoding="utf-8")

    # Browse MCP pairing data: stable files migrate, runtime entries do not.
    browse = home / ".local" / "share" / "browse"
    browse.mkdir(parents=True)
    (browse / "browsers.json").write_text('{"browsers": []}\n', encoding="utf-8")
    (browse / "browser-tokens.json").write_text('{"tokens": {}}\n', encoding="utf-8")
    (browse / "relay-token").write_text("relay-token-test\n", encoding="utf-8")
    (browse / "browser-tokens.lock").write_text("", encoding="utf-8")
    (browse / "relays" / "19988").mkdir(parents=True)
    (browse / "relays" / "19988" / "tabs.json").write_text(
        '{"tabs": []}\n', encoding="utf-8"
    )
    (browse / "runtime-extra.txt").write_text("runtime only\n", encoding="utf-8")
    # settings/state are explicitly not migrated.
    (home / ".config" / "browse").mkdir(parents=True)
    (home / ".config" / "browse" / "settings.json").write_text(
        '{"browser": "original-only"}\n', encoding="utf-8"
    )
    (home / ".local" / "state" / "browse").mkdir(parents=True)
    (home / ".local" / "state" / "browse" / "runtime.json").write_text(
        '{"pid": 123}\n', encoding="utf-8"
    )
    (config / "service.json").write_text(
        '{"password": "original-secret", "remote": {"route": "original-route"}}\n',
        encoding="utf-8",
    )
    (config / "service-remote.json").write_text(
        '{"password": "original-secret-2"}\n', encoding="utf-8"
    )
    (config / "nested").mkdir()
    (config / "nested" / "service.json").write_text(
        '{"password": "nested-secret"}\n', encoding="utf-8"
    )
    (config / "nested" / "opencode.json").write_text(
        '{"nested": true}\n', encoding="utf-8"
    )
    (cache / "cache-marker.txt").write_text("cache copy test\n", encoding="utf-8")
    return {"home": home, "engine": engine, "config": config, "cache": cache}


def run_migrate(args: list[str]) -> subprocess.CompletedProcess:
    command = [sys.executable, str(MIGRATE)] + args
    log("run: " + " ".join(command))
    return subprocess.run(command, capture_output=True, text=True, encoding="utf-8")


def parse_stdout(completed: subprocess.CompletedProcess) -> dict:
    try:
        return json.loads(completed.stdout)
    except json.JSONDecodeError:
        print("STDOUT:\n" + completed.stdout)
        print("STDERR:\n" + completed.stderr)
        raise


def query_counts(db: Path, sessions_table: str, messages_table: str, parts_table: str | None) -> dict:
    connection = sqlite3.connect("file:" + db.resolve().as_posix() + "?mode=ro", uri=True)
    try:
        result = {
            "sessions": connection.execute(
                f'SELECT COUNT(*) FROM "{sessions_table}"'
            ).fetchone()[0],
            "messages": connection.execute(
                f'SELECT COUNT(*) FROM "{messages_table}"'
            ).fetchone()[0],
        }
        if parts_table:
            result["parts"] = connection.execute(
                f'SELECT COUNT(*) FROM "{parts_table}"'
            ).fetchone()[0]
        result["integrity"] = connection.execute("PRAGMA integrity_check").fetchone()[0]
        return result
    finally:
        connection.close()


def main() -> int:
    paths = build_fixture()
    source_root = FIXTURE
    source_inventory_before = inventory(source_root)
    target = TARGET

    failures: list[str] = []
    expected_extensions = {
        "plugins": 2,
        "plugins_override": 1,
        "skills": 3,
        "agents": 1,
        "cli_json": 1,
    }
    expected_browse_names = ["browsers.json", "browser-tokens.json", "relay-token"]

    # ---- dry-run ---------------------------------------------------------
    reset(target)
    completed = run_migrate(
        [
            "--portable-root",
            str(target),
            "--source-home",
            str(paths["home"]),
            "--dry-run",
        ]
    )
    dry = parse_stdout(completed)
    log(f"dry-run exit={completed.returncode} status={dry.get('status')}")
    if completed.returncode != 0 or dry.get("status") != "dry-run":
        failures.append("dry-run did not succeed")
    if target.exists():
        failures.append("dry-run created the target directory")
    if inventory(source_root) != source_inventory_before:
        failures.append("dry-run changed the source fixture")
    if dry.get("source", {}).get("counts", {}).get("sessions") != 4:
        failures.append("dry-run session count mismatch")
    if dry.get("source", {}).get("counts", {}).get("messages") != 11:
        failures.append("dry-run message count mismatch")
    if set(dry.get("config_excluded") or []) != {
        "service.json",
        "service-remote.json",
        "nested/service.json",
    }:
        failures.append("dry-run config_excluded mismatch")
    if dry.get("extensions", {}).get("source") != expected_extensions:
        failures.append(
            f"dry-run extension counts mismatch: {dry.get('extensions')}"
        )
    if dry.get("browse", {}).get("status") != "planned":
        failures.append("dry-run browse status is not planned")
    if dry.get("browse", {}).get("migrated_names") != expected_browse_names:
        failures.append(f"dry-run browse names wrong: {dry.get('browse')}")

    # ---- real migration --------------------------------------------------
    completed = run_migrate(
        [
            "--portable-root",
            str(target),
            "--source-home",
            str(paths["home"]),
        ]
    )
    result = parse_stdout(completed)
    log(
        f"migration exit={completed.returncode} status={result.get('status')} "
        f"duration={result.get('duration_seconds')}s"
    )
    if completed.returncode != 0 or result.get("status") != "ok":
        failures.append("migration did not succeed")
    if inventory(source_root) != source_inventory_before:
        failures.append("migration changed the source fixture")
    if not result.get("source_unchanged"):
        failures.append("migrate reported source_unchanged=false")

    target_db = target / "data" / "data" / "opencode" / "opencode.db"
    target_config = target / "data" / "config" / "opencode"
    target_auth = target / "data" / "data" / "opencode" / "auth.json"
    if not target_db.exists():
        failures.append("target database missing")
    else:
        counts = query_counts(target_db, "sessions", "messages", "parts")
        log(f"target counts: {counts}")
        if counts["sessions"] != 4 or counts["messages"] != 11 or counts["parts"] != 13:
            failures.append("target row counts are wrong")
        if counts["integrity"] != "ok":
            failures.append("target integrity_check is not ok")
        for expected in (
            "opencode.json",
            "agents/developer.md",
            "skills/demo/SKILL.md",
            "skills/pet-status/SKILL.md",
            "skills/pet-status/scripts/pet_status.cjs",
            "plugins/demo/plugin.toml",
            "plugins/demo/plugin.json",
            "plugins-override/override.json",
            "cli.json",
            "nested/opencode.json",
        ):
            if not (target_config / expected).exists():
                failures.append(f"target config missing {expected}")
        if result.get("extensions", {}).get("source") != expected_extensions:
            failures.append(f"source extensions wrong: {result.get('extensions')}")
        if result.get("extensions", {}).get("destination") != expected_extensions:
            failures.append(
                f"destination extensions wrong: {result.get('extensions')}"
            )
        target_browse = target / "data" / "data" / "browse"
        for name in expected_browse_names:
            if not (target_browse / name).is_file():
                failures.append(f"target browse missing {name}")
            elif sha256_file(target_browse / name) != sha256_file(
                paths["home"] / ".local" / "share" / "browse" / name
            ):
                failures.append(f"target browse hash mismatch for {name}")
        for not_migrated in (
            target_browse / "browser-tokens.lock",
            target_browse / "relays",
            target_browse / "runtime-extra.txt",
            target / "data" / "config" / "browse",
        ):
            if not_migrated.exists():
                failures.append(f"non-stable browse data was migrated: {not_migrated}")
        browse_result = result.get("browse", {})
        if browse_result.get("status") != "migrated":
            failures.append(f"browse migration status wrong: {browse_result}")
        if browse_result.get("migrated_names") != expected_browse_names:
            failures.append(f"browse migrated_names wrong: {browse_result}")
        if "browser-tokens.lock" not in (browse_result.get("skipped_entries") or []):
            failures.append(f"browse skipped_entries missing lock: {browse_result}")
        for excluded in ("service.json", "service-remote.json", "nested/service.json"):
            if (target_config / excluded).exists():
                failures.append(f"target config unexpectedly contains {excluded}")
        expected_excluded = {"service.json", "service-remote.json", "nested/service.json"}
        if set(result.get("config_excluded") or []) != expected_excluded:
            failures.append(f"config_excluded mismatch: {result.get('config_excluded')}")
        if result.get("destination", {}).get("config_excluded"):
            failures.append("target still contains service registration files")
        if sha256_file(paths["engine"] / "auth.json") != sha256_file(target_auth):
            failures.append("target auth hash mismatch")
        if (target / "data" / "data" / "opencode" / "opencode.db-wal").exists():
            failures.append("migration left a WAL file in the target")
        for name in ("snapshot", "tool-output", "shell", "worktree", "repos"):
            if (target / "data" / "data" / "opencode" / name).exists():
                failures.append(f"default migration copied engine dir {name}")

    backup_path = result.get("backup_path")
    if not backup_path or not Path(backup_path).exists():
        failures.append("original backup was not created")
    else:
        backup_db = Path(backup_path) / "opencode.db"
        backup_counts = query_counts(backup_db, "sessions", "messages", "parts")
        log(f"backup counts: {backup_counts}")
        if backup_counts["integrity"] != "ok" or backup_counts["messages"] != 11:
            failures.append("backup database verification failed")
        backup_config = Path(backup_path) / "config"
        for excluded in ("service.json", "service-remote.json", "nested/service.json"):
            if (backup_config / excluded).exists():
                failures.append(f"original backup unexpectedly contains {excluded}")
        if not (backup_config / "opencode.json").exists():
            failures.append("original backup is missing opencode.json")
        if not (Path(backup_path) / "browse" / "browsers.json").is_file():
            failures.append("original backup is missing browse pairing files")

    # ---- existing target without --force must fail -----------------------
    completed = run_migrate(
        [
            "--portable-root",
            str(target),
            "--source-home",
            str(paths["home"]),
        ]
    )
    if completed.returncode == 0:
        failures.append("migration without --force unexpectedly overwrote the target")
    else:
        log("migration without --force correctly refused")

    # ---- --force --with-attachments: small history dirs only -------------
    completed = run_migrate(
        [
            "--portable-root",
            str(target),
            "--source-home",
            str(paths["home"]),
            "--force",
            "--with-cache",
            "--with-attachments",
        ]
    )
    forced = parse_stdout(completed)
    log(f"forced migration exit={completed.returncode} status={forced.get('status')}")
    if completed.returncode != 0 or forced.get("status") != "ok":
        failures.append("forced migration did not succeed")
    if forced.get("engine_dirs") != ["snapshot", "tool-output", "shell", "repos"]:
        failures.append(f"--with-attachments engine_dirs wrong: {forced.get('engine_dirs')}")
    if not forced.get("pre_migration_backup"):
        failures.append("forced migration did not back up the existing target")
    else:
        pre = Path(forced["pre_migration_backup"]["path"])
        if not (pre / "opencode.db").exists():
            failures.append("pre-migration target backup is missing opencode.db")
        if not (pre / "browse" / "browsers.json").is_file():
            failures.append("pre-migration target backup is missing browse data")
    if not (target / "data" / "cache" / "opencode" / "cache-marker.txt").exists():
        failures.append("--with-cache did not copy the cache")
    engine_root = target / "data" / "data" / "opencode"
    for name, marker in (
        ("snapshot", "snapshot.txt"),
        ("tool-output", "output.txt"),
        ("shell", "shell.txt"),
        ("repos", "repo-marker.txt"),
    ):
        if not (engine_root / name / marker).exists():
            failures.append(f"--with-attachments did not copy {name}/{marker}")
    if (engine_root / "worktree" / "worktree.txt").exists():
        failures.append("--with-attachments copied worktree")
    for excluded in ("service.json", "service-remote.json", "nested/service.json"):
        if (target_config / excluded).exists():
            failures.append(f"forced migration copied service file {excluded}")
    if set(forced.get("config_excluded") or []) != expected_excluded:
        failures.append("forced migration config_excluded mismatch")

    # ---- --with-worktree: opt-in 19.5 GB dir ----------------------------
    completed = run_migrate(
        [
            "--portable-root",
            str(target),
            "--source-home",
            str(paths["home"]),
            "--force",
            "--with-worktree",
        ]
    )
    worktree_result = parse_stdout(completed)
    log(f"worktree migration exit={completed.returncode} engine_dirs={worktree_result.get('engine_dirs')}")
    if completed.returncode != 0 or worktree_result.get("status") != "ok":
        failures.append("--with-worktree migration failed")
    if worktree_result.get("engine_dirs") != ["worktree"]:
        failures.append("--with-worktree engine_dirs wrong")
    if not (engine_root / "worktree" / "worktree.txt").exists():
        failures.append("--with-worktree did not copy worktree")
    if not (engine_root / "snapshot" / "snapshot.txt").exists():
        failures.append("--with-worktree removed existing attachments")

    # ---- --with-repos keeps full legacy semantics ------------------------
    completed = run_migrate(
        [
            "--portable-root",
            str(target),
            "--source-home",
            str(paths["home"]),
            "--force",
            "--with-repos",
        ]
    )
    repos_result = parse_stdout(completed)
    log(f"with-repos migration exit={completed.returncode} engine_dirs={repos_result.get('engine_dirs')}")
    if completed.returncode != 0 or repos_result.get("status") != "ok":
        failures.append("--with-repos migration failed")
    if repos_result.get("engine_dirs") != ["snapshot", "tool-output", "shell", "repos", "worktree"]:
        failures.append("--with-repos engine_dirs wrong")
    for name, marker in (
        ("snapshot", "snapshot.txt"),
        ("tool-output", "output.txt"),
        ("shell", "shell.txt"),
        ("repos", "repo-marker.txt"),
        ("worktree", "worktree.txt"),
    ):
        if not (engine_root / name / marker).exists():
            failures.append(f"--with-repos did not copy {name}/{marker}")
    if inventory(source_root) != source_inventory_before:
        failures.append("forced migration changed the source fixture")

    # ---- new schema table detection --------------------------------------
    reset(FIXTURE2)
    home2 = FIXTURE2 / "home"
    engine2 = home2 / ".local" / "share" / "opencode"
    make_engine_db(engine2 / "opencode.db", 2, 5, 6, schema="new")
    (home2 / ".config" / "opencode").mkdir(parents=True)
    (home2 / ".config" / "opencode" / "opencode.json").write_text("{}", encoding="utf-8")
    completed = run_migrate(
        ["--portable-root", str(HERE / "t2-target-new"), "--source-home", str(home2), "--dry-run"]
    )
    new_schema = parse_stdout(completed)
    log(
        "new-schema dry-run exit="
        f"{completed.returncode} tables="
        f"{new_schema.get('source', {}).get('counts')}"
    )
    if completed.returncode != 0:
        failures.append("new-schema dry-run failed")
    else:
        counts = new_schema["source"]["counts"]
        if counts.get("sessions_table") != "session_v2":
            failures.append("new schema did not select session_v2")
        if counts.get("messages_table") != "session_message":
            failures.append("new schema did not select session_message")
        if counts.get("sessions") != 2 or counts.get("messages") != 5:
            failures.append("new-schema counts wrong")
        if new_schema.get("browse", {}).get("status") != "skipped":
            failures.append("missing browse source should be skipped without error")
        if new_schema.get("extensions", {}).get("source") != {
            "plugins": 0,
            "plugins_override": 0,
            "skills": 0,
            "agents": 0,
            "cli_json": 0,
        }:
            failures.append("new-schema extension counts should be zeros")

    if failures:
        print("\nFAIL")
        for failure in failures:
            print(" - " + failure)
        return 1
    print("\nPASS: migrate.py dry-run + migration + force + schema detection")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
