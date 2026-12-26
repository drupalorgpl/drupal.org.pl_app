#!/usr/bin/env bash
# Nightly tests (Jenkins: Development/tests), one stage per step. The same file in every
# project: change it in tools/ddev-standard of client_team_hania and sync it.
#
# Usage: tests.sh build      build the checkout as <prefix>-tests (stage Build)
#        tests.sh run        the checks of the bot and `ddev tests` (stage Tests)
#        tests.sh teardown   delete <prefix>-tests (post section, after any result)
#
# `build` builds the checkout of the workspace as the DDEV project <prefix>-tests on the
# sanitised production data. `run` runs `ddev tests` of the project (with --full when the
# project has it). JUnit reports land in tmp/jenkins-junit, the checks of the bot in
# tmp/jenkins-checks, both as the baseline of the commit in <data dir>/baseline/<commit> for
# the bot and the update tool. Exit code of `run`, that of `ddev tests`: 0 green, 1 a test
# failed, 2 a part could not run. The agent lock `build` takes stays held through `run` to
# the end of `teardown` (ci_lock_keep of lib.sh): no other job builds between the stages.
#
# Env:    WORKSPACE                   job workspace (set by Jenkins)
#         CLOUDFLARE_API_TOKEN_DDEV   DNS-01 token for `ddev certbot-dns` (Jenkins credential)
#         STD_CHECKS_SERIAL           1: the checks of the bot run before the tests, not beside them
#                                     (default on an agent with 4 CPUs or more: beside)
#         TESTS_ENV_FILE              NAME=value lines for the web container (Jenkins
#                                     credential <site>-tests-env, when the project has one)
set -uo pipefail

# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
NAME=$(ci_ddev_name tests)
HOLD=$(ci_hold_file "${NAME}")

cd "${WORKSPACE}/${CI_SUBDIR}" || exit 2

case "${1:-}" in
  build)
    # A keeper still running is of a build before whose post section never ran: the job
    # runs one build at a time.
    ci_lock_release "${HOLD}"
    ci_lock_keep tests "${HOLD}"
    set -e
    # The workspace keeps tmp/: a build that fails must not publish the reports of the last run.
    rm -rf tmp/jenkins-junit tmp/jenkins-checks
    std_step "DDEV config" ci_ddev_config "${NAME}"
    ci_tests_env
    std_step "certificate" ci_certificate "${NAME}"
    ci_composer_patches check
    std_step "ddev start" ddev start
    ci_link_dumps
    # The site keeps its image style derivatives between nights (restore-files): generated
    # files, but making them again cost every run ~20 min.
    built=${SECONDS}
    STD_KEEP_STYLES=1 std_step "ddev build" ddev build
    # The release tool reads this line. A build command from before the standard, also that
    # of an older tag, does not print it. `set -e` stops a failed build above.
    grep -qs std_begin .ddev/commands/host/build \
      || echo "ddev build: exit 0 after $((SECONDS - built)) s"
    ci_drop_dumps
    ci_composer_patches stamp
    ;;
  run)
    if ! ci_lock_held "${HOLD}"; then
      echo "W: the agent lock of the Build stage is gone: taken again, another job may have run since." >&2
    fi
    ci_lock_keep tests "${HOLD}"
    # The checks of the bot run beside the tests (the bot takes both for the base of a
    # ticket); a small agent runs them first (STD_CHECKS_SERIAL, ci_checks_serial of lib.sh).
    ci_checks_start
    rm -rf tmp/jenkins-junit
    # The nightly runs everything: a project whose `ddev tests` has a shorter gate (--full)
    # and a selection says so in the command; a project without --full has only the one scope.
    full=()
    grep -qs -- '--full' .ddev/commands/host/tests .ddev/commands/web/tests && full=(--full)
    ddev tests --junit tmp/jenkins-junit ${full[@]+"${full[@]}"}
    # DDEV turns every non-zero exit of a custom command into 1: the real one is in the file.
    code=$(cat tmp/jenkins-junit/exit-code 2> /dev/null || echo 2)
    echo "ddev tests: ${code}"
    # Every sitemap URL of the built site answers 200, and no header / footer page a 5xx,
    # one JUnit case per URL (ddev warm-prod --local). The worse exit code of the two wins.
    # A checkout without the command (a production tip before its first sync, a tag
    # of it) skips the check: the tag tests of such a release stay green.
    warm=0
    if [ -f .ddev/commands/host/warm-prod ]; then
      ddev warm-prod --local --junit tmp/jenkins-junit/warm/warm.xml || warm=$?
      echo "ddev warm-prod --local: ${warm}"
    else
      echo "ddev warm-prod --local: skipped, this checkout has no .ddev/commands/host/warm-prod"
    fi
    [ "${warm}" -gt "${code}" ] && code="${warm}"
    # The baseline holds the checks: wait for the last of them.
    ci_checks_wait
    ci_publish_baseline
    exit "${code}"
    ;;
  teardown)
    # Under the same lock: the project keeps neither its memory nor its database volume,
    # 4 GB, until the next night builds it again from the dump. Without the keeper (the
    # build stopped before it, or it was lost) the lock is taken again only for a project
    # left to delete.
    if ! ci_lock_held "${HOLD}"; then
      if ! ddev describe "${NAME}" > /dev/null 2>&1; then
        ci_fix_permissions || true
        exit 0
      fi
      ci_lock tests
    fi
    ddev delete --omit-snapshot --yes "${NAME}" || true
    ci_fix_permissions || true
    ci_lock_release "${HOLD}"
    ;;
  *)
    std_stop "usage: tests.sh build | run | teardown"
    ;;
esac
