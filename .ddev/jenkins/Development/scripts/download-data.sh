#!/usr/bin/env bash
# Sanitised production data (Jenkins: Development/download-data).
#
# `dump` streams a database dump and the public files of production over SSH into
# RAW of the workspace: the host and account of Production/Download_data, the key of the
# Jenkins credential hetzner-deployment. Production keeps no copy and nothing there changes.
# `run` imports the dump into the DDEV project <prefix>-download-data, runs `ddev sanitize`
# of GIT_REF (already checked out in the workspace), checks the result with
# `ddev sanitize --check` and publishes the sanitised database and the files under
# INTERNAL_DIR, where `ddev download-data` of every other job and of a developer reads
# them. The raw data exists only inside the workspace and that project while the build
# runs, and both are emptied when `run` ends, whatever the result. One agent lock covers
# the DDEV work. `clean` does the same after a run that was killed, and nothing after one
# that ended.
#
# Usage:  download-data.sh dump|run|clean
# Env:    WORKSPACE   job workspace (set by Jenkins)
#         SSH_KEY     private key of the production account (Jenkins credential), dump only
set -euo pipefail

PRODUCTION_HOST="www563.your-server.de"
PRODUCTION_PORT=222
PRODUCTION_USER="yjmbfy"
PRODUCTION_APP="public_html/drupal.org.pl"
DUMP_OPTIONS="--max_allowed_packet=512M"

# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
NAME=$(ci_ddev_name download-data)
cd "${WORKSPACE}"
# There while the DDEV project of this job may exist. Inside .git, so no checkout sees it.
MARK="$(git rev-parse --absolute-git-dir 2> /dev/null || echo "${WORKSPACE}@tmp")/jenkins-download-data-up"
RAW="${WORKSPACE}/tmp/download-data-raw"
OVERRIDE=".ddev/config.zz-jenkins-download-data.yaml"

# Runs a bash script on production, with the app folder as $1. Its stdout is the data.
production() {
  ssh -o BatchMode=yes -o ConnectTimeout=30 -i "${SSH_KEY:?SSH_KEY is not set}" -p "${PRODUCTION_PORT}" \
    "${PRODUCTION_USER}@${PRODUCTION_HOST}" bash -s -- "${PRODUCTION_APP}"
}

# Generated files (image styles, aggregates, compiled PHP) are left out: the sites make them again.
dump() {
  rm -rf "${RAW}"
  mkdir -p "${RAW}/files"
  # No ci_timed here: its line would land in the data on stdout.
  local from=${SECONDS}
  production > "${RAW}/database.sql.gz" <<EOF
set -euo pipefail
cd "\$1"
./vendor/bin/drush sql-dump --extra-dump="${DUMP_OPTIONS}" | gzip -c
EOF
  gzip -t "${RAW}/database.sql.gz"
  echo "[time] database dump: $((SECONDS - from)) s"
  from=${SECONDS}
  production <<'EOF' | tar -xzf - -C "${RAW}" --exclude=files/styles --exclude=files/css --exclude=files/js --exclude=files/php
set -euo pipefail
cd "$1/web/sites/default"
tar -czf - files
EOF
  echo "[time] public files: $((SECONDS - from)) s"
  # Only the number: the names of private files are data too.
  private="$(production <<'EOF'
cd "$1/web/sites/default"
if [ -d private_files ]; then find private_files -type f ! -name .htaccess | wc -l; else echo 0; fi
EOF
)"
  echo "Private files on production: ${private// /}"
  du -sh "${RAW}/database.sql.gz" "${RAW}/files"
}

# A copy next to the target, then a rename: a job that reads the dump meanwhile gets the
# old one or the new one, never half of it.
publish_one() {
  mkdir -p "$(dirname "$2")"
  cp "$1" "$2.incoming"
  mv -f "$2.incoming" "$2"
}

# A folder of files as the site has it. rsync writes a changed file next to the old one
# and renames it, so an environment that holds the old file as a hard link keeps it.
publish_tree() {
  mkdir -p "$2"
  rsync -a --chmod=a+rX --delete --delete-excluded --exclude /simpletest/ --exclude /styles/ --exclude /css/ --exclude /js/ --exclude /php/ \
    --exclude /.htaccess "$1/" "$2/"
}

# The dumps of the workspace and the DDEV project. The caller holds the agent lock.
remove() {
  rm -rf "${RAW}" .ddev/db-dumps/*.gz || true
  if ci_timed "ddev delete" ddev delete -Oy "${NAME}"; then
    rm -f "${MARK}" "${OVERRIDE}"
  fi
}

run() {
  gzip -t "${RAW}/database.sql.gz"
  ci_lock
  trap remove EXIT
  : > "${MARK}"
  printf 'name: %s\n' "${NAME}" > "${OVERRIDE}"
  mkdir -p .ddev/db-dumps
  rm -f .ddev/db-dumps/*.gz
  ci_timed "ddev start" ddev start -y
  # The sanitiser needs drush and the settings of the site.
  ci_timed "composer install" ddev composer install --no-interaction
  cp .ddev/droptica/settings.php web/sites/default/settings.php
  ci_timed "import" ddev import-db --file="${RAW}/database.sql.gz"
  rm -f "${RAW}/database.sql.gz"
  ci_timed "ddev sanitize" ddev sanitize
  ddev sanitize --check
  ci_timed "export" ddev export-db --gzip --file=.ddev/db-dumps/database.sql.gz
  gzip -t .ddev/db-dumps/database.sql.gz
  # The old Production/Download_data made the folder of the site as root.
  [ -d "${INTERNAL_DIR}" ] || sudo mkdir -p "${INTERNAL_DIR}"
  [ -w "${INTERNAL_DIR}" ] || sudo chown "$(id -u):$(id -g)" "${INTERNAL_DIR}"
  publish_one .ddev/db-dumps/database.sql.gz "${INTERNAL_DIR}/db/database.sql.gz"
  publish_tree "${RAW}/files" "${INTERNAL_DIR}/tree/files"
  ls -l "${INTERNAL_DIR}/db"
  du -sh "${INTERNAL_DIR}/tree/files"
  echo "Published sanitised data of $(date '+%Y-%m-%d %H:%M') under ${INTERNAL_DIR}"
}

# The files go first, so they go even when the lock is not free.
clean() {
  rm -rf "${RAW}" .ddev/db-dumps/*.gz || true
  if [ ! -e "${MARK}" ]; then
    echo "The run removed its DDEV project: nothing left to clean."
    return 0
  fi
  ci_lock
  remove
}

case "${1:-}" in
  dump | run | clean) "$1" ;;
  *) echo "Usage: download-data.sh dump|run|clean" >&2; exit 2 ;;
esac
