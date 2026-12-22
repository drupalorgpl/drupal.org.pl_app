#!/usr/bin/env bash
# Test environment build (Jenkins: Development/dev-a, dev-b; the workbench slots). The same
# file in every project: change it in tools/ddev-standard of client_team_hania and sync it.
#
# Builds the checkout of the workspace as the DDEV project <prefix>-<env> on the agent,
# on the sanitised production data. The environment stays up.
#
# Usage:  build-env.sh <env>          e.g. build-env.sh dev-a
# Env:    WORKSPACE                   job workspace (set by Jenkins)
#         BUILD_MODE=normal|full|skip normal: the data of the last full build back from its
#                                     snapshot, then code and deploy (ddev build-soft);
#                                     full: fresh sanitised data (ddev build), new snapshot;
#                                     skip: the checkout and a started DDEV, nothing else
#         CLOUDFLARE_API_TOKEN_DDEV   DNS-01 token for `ddev certbot-dns` (Jenkins credential)
#         HTPASSWD_FILE, or           basic auth of the site (Jenkins credential
#         BASIC_AUTH_USER and         <site>-dev-htpasswd or <site>-basic-auth, when the
#         BASIC_AUTH_PASSWORD         project has one). Unset: no basic auth
#         ADMIN_PASSWORD              password of user 1 after a build (Jenkins
#                                     credential <site>-admin-password, when the
#                                     project has one). Unset: the password of the data
set -euo pipefail

BUILD_LETTER="${1:?Usage: build-env.sh <env, e.g. dev-a>}"
BUILD_MODE="${BUILD_MODE:-normal}"
SNAPSHOT="jenkins-ci"
# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
NAME=$(ci_ddev_name "${BUILD_LETTER}")

case "${BUILD_MODE}" in
  normal|full|skip) ;;
  *) echo "BUILD_MODE is normal, full or skip, not ${BUILD_MODE}"; exit 2 ;;
esac

cd "${WORKSPACE}/${CI_SUBDIR}"
echo "=== ${NAME}: BUILD_MODE=${BUILD_MODE} ==="
priority=build
[[ "${BUILD_LETTER}" != workbench-* ]] || priority=workbench
ci_lock "${CI_LOCK_PRIORITY:-${priority}}" "${BUILD_LETTER}"
started=${SECONDS}
std_step "DDEV config" ci_ddev_config "${NAME}"
ci_drupal_env "${BUILD_LETTER}"
# A slot of the bot tests with the variables of the nightly tests.
[[ "${BUILD_LETTER}" != workbench-* ]] || ci_tests_env
ci_basic_auth
std_step "certificate" ci_certificate "${NAME}"
ci_composer_patches check
std_step "ddev start" ci_ddev_start "${NAME}"

snapshots=$(ddev snapshot --list 2>&1 || true)
if [ "${BUILD_MODE}" = normal ] && [[ "${snapshots}" != *"${SNAPSHOT}"* ]]; then
  echo "No snapshot ${SNAPSHOT} yet: this build is a full one."
  BUILD_MODE=full
fi
if [ "${BUILD_MODE}" = normal ] && [ ! -f .ddev/commands/host/build-soft ]; then
  echo "This checkout has no ddev build-soft: this build is a full one."
  BUILD_MODE=full
fi

case "${BUILD_MODE}" in
  full)
    ci_link_dumps
    std_step "ddev build" ddev build
    ci_drop_dumps
    ci_composer_patches stamp
    ddev snapshot --cleanup --name="${SNAPSHOT}" --yes > /dev/null 2>&1 || true
    std_step "snapshot" ddev snapshot --name="${SNAPSHOT}"
    ;;
  normal)
    std_step "snapshot restore" ddev snapshot restore "${SNAPSHOT}"
    # DDEV leaves the unpacked snapshot in the container (ddev/ddev#7936), 4 GB a project.
    ddev exec -s db "rm -rf /var/tmp/${SNAPSHOT}-*"
    std_step "ddev build-soft" ddev build-soft
    ci_composer_patches stamp
    ;;
  skip)
    echo "Skip: DDEV runs on the checkout, nothing was built."
    ;;
esac
# After every build: the snapshot of a normal build may be older than the credential.
[ "${BUILD_MODE}" = skip ] || ci_admin_password

echo "Site: https://${NAME}.${AGENT_HOST}"
ci_fix_permissions
echo "[time] whole build after the lock: $((SECONDS - started)) s"
