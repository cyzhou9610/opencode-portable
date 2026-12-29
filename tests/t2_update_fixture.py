#!/usr/bin/env python3
"""Create a tiny fake OpenCode Desktop 2.6 portable root for Update-Portable tests.

Only writes below test-data/t2-update-portable.  Program binaries are markers;
the real official desktop ZIP is used by the upgrade test.
"""

from __future__ import annotations

import shutil
from pathlib import Path

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parent
ROOT = PROJECT / "test-data" / "t2-update-portable"


def main() -> int:
    if ROOT.exists():
        shutil.rmtree(ROOT)
    (ROOT / "tools").mkdir(parents=True)
    (ROOT / "data" / "data" / "opencode").mkdir(parents=True)
    (ROOT / "data" / "config" / "opencode").mkdir(parents=True)
    (ROOT / "data" / "rune" / "config" / "ai.opencode.desktop").mkdir(parents=True)

    (ROOT / "OpenCodeStart.exe").write_text("launcher-marker-do-not-touch\n", encoding="utf-8")
    (ROOT / "OpenCode-Desktop.exe").write_text("old-desktop-marker\n", encoding="utf-8")
    (ROOT / "OpenCode-Desktop.dll").write_text("old-desktop-dll-marker\n", encoding="utf-8")
    (ROOT / "opencode-cli.exe").write_text("old-cli-marker\n", encoding="utf-8")
    (ROOT / "opencode-cli.version").write_text("2.6.6\n", encoding="utf-8")
    (ROOT / "README.md").write_text("# fake portable\n", encoding="utf-8")
    (ROOT / "SHA256SUMS.txt").write_text("old-sums\n", encoding="utf-8")
    (ROOT / "tools" / "marker.txt").write_text("tools kept\n", encoding="utf-8")
    (ROOT / "data" / "data" / "opencode" / "auth.json").write_text(
        '{"test": "keep me"}\n', encoding="utf-8"
    )
    (ROOT / "data" / "config" / "opencode" / "opencode.json").write_text(
        '{"model": "test/model"}\n', encoding="utf-8"
    )
    (ROOT / "data" / "rune" / "config" / "ai.opencode.desktop" / "marker.txt").write_text(
        "desktop kept\n", encoding="utf-8"
    )

    source_db = PROJECT / "test-data" / "t2-fixture" / "home" / ".local" / "share" / "opencode" / "opencode.db"
    if source_db.exists():
        shutil.copy2(source_db, ROOT / "data" / "data" / "opencode" / "opencode.db")

    print(f"created {ROOT}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
