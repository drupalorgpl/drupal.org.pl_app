#!/usr/bin/env bash
# Agent cleanup (Jenkins: Development/cleanup). The same file in every project: change it in
# tools/ddev-standard of client_team_hania and sync it.
#
# Frees disk on the agent without touching the data of any project on it.
#
# Usage:  cleanup.sh images|volumes|disk
#   images   images older than 14 days that no container uses, build cache older than 7 days
#   volumes  a volume only when no container uses it, no DDEV project of the agent owns it
#            and it is older than 30 days, never one of a docker compose project. Writes removed-volumes.txt and unused-volumes.txt
#   disk     the disk, Docker and the largest folders. Exit 3 when the disk is over 80% full
# Env:    WORKSPACE   job workspace (set by Jenkins)
set -euo pipefail

# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
# The workspace root, never CI_SUBDIR: this job checks out only into @ci, and
# archiveArtifacts reads removed-volumes.txt from the workspace root.
cd "${WORKSPACE}"

images() {
  ci_lock
  echo "== before"; df -h /; docker system df
  ci_timed "image prune" docker image prune --all --force --filter "until=336h"
  ci_timed "builder prune" docker builder prune --force --filter "until=168h"
  echo "== after"; df -h /; docker system df
}

volumes() {
  local known limit volume owned name created
  ci_lock
  # A stopped DDEV project keeps its database in a volume no container uses, so the
  # volumes of every project DDEV knows stay. Without that list nothing is removed.
  known=$(ddev list --json-output | python3 -c 'import json,sys; print("\n".join(p["name"] for p in json.load(sys.stdin).get("raw") or []))')
  [ -n "${known}" ] || { echo "ddev list names no project: no volume is removed."; exit 1; }
  limit=$(date -d '30 days ago' +%s)
  : > removed-volumes.txt
  : > unused-volumes.txt
  for volume in $(docker volume ls --quiet --filter dangling=true | sort); do
    owned=no
    for name in ${known}; do
      case "${volume}" in "ddev-${name}"* | "${name}-"*) owned=yes ;; esac
    done
    [ "${owned}" = no ] || continue
    # A volume of a docker compose project outside DDEV (the older jobs of this agent
    # build with docker compose) may hold the database of a stopped environment.
    if [ -n "$(docker volume inspect --format '{{index .Labels "com.docker.compose.project"}}' "${volume}")" ]; then
      echo "${volume}" >> unused-volumes.txt
      continue
    fi
    created=$(date -d "$(docker volume inspect --format '{{.CreatedAt}}' "${volume}")" +%s)
    # docker refuses a volume a container took in the meantime.
    if [ "${created}" -lt "${limit}" ] && docker volume rm "${volume}" > /dev/null; then
      echo "${volume}" >> removed-volumes.txt
    else
      echo "${volume}" >> unused-volumes.txt
    fi
  done
  echo "Removed $(wc -l < removed-volumes.txt) volume(s) older than 30 days:"
  cat removed-volumes.txt
  echo "Kept $(wc -l < unused-volumes.txt) unused volume(s) younger than that:"
  cat unused-volumes.txt
}

# A report: nothing in it fails the build but a full disk.
disk() {
  set +e
  df -h /
  docker system df
  echo "== largest folders of the workspaces and of the shared data"
  sudo du -xsh "$(dirname "${WORKSPACE}")"/* "${INTERNAL_ROOT}"/* 2> /dev/null | sort -rh | head -30
  set -e
  [ "$(df --output=pcent / | tail -1 | tr -dc 0-9)" -le 80 ] || { echo "The disk of the agent is over 80% full."; exit 3; }
}

case "${1:-}" in
  images | volumes | disk) "$1" ;;
  *) echo "Usage: cleanup.sh images|volumes|disk" >&2; exit 2 ;;
esac
