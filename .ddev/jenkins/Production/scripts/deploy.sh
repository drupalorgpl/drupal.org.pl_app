#!/usr/bin/env bash
# Production deploy of a tag of one Droopler site on the shared Hetzner account (yjmbfy@www563),
# one step per call. Runs ON production: Production/deploy feeds this file over SSH
# (`ssh ... bash -s -- <step> <site> [<tag>] < deploy.sh`), so nothing is installed there.
# The steps are those of docs/deploy.md.
#
# Usage:  deploy.sh check <site> <tag>     read-only: clean working tree, the tag exists and is
#                                          on master, composer, patch, config sync dir; prints
#                                          LIVE_VERSION=<version> and FIRST_SWITCH=yes|no
#         deploy.sh maintenance-on <site>  drush state system.maintenance_mode 1
#         deploy.sh code <site> <tag>      git checkout of the tag (detached); the first switch
#                                          from a build artifact commit keeps vendor/core on disk
#         deploy.sh composer <site>        composer install --no-dev --optimize-autoloader
#         deploy.sh drupal <site>          drush deploy (updb, cim, cr, deploy hooks)
#         deploy.sh maintenance-off <site>
#         deploy.sh status <site>          drush config:status and git status; prints
#                                          CONFIG_STATUS=clean|<n> items, CONFIG_EQUIVALENT=none|<n> items
#                                          (config that only differs in order, type or ''/null;
#                                          `= <name> <reason>` lines), TREE=clean|dirty
set -euo pipefail

STEP="${1:-}"
SITE="${2:-}"
TAG="${3:-}"

fail() { echo "E: $*" >&2; exit 1; }
[[ "${SITE}" =~ ^[a-z0-9.-]+$ ]] || fail "usage: deploy.sh <step> <site> [<tag>]"
APP="${HOME}/public_html/${SITE}"
REPO="git@github.com:drupalorgpl/drupal.org.pl_app.git"

# </dev/null: this script itself arrives on stdin (bash -s); a command that reads stdin
# (drush sql:query does) would swallow the rest of it.
drush() { vendor/bin/drush "$@" < /dev/null; }
# Composer 2.11 of the account (the system one, 2.5, is too old for Drupal 11); the host has
# allow_url_fopen off, composer needs it for its own downloads.
composer() { php -d allow_url_fopen=On "${HOME}/bin/composer" "$@" < /dev/null; }

# GitHub over SSH with the deployment key of the account (a read-only deploy key of the
# repository) and pinned host keys (https://api.github.com/meta).
KNOWN="$(mktemp)"
HELPERS="$(mktemp -d)"
trap 'rm -rf "${KNOWN}" "${HELPERS}"' EXIT
cat > "${KNOWN}" << 'KEYS'
github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl
github.com ecdsa-sha2-nistp256 AAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlzdHAyNTYAAABBBEmKSENjQEezOmxkZMy7opKgwFB9nkt5YRrYMjNuG5N87uRgg6CLrbo5wAdT/y6v0mKV0U2w0WZ2YB/++Tpockg=
github.com ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABgQCj7ndNxQowgcQnjshcLrqPEiiphnt+VTTvDP6mHBL9j1aNUkY4Ue1gvwnGLVlOhGeYrnZaMgRK6+PKCUXaDbC7qtbW8gIkhL7aGCsOr/C56SJMy/BCZfxd1nWzAOxSDPgVsmerOBYfNqltV9/hWCqBywINIR+5dIg6JTJ72pcEpEjcYgXkE2YEFXV1JHnsKgbLWNlhScqb2UmyRkQyytRLtL+38TGxkxCflmO+5Z8CSSNY7GidjMIZ7Q4zMjA2n1nGrlTDkzwDCsw+wqFPGQA179cnfGWOWRVruj16z6XyvxvjJwbz0wQZ75XK5tKSb7FNyeIEs4TT4jk+S4dhPeAUC5y+bDYirYgM4GC7uEnztnZyaVWQ7B381AK4Qdrwt51ZqExKbQpTUNn+EjqoTwvqNj4kqx5QUCI0ThS/YkOxJCXmPUWZbhjpCg56i+2aB6CmK2JGhn57K5mj0MNdBXA4/WnwH6XoPWJzK5Nyu2zB3nAZp+S5hpQs+p1vN1/wsjk=
KEYS
export GIT_SSH_COMMAND="ssh -i ${HOME}/.ssh/id_deployment -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile=${KNOWN}"

