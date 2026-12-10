#!/usr/bin/env bash
# Database backup of one Droopler site on the shared Hetzner account (yjmbfy@www563). Runs ON
# production: Production/backup feeds this file over SSH
# (`ssh ... bash -s -- <mode> <site> <min bytes> < backup-db.sh`), so nothing is installed there.
# The same file serves every Droopler site of the account: the site is an argument.
#
# Usage:  backup-db.sh nightly|predeploy <site> <min bytes>
#   nightly    ~/backups/<site>/DAY-<1..7>/database-DAY-<n>.sql.gz (a week of slots, each
#              overwritten after seven days) and last/database.sql.gz, a hard link to the newest
#   predeploy  ~/backups/<site>/predeploy/predeploy-<date>-<hhmmss>-<live version>.sql.gz, the
#              newest 3 kept: the dump a rollback of the next release restores
#
# ~/backups is outside public_html, so no web server path reaches it. Does not block the site:
# `drush sql:dump` runs mysqldump with --single-transaction and --quick, at the lowest CPU and
# IO priority. A dump replaces nothing before it is checked: a whole gzip, the closing line of
# mysqldump and a sane size. The account has no filesystem quota (the package limit lives in
# konsoleH), so the run prints the space all backups of the account take.
# Last line on success: BACKUP_FILE=<path>.
set -euo pipefail

MODE="${1:-}"
SITE="${2:-}"
MIN_BYTES="${3:-}"
case "${MODE}" in
  nightly | predeploy) ;;
  *) echo "E: usage: backup-db.sh nightly|predeploy <site> <min bytes>" >&2; exit 2 ;;
esac
[[ "${SITE}" =~ ^[a-z0-9.-]+$ ]] || { echo "E: bad site name '${SITE}'." >&2; exit 2; }
[[ "${MIN_BYTES}" =~ ^[0-9]+$ ]] || { echo "E: bad minimum size '${MIN_BYTES}'." >&2; exit 2; }

APP="${HOME}/public_html/${SITE}"
ROOT="${HOME}/backups/${SITE}"
# Cache bins, sessions and the log go in as structure only (a restore rebuilds them): the dump
# then does not swing with the cache.
STRUCTURE_ONLY='cache,cache_*,sessions,watchdog'
LOW=(nice -n 19)
command -v ionice > /dev/null && LOW+=(ionice -c2 -n7)

[ -x "${APP}/vendor/bin/drush" ] || { echo "E: no ${APP}/vendor/bin/drush." >&2; exit 1; }
VERSION="$(git -C "${APP}" describe --tags --always 2> /dev/null || echo unknown)"
if [ "${MODE}" = predeploy ]; then
  DIR="${ROOT}/predeploy"
  NAME="predeploy-$(date +%Y%m%d-%H%M%S)-${VERSION//[^A-Za-z0-9._-]/_}.sql.gz"
else
  DAY="$(date +%u)"
  DIR="${ROOT}/DAY-${DAY}"
  NAME="database-DAY-${DAY}.sql.gz"
fi
( umask 077; mkdir -p "${DIR}" "${ROOT}/last" )
chmod 700 "${HOME}/backups"

TMP="${DIR}/.${NAME}.part"
trap 'rm -f "${TMP}"' EXIT
echo "${SITE}, live version ${VERSION}: dumping to ${DIR}/${NAME}"
started=${SECONDS}
cd "${APP}"
"${LOW[@]}" vendor/bin/drush sql:dump --structure-tables-list="${STRUCTURE_ONLY}" --extra-dump="--no-tablespaces --quick" \
  | "${LOW[@]}" gzip -6 > "${TMP}"
echo "Dump written in $((SECONDS - started)) s, checking it"

gzip -t "${TMP}"
LAST_LINE="$(zcat "${TMP}" | tail -1)"
case "${LAST_LINE}" in
  "-- Dump completed"*) ;;
  *) echo "E: the dump is not complete, its last line: ${LAST_LINE}" >&2; exit 1 ;;
esac
SIZE="$(stat -c %s "${TMP}")"
[ "${SIZE}" -ge "${MIN_BYTES}" ] || { echo "E: the dump has only ${SIZE} bytes, expected at least ${MIN_BYTES}." >&2; exit 1; }
chmod 600 "${TMP}"
mv -f "${TMP}" "${DIR}/${NAME}"

if [ "${MODE}" = predeploy ]; then
  # shellcheck disable=SC2012  # names carry no newline
  ls -1t "${DIR}"/predeploy-*.sql.gz | tail -n +4 | xargs -r rm -f --
else
  # A hard link: the newest nightly under a fixed name, no second copy on the disk.
  ln -f "${DIR}/${NAME}" "${ROOT}/last/database.sql.gz"
fi

echo "OK: $(numfmt --to=iec "${SIZE}"), ${LAST_LINE}; ${SITE} backups $(du -sh "${ROOT}" | cut -f1), all backups of the account $(du -sh "${HOME}/backups" | cut -f1)"
echo "BACKUP_FILE=${DIR}/${NAME}"
