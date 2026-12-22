#!/usr/bin/env python3
"""Stale composer patches on a reused workspace. `composer install` leaves a package that is
already installed at its locked version alone, so a patch that changed (or went away) since
the last install never reaches it. `check` compares a hash of composer.lock and of the
patches (composer.patches.json, `extra.patches` and `extra.patches-file` of composer.json)
with the one `stamp` stored after the last successful install, and when they differ removes
every package patched then or now, from disk and from vendor/composer/installed.json, so the
next `composer install` installs it again and applies the patches. The same file in every
project: change it in tools/ddev-standard of client_team_hania and sync it.

Usage: composer-patches.py check <folder of composer.json>
       composer-patches.py stamp <folder of composer.json>
"""

from __future__ import annotations

import hashlib
import json
import shutil
import subprocess
import sys
from pathlib import Path

STAMP = ".std-install-state.json"


def read(path: Path) -> dict:
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    return data if isinstance(data, dict) else {}


def patch_sources(app: Path) -> list[Path]:
    extra = read(app / "composer.json").get("extra")
    extra = extra if isinstance(extra, dict) else {}
    files = [app / "composer.patches.json"]
    if isinstance(extra.get("patches-file"), str):
        files.append(app / extra["patches-file"])
    return files


def patched_packages(app: Path) -> list[str]:
    extra = read(app / "composer.json").get("extra")
    extra = extra if isinstance(extra, dict) else {}
    found: set[str] = set()
    inline = extra.get("patches")
    if isinstance(inline, dict):
        found.update(inline)
    for source in patch_sources(app):
        listed = read(source).get("patches")
        if isinstance(listed, dict):
            found.update(listed)
    return sorted(found)


def state_hash(app: Path) -> str:
    digest = hashlib.sha256()
    digest.update((app / "composer.lock").read_bytes() if (app / "composer.lock").is_file() else b"")
    extra = read(app / "composer.json").get("extra")
    inline = extra.get("patches") if isinstance(extra, dict) else None
    digest.update(json.dumps(inline, sort_keys=True).encode())
    for source in patch_sources(app):
        digest.update(source.read_bytes() if source.is_file() else b"-")
    return digest.hexdigest()


def vendor_dir(app: Path) -> Path:
    config = read(app / "composer.json").get("config")
    name = config.get("vendor-dir") if isinstance(config, dict) else None
    return app / (name if isinstance(name, str) else "vendor")


def remove(path: Path) -> None:
    try:
        shutil.rmtree(path)
    except OSError:
        # Files a container wrote as root.
        subprocess.run(["sudo", "-n", "rm", "-rf", str(path)], check=False)


def check(app: Path) -> int:
    vendor = vendor_dir(app)
    installed_file = vendor / "composer" / "installed.json"
    if not installed_file.is_file():
        print("composer patches: no vendor folder, a full install follows")
        return 0
    last = read(vendor / STAMP)
    now = state_hash(app)
    if last.get("hash") == now:
        print("composer patches: composer.lock and the patches are as at the last install")
        return 0
    names = set(patched_packages(app)) | {name for name in last.get("packages", []) if isinstance(name, str)}
    installed = read(installed_file)
    kept = []
    removed = []
    for package in installed.get("packages", []):
        if package.get("name") in names:
            path = (installed_file.parent / package.get("install-path", "")).resolve()
            if path.is_dir() and path != vendor.resolve():
                remove(path)
            removed.append(package["name"])
        else:
            kept.append(package)
    installed["packages"] = kept
    installed_file.write_text(json.dumps(installed, indent=4) + "\n", encoding="utf-8")
    print(f"composer patches: composer.lock or the patches changed, {len(removed)} patched package(s) "
          f"will be installed again: {', '.join(removed) or 'none installed'}")
    return 0


def stamp(app: Path) -> int:
    vendor = vendor_dir(app)
    if vendor.is_dir():
        state = {"hash": state_hash(app), "packages": patched_packages(app)}
        (vendor / STAMP).write_text(json.dumps(state) + "\n", encoding="utf-8")
    return 0


def main(action: str, folder: str) -> int:
    app = Path(folder)
    if action == "check":
        return check(app)
    if action == "stamp":
        return stamp(app)
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(*sys.argv[1:3]) if len(sys.argv) == 3 else 2)
