#!/usr/bin/env bash
# Nightly tests (Jenkins: Development/tests). The same file in every project: change it in
# tools/ddev-standard of client_team_hania and sync it.
#
# Builds the checkout of the workspace as the DDEV project <prefix>-tests on the sanitised
# production data and runs `ddev tests` of the project (with --full when the project has it). JUnit reports land in
# tmp/jenkins-junit,
# the checks of the bot in tmp/jenkins-checks, both as the baseline of the commit in
# <data dir>/baseline/<commit> for the bot and the update tool.
# Exit code of `ddev tests`: 0 green, 1 a test failed, 2 a part could not run. The DDEV
# project is deleted when the script ends, under the same agent lock.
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
# Under the same lock: the project keeps neither its memory nor its database volume, 4 GB,
# until the next night builds it again from the dump.
trap 'ddev delete --omit-snapshot --yes || true; ci_fix_permissions || true' EXIT
set -e
std_step "DDEV config" ci_ddev_config "${NAME}"
ci_tests_env
std_step "certificate" ci_certificate "${NAME}"
std_step "ddev start" ddev start
ci_link_dumps
# The site keeps its image style derivatives between nights (restore-files): generated
# files, but making them again cost every run ~20 min.
STD_KEEP_STYLES=1 std_step "ddev build" ddev build
ci_drop_dumps
set +e

# The checks of the bot, then the tests: the bot takes both for the base of a ticket.
ci_run_checks
rm -rf tmp/jenkins-junit
# The nightly runs everything: a project whose `ddev tests` has a shorter gate (--full) and
# a selection says so in the command; a project without --full has only the one scope.
full=()
grep -qs -- '--full' .ddev/commands/host/tests .ddev/commands/web/tests && full=(--full)
ddev tests --junit tmp/jenkins-junit ${full[@]+"${full[@]}"}
# DDEV turns every non-zero exit of a custom command into 1: the real one is in the file.
code=$(cat tmp/jenkins-junit/exit-code 2>/dev/null || echo 2)
echo "ddev tests: ${code}"
ci_publish_baseline
exit "${code}"
