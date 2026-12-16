#!/usr/bin/env python3
"""The checks of the bot on the checkout of the nightly tests: each check of checks.json
that is not the tests and whose command the project has, run as the bot runs it, from the
DDEV root. Its output goes to <out>/<name>.out, the path of the checkout written as ".", as
the bot writes the path of its slot, and its exit code to <name>.code. The bot reads both as
the result of that check on the commit. The same file in every project: change
it in tools/ddev-standard of client_team_hania and sync it. A check that cannot run leaves
code 2, and none fails the job: the tests still run.

Usage: run-checks.py <checks.json> <out folder>
"""

from __future__ import annotations

import json
import os
import subprocess
import sys
from pathlib import Path


def has(name: str) -> bool:
    return any(Path(f".ddev/commands/{service}/{name}").is_file() for service in ("host", "web"))


def main(listed: str, out: str) -> int:
    folder = Path(out)
    folder.mkdir(parents=True, exist_ok=True)
    for check in json.loads(Path(listed).read_text(encoding="utf-8")):
        name = check["name"]
        if check["compare"] == "junit" or not has(name):
            continue
        with open(folder / f"{name}.out", "wb") as output:
            try:
                code = subprocess.run(
                    check["run"], stdout=output, stderr=subprocess.STDOUT,
                    timeout=check["timeout"], check=False,
                ).returncode  # fmt: skip
            except (OSError, subprocess.TimeoutExpired) as error:
                output.write(f"\n{type(error).__name__}\n".encode())
                code = 2
        text = (folder / f"{name}.out").read_bytes()
        for spelling in (os.path.realpath("."), os.path.abspath(".")):
            text = text.replace(spelling.encode(), b".")
        (folder / f"{name}.out").write_bytes(text)
        (folder / f"{name}.code").write_text(f"{code}\n", encoding="utf-8")
        print(f"{name}: exit {code}")
    return 0


if __name__ == "__main__":
    sys.exit(main(*sys.argv[1:3]))
