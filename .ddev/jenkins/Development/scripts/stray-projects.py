#!/usr/bin/env python3
"""The DDEV projects in the Development workspaces of a site that no standard job owns.

Usage: stray-projects.py <Development folder of the site> < `ddev list --json-output`

Prints one line per project, `name<TAB>reason<TAB>folder`, reason one of:
  missing  its folder is gone
  ci       it lives in a checkout of job scripts (<job>@ci), where no job means to start DDEV
  job      its folder is the workspace of a job that is not one of the standard jobs
The project of a standard job, even with its folder gone, and any project outside the
Development folder of the site (Production, /opt/workbench, other sites) is never named.
"""

from __future__ import annotations

import json
import os
import sys

JOBS = ("dev-a", "dev-b", "tests", "download-data", "site-update/site")


def standard(relative: str) -> bool:
    """The workspace of a standard job, or one folder below it (a DDEV root such as app/)."""
    for job in JOBS:
        rest = relative[len(job) + 1 :] if relative.startswith(job + "/") else None
        if relative == job or (rest and "/" not in rest):
            return True
    return False


def main() -> int:
    development = sys.argv[1].rstrip("/") + "/"
    for project in json.load(sys.stdin).get("raw") or []:
        folder = (project.get("approot") or "").rstrip("/")
        if not folder.startswith(development):
            continue
        relative = folder[len(development) :]
        if standard(relative):
            continue
        if not os.path.isdir(folder):
            reason = "missing"
        elif relative.split("/")[0].endswith("@ci"):
            reason = "ci"
        else:
            reason = "job"
        print(f"{project['name']}\t{reason}\t{folder}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