need_tag() { [ -n "${TAG}" ] || fail "usage: deploy.sh ${STEP} <site> <tag>"; }
# A checkout of a build artifact commit (the old a2_cpanel_deploy branch, tags like 26.11.25) tracks vendor and core.
artifact() { git ls-files --error-unmatch vendor/autoload.php > /dev/null 2>&1; }

cd "${APP}"

case "${STEP}" in
  check)
    need_tag
    # Local edits on production would be lost or block the checkout.
    dirty="$(git status --porcelain)"
    if [ -n "${dirty}" ]; then
      echo "${dirty}" >&2
      fail "the working tree on production is not clean: commit the change to the repo or remove it first."
    fi
    git fetch --quiet --tags "${REPO}" master
    git rev-parse -q --verify "refs/tags/${TAG}^{commit}" > /dev/null \
      || fail "${TAG} is not a tag. Production takes a tag only."
    git merge-base --is-ancestor "refs/tags/${TAG}^{commit}" FETCH_HEAD \
      || fail "the tag ${TAG} is not on master."
    [ -x "${HOME}/bin/composer" ] || fail "no ${HOME}/bin/composer (docs/operations.md)."
    # composer-patches applies patches/* with the patch binary.
    command -v patch > /dev/null || fail "patch is not installed: composer cannot apply patches/*."
    sync="$(drush php:eval 'echo \Drupal\Core\Site\Settings::get("config_sync_directory");' 2> /dev/null)"
    [ -f "web/${sync}/system.site.yml" ] || [ -f "${sync}/system.site.yml" ] \
      || fail "the config sync directory '${sync}' of settings.php holds no system.site.yml."
    live="$(git describe --tags --always)"
    first=no
    artifact && first=yes
    echo "PHP $(php -r 'echo PHP_VERSION;'), $(composer --version 2> /dev/null | head -1), config sync ${sync}"
    echo "Live: ${live}, deploying: ${TAG}$( [ "${first}" = yes ] && echo ', first switch from the build artifact')"
    echo "LIVE_VERSION=${live}"
    echo "FIRST_SWITCH=${first}"
    ;;
  maintenance-on)
    # No cache rebuild: the maintenance check runs on every uncached request; anonymous visitors
    # may get pages from the page cache meanwhile, which is fine. drush deploy rebuilds later.
    drush state:set system.maintenance_mode 1 --input-format=integer
    ;;
  code)
    need_tag
    git fetch --quiet --tags "${REPO}" master
    first=no
    if artifact; then
      # The first switch: the artifact commit tracks vendor, core and settings.php, the tag of
      # master does not. Emptying the index first keeps them on disk as ignored files, so the
      # site and drush keep running until composer install replaces vendor and core.
      echo "First switch from the build artifact: the index is emptied, the files stay."
      git rm -r -q --cached .
      first=yes
    fi
    git -c advice.detachedHead=false checkout -f "refs/tags/${TAG}"
    if [ "${first}" = yes ]; then
      # What only the artifact tracked and no rule of master ignores (old .ddev commands,
      # .editorconfig, .gitkeep files). Not -x: ignored files (vendor, core, settings, the
      # public files) stay. check refused a dirty tree, so nothing else is untracked here.
      git clean -fd
      # Ignored leftovers of the artifact that master never writes: the scaffold files
      # file-mapping of composer.json turns off (README, example, lint files) and old sourcemaps
      # of the custom code (served publicly). vendor, core, settings and files are untouched.
      # shellcheck disable=SC2016  # PHP code, nothing for the shell to expand
      php -r '$c = json_decode(file_get_contents("composer.json"), true);
        foreach ($c["extra"]["drupal-scaffold"]["file-mapping"] ?? [] as $k => $v) {
          if ($v === false) { echo str_replace(["[web-root]", "[project-root]"], ["web", "."], $k), "\n"; }
        }' | while read -r path; do
        if [ -e "${path}" ]; then rm -fv -- "${path}"; fi
      done
      find web/themes/custom web/modules/custom -name '*.map' -print -delete 2> /dev/null || true
    fi
    git remote set-url origin "${REPO}"
    echo "Checked out $(git describe --tags --always)"
    ;;
  composer)
    composer install --no-dev --optimize-autoloader --no-interaction --no-progress
    ;;
  drupal)
    drush deploy -y
    ;;
  maintenance-off)
    # No cache rebuild: drush deploy rebuilt and prewarmed the caches; the 503 maintenance page
    # is never stored in the page cache.
    drush state:set system.maintenance_mode 0 --input-format=integer
    ;;
  status)
    # Right after cim: anything listed here is config the import could not apply.
    items="$(drush config:status --format=list 2> /dev/null || true)"
    # Items that differ only in key order, value type or ''/null of a string key are equivalent
    # (config-equivalent.php, same sides as config:status). They leave the drift list and are
    # printed after CONFIG_STATUS, never between the names and that line (the parser of the
    # release tool reads the N lines right above it). A failed script keeps every item as drift.
    equivalent=""
    warning=""
    if [ -n "${items}" ]; then
      # The script comes from the job (EQUIVALENT_PHP, base64), not from the deployed tag, which
      # may be older than this job.
      echo "${EQUIVALENT_PHP:-}" | base64 -d > "${HELPERS}/config-equivalent.php" || true
      # shellcheck disable=SC2086  # item names have no spaces; one argument each
      if out="$(drush php:script "${HELPERS}/config-equivalent.php" -- ${items} 2> /dev/null)" \
        && [ "$(echo "${out}" | tail -n 1)" = "CONFIG_EQUIVALENT_DONE" ]; then
        equivalent="$(echo "${out}" | grep -E '^= [A-Za-z0-9_][A-Za-z0-9_.:-]* (order|type|empty)(,(order|type|empty))*$' || true)"
      else
        warning="W: config-equivalent.php failed: every item above stays drift"
      fi
    fi
    drift="${items}"
    if [ -n "${equivalent}" ]; then
      # Only names config:status listed count as equivalent.
      equivalent="$(echo "${equivalent}" | while read -r mark name reason; do
        if grep -qxF -- "${name}" <<< "${items}"; then echo "${mark} ${name} ${reason}"; fi
      done)"
    fi
    if [ -n "${equivalent}" ]; then
      drift="$(echo "${items}" | grep -vxF -f <(echo "${equivalent}" | cut -d' ' -f2) || true)"
    fi
    if [ -z "${drift}" ]; then
      echo "CONFIG_STATUS=clean"
    else
      echo "${drift}"
      echo "CONFIG_STATUS=$(echo "${drift}" | wc -l | tr -d " ") items"
    fi
    if [ -z "${equivalent}" ]; then
      echo "CONFIG_EQUIVALENT=none"
    else
      echo "${equivalent}"
      echo "CONFIG_EQUIVALENT=$(echo "${equivalent}" | wc -l | tr -d " ") items"
    fi
    if [ -n "${warning}" ]; then echo "${warning}"; fi
    # Files left from the build artifact that the tag does not track and no rule ignores.
    tree="$(git status --porcelain)"
    if [ -z "${tree}" ]; then echo "TREE=clean"; else echo "${tree}" | head -50; echo "TREE=dirty"; fi
    ;;
  *)
    fail "usage: deploy.sh check|maintenance-on|code|composer|drupal|maintenance-off|status <site> [<tag>]"
    ;;
esac
