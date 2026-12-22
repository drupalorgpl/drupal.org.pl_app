#!/usr/bin/env bash
# Agent cleanup (Jenkins: Development/cleanup). The same file in every project: change it in
# tools/ddev-standard of client_team_hania and sync it.
#
# Frees disk on the agent every night without touching the data of any project on it.
#
# Usage:  cleanup.sh images|volumes|projects|leftovers|disk
#   images    images older than 7 days that no container uses, build cache unused for 7 days;
#             the DDEV and Playwright images of the tests stay (keep_images)
#   volumes   a volume no container uses and no DDEV project of the agent owns, never one
#             of a docker compose project. Writes removed-volumes.txt and unused-volumes.txt
#   projects  removes the DDEV projects in the Development workspaces of this site that no
#             standard job owns (scripts/stray-projects.py), listed in stray-projects.txt
#   leftovers the checkouts of job scripts (<job>@ci) and temporary folders (<job>@tmp) of
#             this site older than any build runs, and the copies of restored snapshots in
#             the database containers of the agent
#   disk      the disk, Docker and the largest folders. Exit 3 when the disk is over 80% full
# Env:    WORKSPACE   job workspace (set by Jenkins)
set -euo pipefail

# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
# The workspace root, never CI_SUBDIR: this job checks out only into @ci, and
# archiveArtifacts reads removed-volumes.txt from the workspace root.
cd "${WORKSPACE}"

# The images the tests need (DDEV's own and the Playwright one) must survive the prune
# below: it removes every image no container uses once it is 7 days old by its build date,
# which these are, so every week the nightly tests pulled them again (~75 s). A stopped
# container makes its image "used": one per kept image, newest tag of each repository
# (the DDEV version and the Playwright version of today), the holders of the week before
# replaced. Nothing is pulled or copied. STD_KEEP_IMAGES is an extended regex of
# repository names to keep.
keep_images() {
  local image
  # shellcheck disable=SC2046
  docker rm --force $(docker ps --all --quiet --filter label=std.keep-image=1) > /dev/null 2>&1 || true
  while IFS= read -r image; do
    [ -n "${image}" ] || continue
    docker create --label std.keep-image=1 --name "std-keep-$(printf '%s' "${image}" | tr '/:' '--')" "${image}" > /dev/null \
      && echo "Kept ${image}" || echo "W: could not keep ${image}" >&2
  done < <(docker image ls --format '{{.Repository}}:{{.Tag}}' \
    | grep -E "^(${STD_KEEP_IMAGES:-ddev/.*|mcr\.microsoft\.com/playwright}):" | grep -v ':<none>$' \
    | awk '{ repository = $0; sub(/:[^:]*$/, "", repository); if (!seen[repository]++) print $0 }')
}

images() {
  ci_lock cleanup
  keep_images
  echo "== before"; df -h /; docker system df
  std_step "image prune" docker image prune --all --force --filter "until=168h"
  std_step "builder prune" docker builder prune --force --filter "until=168h"
  echo "== after"; df -h /; docker system df
}

volumes() {
  local known volume owned name
  ci_lock cleanup
  # A stopped DDEV project keeps its database in a volume no container uses, so the
  # volumes of every project DDEV knows stay. Without that list nothing is removed.
  known=$(ddev list --json-output | python3 -c 'import json,sys; print("\n".join(p["name"] for p in json.load(sys.stdin).get("raw") or []))')
  [ -n "${known}" ] || { echo "ddev list names no project: no volume is removed."; exit 1; }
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
    # docker refuses a volume a container took in the meantime.
    if docker volume rm "${volume}" > /dev/null; then
      echo "${volume}" >> removed-volumes.txt
    else
      echo "${volume}" >> unused-volumes.txt
    fi
  done
  echo "Removed $(wc -l < removed-volumes.txt) volume(s):"
  cat removed-volumes.txt
  echo "Kept $(wc -l < unused-volumes.txt) unused volume(s) of docker compose projects:"
  cat unused-volumes.txt
}

projects() {
  local development name reason folder
  development="$(dirname "${WORKSPACE}")"
  ci_lock cleanup
  ddev list --json-output > ddev-projects.json
  python3 -I "$(dirname "${BASH_SOURCE[0]}")/stray-projects.py" "${development}" < ddev-projects.json > stray-projects.txt
  rm -f ddev-projects.json
  if [ ! -s stray-projects.txt ]; then
    echo "No DDEV project outside the standard jobs in ${development}."
    return 0
  fi
  while IFS=$'\t' read -r name reason folder; do
    echo "Removing ${name} (${reason}, ${folder})"
    ddev delete --omit-snapshot --yes "${name}" || ddev stop --unlist "${name}"
  done < stray-projects.txt
}

# Builds run at most 5 hours (the timeout of every job), so a checkout or temporary folder
# of a job older than 6 hours belongs to no build that still runs.
leftovers() {
  local development container folder
  development="$(dirname "${WORKSPACE}")"
  ci_lock cleanup
  while IFS= read -r -d '' folder; do
    echo "Removing ${folder}"
    # A container may have left files of root in it.
    rm -rf "${folder}" 2> /dev/null || sudo rm -rf "${folder}"
  done < <(find "${development}" -mindepth 1 -maxdepth 1 -type d \( -name '*@ci' -o -name '*@tmp' \) -mmin +360 -print0)
  # DDEV leaves an unpacked snapshot in the database container (ddev/ddev#7936), 4 GB a
  # project, until the container is made again.
  for container in $(docker ps --filter label=com.ddev.platform=ddev --filter label=com.docker.compose.service=db --format '{{.Names}}'); do
    docker exec "${container}" sh -c 'rm -rf /var/tmp/*-mariadb_*' || true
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
  images | volumes | projects | leftovers | disk) "$1" ;;
  *) echo "Usage: cleanup.sh images|volumes|projects|leftovers|disk" >&2; exit 2 ;;
esac
