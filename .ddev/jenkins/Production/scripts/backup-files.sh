#!/usr/bin/env bash
# Copy of the public files of one Droopler site on the shared Hetzner account. Runs ON
# production: Production/backup feeds this file over SSH
# (`ssh ... bash -s -- <site> <min files> < backup-files.sh`), so nothing is installed there.
#
# Mirrors web/sites/default/files into ~/backups/<site>/files/ with rsync: only changed files are
# copied, a file deleted on the site is deleted in the copy at the next run (the copy is the
# state of the last run, one copy only: the account's space is shared by every Droopler site).
# Left out: what Drupal makes again (image styles, CSS/JS aggregates, the Twig cache, sitemaps).
# Last line on success: FILES_BACKUP=<path>.
set -euo pipefail

SITE="${1:-}"
MIN_FILES="${2:-}"
[[ "${SITE}" =~ ^[a-z0-9.-]+$ ]] || { echo "E: usage: backup-files.sh <site> <min files>" >&2; exit 2; }
[[ "${MIN_FILES}" =~ ^[0-9]+$ ]] || { echo "E: bad minimum file count '${MIN_FILES}'." >&2; exit 2; }

SRC="${HOME}/public_html/${SITE}/web/sites/default/files"
DST="${HOME}/backups/${SITE}/files"
EXCLUDES=(/styles/ /css/ /js/ /php/ /xmlsitemap/)
LOW=(nice -n 19)
command -v ionice > /dev/null && LOW+=(ionice -c2 -n7)

command -v rsync > /dev/null || { echo "E: rsync is not installed on production." >&2; exit 1; }
[ -d "${SRC}" ] || { echo "E: no files folder ${SRC}." >&2; exit 1; }
( umask 077; mkdir -p "${DST}" )
chmod 700 "${HOME}/backups"

args=()
for dir in "${EXCLUDES[@]}"; do args+=(--exclude "${dir}"); done

echo "Copying ${SRC} to ${DST}"
started=${SECONDS}
"${LOW[@]}" rsync -a --delete --delete-excluded "${args[@]}" "${SRC}/" "${DST}/"
COUNT="$(find "${DST}" -type f | wc -l)"
[ "${COUNT}" -ge "${MIN_FILES}" ] || { echo "E: the copy has only ${COUNT} files, expected at least ${MIN_FILES}." >&2; exit 1; }

echo "OK: ${COUNT} files, $(du -sh "${DST}" | cut -f1) in $((SECONDS - started)) s; all backups of the account $(du -sh "${HOME}/backups" | cut -f1)"
echo "FILES_BACKUP=${DST}"
