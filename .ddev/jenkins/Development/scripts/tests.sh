#!/usr/bin/env bash
# Nightly tests (Jenkins: Development/tests). The same file in every project: change it in
# tools/ddev-standard of client_team_hania and sync it.
#
# Builds the checkout of the workspace as the DDEV project <prefix>-tests on the sanitised
# production data and runs `ddev tests` of the project (with --full when the project has it). JUnit reports land in
# tmp/jenkins-junit, and with the commit they ran on in <data dir>/tests for the update tool.
# Exit code of `ddev tests`: 0 green, 1 a test failed, 2 a part could not run. DDEV is
# stopped when the script ends, under the same agent lock.
#
# Env:    WORKSPACE                   job workspace (set by Jenkins)
#         CLOUDFLARE_API_TOKEN_DDEV   DNS-01 token for `ddev certbot-dns` (Jenkins credential)
#         TESTS_ENV_FILE              NAME=value lines for the web container (Jenkins
#                                     credential <site>-tests-env, when the project has one)
set -uo pipefail

# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
NAME=$(ci_ddev_name tests)

cd "${WORKSPACE}/${CI_SUBDIR}" || exit 2
ci_lock tests
# Under the same lock: the project does not keep its memory while the next job builds.
trap 'ddev stop || true; ci_fix_permissions || true' EXIT
set -e
ci_timed "DDEV config" ci_ddev_config "${NAME}"
ci_tests_env
ci_timed "certificate" ci_certificate "${NAME}"
ci_timed "ddev start" ddev start
ci_link_dumps
ci_timed "ddev build" ddev build
ci_drop_dumps
set +e

rm -rf tmp/jenkins-junit
# The nightly runs everything: a project whose `ddev tests` has a shorter gate (--full) and
# a selection says so in the command; a project without --full has only the one scope.
full=()
grep -qs -- '--full' .ddev/commands/host/tests .ddev/commands/web/tests && full=(--full)
ddev tests --junit tmp/jenkins-junit ${full[@]+"${full[@]}"}
# DDEV turns every non-zero exit of a custom command into 1: the real one is in the file.
code=$(cat tmp/jenkins-junit/exit-code 2>/dev/null || echo 2)
echo "ddev tests: ${code}"
ci_publish_tests
exit "${code}"
