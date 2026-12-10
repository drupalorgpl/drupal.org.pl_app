#!/usr/bin/env bash
# Configuration export of one Droopler site on the shared Hetzner account. Runs ON production:
# Production/config-export feeds this file over SSH
# (`ssh ... bash -s -- <site> < config-export.sh > config.tar.gz`), so nothing is installed there.
# `drush config:export` writes into a private temporary folder; the archive (one folder,
# config-export/) goes to stdout and the folder is removed. Read-only for the site: cex reads
# the active config, it changes nothing. Messages go to stderr.
set -euo pipefail

SITE="${1:-}"
[[ "${SITE}" =~ ^[a-z0-9.-]+$ ]] || { echo "E: usage: config-export.sh <site>" >&2; exit 2; }
APP="${HOME}/public_html/${SITE}"

TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT
chmod 700 "${TMP}"

cd "${APP}"
echo "${SITE}, live version $(git describe --tags --always 2> /dev/null || echo unknown): exporting the config" >&2
nice -n 19 vendor/bin/drush config:export --destination="${TMP}/config-export" -y >&2
count="$(find "${TMP}/config-export" -name '*.yml' | wc -l)"
echo "Exported ${count} config files" >&2
tar -C "${TMP}" -czf - config-export
