#!/usr/bin/env bash
# Agent cleanup (Jenkins: Development/cleanup). The same file in every project: change it in
# tools/ddev-standard of client_team_hania and sync it.
#
# Frees disk on the agent without touching the data of any project on it.
#
# Usage:  cleanup.sh images|volumes|projects|disk
#   images   images older than 14 days that no container uses, build cache older than 7 days
#   volumes  a volume only when no container uses it, no DDEV project of the agent owns it
#            and it is older than 30 days, never one of a docker compose project. Writes removed-volumes.txt and unused-volumes.txt
#   projects the DDEV projects in the Development workspaces of this site that no standard job
#            owns (scripts/stray-projects.py), written to stray-projects.txt. A dry run: exit 3
#            when there is one. With DELETE it removes the listed projects named in DELETE
#   disk     the disk, Docker and the largest folders. Exit 3 when the disk is over 80% full
# Env:    WORKSPACE   job workspace (set by Jenkins)
#         DELETE      projects: names from the list of a dry run, approved for removal
set -euo pipefail

# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
# The workspace root, never CI_SUBDIR: this job checks out only into @ci, and
# archiveArtifacts reads removed-volumes.txt from the workspace root.
cd "${WORKSPACE}"

images() {
  ci_lock cleanup
  echo "== before"; df -h /; docker system df
  ci_timed "image prune" docker image prune --all --force --filter "until=336h"
  ci_timed "builder prune" docker builder prune --force --filter "until=168h"
  echo "== after"; df -h /; docker system df
}

volumes() {
  local known limit volume owned name created
  ci_lock cleanup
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

projects() {
  local development name reason folder approved
  development="$(dirname "${WORKSPACE}")"
  ci_lock cleanup
  ddev list --json-output > ddev-projects.json
  python3 -I "$(dirname "${BASH_SOURCE[0]}")/stray-projects.py" "${development}" < ddev-projects.json > stray-projects.txt
  rm -f ddev-projects.json
  if [ ! -s stray-projects.txt ]; then
    echo "No DDEV project outside the standard jobs in ${development}."
    return 0
  fi
  echo "DDEV projects outside the standard jobs in ${development} (name, reason, folder):"
  cat stray-projects.txt
  if [ -z "${DELETE:-}" ]; then
    echo "Dry run: nothing removed. To remove them, run this job with DELETE set to the names above."
    exit 3
  fi
  approved=" ${DELETE//,/ } "
  while IFS=$'\t' read -r name reason folder; do
    case "${approved}" in
      *" ${name} "*) ;;
      *) echo "Kept ${name}: not in DELETE."; continue ;;
    esac
    echo "Removing ${name} (${reason}, ${folder})"
    ddev delete --omit-snapshot --yes "${name}" || ddev stop --unlist "${name}"
  done < stray-projects.txt
  for name in ${DELETE//,/ }; do
    grep -q "^${name}"$'\t' stray-projects.txt || echo "${name} is not a project to remove: nothing done."
  done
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
  images | volumes | projects | disk) "$1" ;;
  *) echo "Usage: cleanup.sh images|volumes|projects|disk" >&2; exit 2 ;;
esac
