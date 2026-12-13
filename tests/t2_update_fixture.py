#!/usr/bin/env python3
"""Create a tiny fake OpenCode-Portable root for Update-Portable.ps1 tests.

Only writes below test-data/t2-update-portable.  Program binaries are markers;
the real official installer is used by the upgrade test.
"""

from __future__ import annotations

import shutil
from pathlib import Path

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parent
ROOT = HERE / "t2-update-portable"


def main() -> int:
    if ROOT.exists():
        shutil.rmtree(ROOT)
    (ROOT / "resources").mkdir(parents=True)
    (ROOT / "locales").mkdir(parents=True)
    (ROOT / "build" / "tools").mkdir(parents=True)
    (ROOT / "tools").mkdir(parents=True)
    (ROOT / "data" / "data" / "opencode").mkdir(parents=True)
    (ROOT / "data" / "config" / "opencode").mkdir(parents=True)
    (ROOT / "data" / "desktop").mkdir(parents=True)

    (ROOT / "OpenCodeStart.exe").write_text("launcher-marker-do-not-touch\n", encoding="utf-8")
    (ROOT / "OpenCode-Desktop.exe").write_text("old-desktop-marker\n", encoding="utf-8")
    (ROOT / "resources" / "opencode-cli.version").write_text("2.4.2\n", encoding="utf-8")
    (ROOT / "resources" / "opencode-cli.exe").write_text("old-cli-marker\n", encoding="utf-8")
    (ROOT / "resources" / "app.asar").write_text("old-asar-marker\n", encoding="utf-8")
    (ROOT / "resources" / "app-update.yml").write_text(
        'provider: "generic"\nurl: "https://example.invalid/"\n', encoding="utf-8"
    )
    (ROOT / "locales" / "en-US.pak").write_text("old-locale-marker\n", encoding="utf-8")
    (ROOT / "README.md").write_text("# fake portable\n", encoding="utf-8")
    (ROOT / "SHA256SUMS.txt").write_text("old-sums\n", encoding="utf-8")
    (ROOT / "tools" / "marker.txt").write_text("tools kept\n", encoding="utf-8")
    (ROOT / "data" / "data" / "opencode" / "auth.json").write_text(
        '{"test": "keep me"}\n', encoding="utf-8"
    )
    (ROOT / "data" / "config" / "opencode" / "opencode.json").write_text(
        '{"model": "test/model"}\n', encoding="utf-8"
    )
    (ROOT / "data" / "desktop" / "marker.txt").write_text("desktop kept\n", encoding="utf-8")

    source_db = HERE / "t2-fixture" / "home" / ".local" / "share" / "opencode" / "opencode.db"
    if source_db.exists():
        shutil.copy2(source_db, ROOT / "data" / "data" / "opencode" / "opencode.db")

    seven_zip = PROJECT / "build" / "tools"
    for name in ("7z.exe", "7z.dll"):
        candidate = seven_zip / name
        if candidate.exists():
            shutil.copy2(candidate, ROOT / "build" / "tools" / name)

    patch_helper = PROJECT / "tools" / "patch-asar.js"
    if patch_helper.exists():
        shutil.copy2(patch_helper, ROOT / "tools" / "patch-asar.js")

    print(f"created {ROOT}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
