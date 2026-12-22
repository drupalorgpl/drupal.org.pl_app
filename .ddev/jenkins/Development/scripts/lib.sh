# shellcheck shell=bash
# The shared helpers of the Jenkins jobs of Development/. Sourced, not run. The same file in
# every project: change it in tools/ddev-standard of client_team_hania and sync it. Every
# function works in the current directory, the checkout of the code the job builds. No
# secrets here: a job hands a credential over in the environment (withCredentials).
#
# The values of the project come from project.toml through common/lib.sh of the DDEV
# commands, which sits in the same checkout as this file.

CI_SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../commands/common/lib.sh
source "${CI_SCRIPTS}/../../../commands/common/lib.sh"

# shellcheck disable=SC2034  # read by the scripts that source this file
BUILD_SITE="${STD_SITE}"
BUILD_PREFIX="$(std_toml prefix)"
[ -n "${BUILD_PREFIX}" ] || std_stop "${STD_PROJECT_FILE} must set prefix."
# shellcheck disable=SC2034
CERT_EMAIL="devops@droptica.com"
AGENT_HOST="$(cat /etc/hostname 2> /dev/null || true)"
# The folder of .ddev under the repository, such as app/, empty where it is the root. The
# checkout of the job scripts has the layout of the workspace, so a script runs in
# "${WORKSPACE}/${CI_SUBDIR}".
# shellcheck disable=SC2034  # read by the scripts that source this file
CI_SUBDIR="$(git -C "$(dirname "${STD_PROJECT_FILE}")" rev-parse --show-prefix 2> /dev/null || true)"
# The shared data of the agent: a folder per project, and one lock for all of them.
INTERNAL_ROOT="/opt/internal"
# shellcheck disable=SC2034  # read by download-data.sh of the project
INTERNAL_DIR="${INTERNAL_ROOT}/${BUILD_SITE}"
AGENT_LOCK="${AGENT_LOCK:-${INTERNAL_ROOT}/.agent.lock}"

# One heavy job at a time. The queue helper takes the flock on the shell's descriptor,
# so it stays held through the shell's exit traps. Project-owned download-data calls
# ci_lock without arguments. Other jobs name their priority and can name their build.
ci_lock() {
  local priority="${1:-download-data}"
  exec 9>>"${AGENT_LOCK}" || exit 2
  python3 -I "${CI_SCRIPTS}/agent_lock.py" "${AGENT_LOCK}" "${priority}" \
    "${JOB_NAME:-${BUILD_SITE}/${2:-${priority}}}" 9 || exit 2
  echo "Agent lock taken."
}

# The lock of a job of several stages. Jenkins ends the shell of each `sh` step, and with
# it the flock of ci_lock, so a later stage could find the agent taken by a job of higher
# priority. ci_lock_keep takes the lock once and hands its descriptor to a keeper process
# that holds it while the hold file names it: the stages after it find the lock held, and
# the last step of the job (ci_lock_release) lets it go. The keeper leaves the process tree
# of the step (JENKINS_NODE_COOKIE) and ends by itself after CI_HOLD_SECONDS, the timeout
# of the job, in case the job never released it. Removing the hold file releases it by hand.
CI_HOLD_SECONDS="${CI_HOLD_SECONDS:-18000}"

# Usage: ci_hold_file <name>
ci_hold_file() {
  echo "${AGENT_LOCK}.hold-$1"
}

# Whether the keeper the hold file names still runs.
# Usage: ci_lock_held <hold file>
ci_lock_held() {
  local pid
  pid="$(cat "$1" 2> /dev/null)" || return 1
  [[ "${pid}" =~ ^[0-9]+$ ]] && kill -0 "${pid}" 2> /dev/null || return 1
  # A reused process id is not the keeper.
  [ ! -r "/proc/${pid}/cmdline" ] || grep -qa agent-lock-keeper "/proc/${pid}/cmdline"
}

# Takes the lock for the steps of a job and keeps it after the shell ends; a step that finds
# it held already goes on under it.
# Usage: ci_lock_keep <priority> <hold file>
ci_lock_keep() {
  local priority="$1" hold="$2" detach=() pid="" _
  if ci_lock_held "${hold}"; then
    echo "Agent lock kept by process $(cat "${hold}") since the first stage."
    return 0
  fi
  ci_lock "${priority}"
  rm -f "${hold}"
  command -v setsid > /dev/null && detach=(setsid)
  # shellcheck disable=SC2016 # the keeper expands its own variables
  JENKINS_NODE_COOKIE=dontKillMe BUILD_ID=dontKillMe ${detach[@]+"${detach[@]}"} bash -c '
    echo "$$" > "$1"
    end=$((SECONDS + $2))
    while [ "$(cat "$1" 2> /dev/null)" = "$$" ] && [ "${SECONDS}" -lt "${end}" ]; do
      sleep 5 9>&-
    done' agent-lock-keeper "${hold}" "${CI_HOLD_SECONDS}" < /dev/null > /dev/null 2>&1 &
  for _ in $(seq 100); do
    ci_lock_held "${hold}" && pid="$(cat "${hold}")" && break
    sleep 0.1
  done
  [ -n "${pid}" ] || std_stop "The keeper of the agent lock did not start."
  # Waiters log the holder: the keeper, not this shell, which ends with the step.
  python3 -I - "${CI_SCRIPTS}" "${AGENT_LOCK}" "${JOB_NAME:-${BUILD_SITE}/${priority}}" "${pid}" << 'PY' || true
import sys
from contextlib import suppress
from pathlib import Path

sys.path.insert(0, sys.argv[1])
import agent_lock

with suppress(BlockingIOError), agent_lock.Queue(Path(sys.argv[2])).state() as state:
    state["holder"] = agent_lock.identity(sys.argv[3], int(sys.argv[4]))
PY
  echo "Agent lock kept by process ${pid} until the job releases it."
}

# Ends the keeper of ci_lock_keep, which lets the lock go. Nothing to do without one.
# Usage: ci_lock_release <hold file>
ci_lock_release() {
  local hold="$1" pid _
  if ! ci_lock_held "${hold}"; then
    rm -f "${hold}"
    return 0
  fi
  pid="$(cat "${hold}")"
  rm -f "${hold}"
  kill "${pid}" 2> /dev/null || true
  for _ in $(seq 50); do
    kill -0 "${pid}" 2> /dev/null || break
    sleep 0.1
  done
  echo "Agent lock of process ${pid} released."
}

# DDEV project name of a job: <prefix>-<job>, e.g. 1008736-dev-a.
# Usage: ci_ddev_name <job>
ci_ddev_name() {
  echo "${BUILD_PREFIX}-$1"
}

# Workspace owned by the agent user again (containers may leave root-owned files).
ci_fix_permissions() {
  sudo chmod -R +w "${WORKSPACE}"
  sudo chown -R dropadmin:dropadmin "${WORKSPACE}"
}

# The sanitised production data Development/download-data published, where ddev build reads it.
# On this server `ddev download-data` links it: a build needs no second copy of it.
ci_link_dumps() {
  ddev download-data
}

# The links go after the build, so nothing run in the workspace later writes through them.
ci_drop_dumps() {
  local tree name
  rm -f .ddev/db-dumps/database.sql.gz
  for tree in "${STD_TREES[@]}"; do
    name="${tree#*:}"
    rm -f ".ddev/file-dumps/${name%%:*}"
  done
}

# The baseline of the commit the nightly tests ran on, in <data dir>/baseline/<commit>: the
# report of the tests (tmp/jenkins-junit) as tests/, the output and exit code of each check of
# the bot (tmp/jenkins-checks) as checks/, and checks.json, the checks as they ran. The bot
# and the update tool of client_team_hania take it in place of their own run on the base of
# a ticket or an update on the same commit. A folder made beside it replaces the old one, so
# a reader never sees half of it. The newest BASELINES stay. A failure here fails no job.
BASELINES=6
ci_publish_baseline() {
  local root="${STD_DATA_DIR}/baseline" commit new
  [ -d tmp/jenkins-junit ] || return 0
  commit="$(git -C "${STD_APP_DIR}" rev-parse HEAD)" || return 0
  if mkdir -p "${root}" && new="$(mktemp -d "${root}/.new.XXXXXX")" \
    && cp -R tmp/jenkins-junit "${new}/tests" \
    && { [ ! -d tmp/jenkins-checks ] || cp -R tmp/jenkins-checks "${new}/checks"; } \
    && cp "${CI_SCRIPTS}/checks.json" "${new}/checks.json" \
    && chmod -R a+rX "${new}" && rm -rf "${root:?}/${commit}" && mv "${new}" "${root}/${commit}"; then
    echo "Baseline of ${commit} published in ${root}."
    # shellcheck disable=SC2012 # names are commits, plain hex
    ls -1t "${root}" | tail -n +$((BASELINES + 1)) | while IFS= read -r old; do rm -rf "${root:?}/${old}"; done
    return 0
  fi
  [ -z "${new:-}" ] || rm -rf "${new}"
  echo "W: the baseline was not published." >&2
}

# The checks of the bot (checks.json) on the checkout, into tmp/jenkins-checks.
ci_run_checks() {
  rm -rf tmp/jenkins-checks
  python3 -I "${CI_SCRIPTS}/run-checks.py" "${CI_SCRIPTS}/checks.json" tmp/jenkins-checks || true
}

# The checks run beside the tests (ci_checks_start .. ci_checks_wait) unless the agent is
# small: STD_CHECKS_SERIAL=1 in the environment of the job, or fewer than 4 CPUs, runs them
# first and alone, as before. STD_CHECKS_SERIAL=0 forces the concurrent run.
ci_checks_serial() {
  case "${STD_CHECKS_SERIAL:-}" in
    1) return 0 ;;
    0) return 1 ;;
  esac
  [ "$(nproc 2> /dev/null || echo 4)" -lt 4 ]
}

# Starts the checks in the background, their console output buffered in
# tmp/jenkins-checks.log (ci_checks_wait prints it in one piece, so it never mixes with
# the output of the tests). Serial agent: runs them now and returns when they are done.
ci_checks_start() {
  CI_CHECKS_PID=""
  if ci_checks_serial; then
    echo "checks of the bot: run before the tests (serial agent)"
    ci_run_checks
    return 0
  fi
  rm -rf tmp/jenkins-checks
  mkdir -p tmp
  python3 -I "${CI_SCRIPTS}/run-checks.py" "${CI_SCRIPTS}/checks.json" tmp/jenkins-checks \
    > tmp/jenkins-checks.log 2>&1 &
  CI_CHECKS_PID=$!
  echo "checks of the bot: started beside the tests (pid ${CI_CHECKS_PID})"
}

# Waits for the checks of ci_checks_start and prints what they said. Their results are
# the files of tmp/jenkins-checks, read by the bot as before; a check never fails the job.
ci_checks_wait() {
  if [ -n "${CI_CHECKS_PID:-}" ]; then
    wait "${CI_CHECKS_PID}" || true
    echo "== checks of the bot"
    cat tmp/jenkins-checks.log 2> /dev/null || true
    CI_CHECKS_PID=""
  fi
  rm -f tmp/jenkins-checks.log
}

# Patches of composer on a reused workspace (composer-patches.py): before `ddev start`
# the patched packages of vendor are dropped when composer.lock or the patches changed
# since the last install, after a successful build the new state is stored.
ci_composer_patches() {
  python3 -I "${CI_SCRIPTS}/composer-patches.py" "$1" "${STD_APP_DIR}"
}

# No extra host names on the agent: the host names of .ddev/config.yaml are for local
# work, and a site may treat a name with "www" as production. The names of project.toml
# `hosts` are the site's own and stay, as <host>.<name> (DDEV appends the project TLD). A
# file DDEV reads after config.yaml, never committed.
# Usage: ci_no_extra_hostnames <project name>
ci_no_extra_hostnames() {
  local host
  if [ "${#STD_HOSTS[@]}" -eq 0 ]; then
    printf 'override_config: true\nadditional_hostnames: []\n' > .ddev/config.zz-jenkins-hostnames.yaml
    return 0
  fi
  {
    printf 'override_config: true\nadditional_hostnames:\n'
    for host in "${STD_HOSTS[@]}"; do printf '  - %s.%s\n' "${host}" "$1"; done
  } > .ddev/config.zz-jenkins-hostnames.yaml
}

# DDEV identity of the job: project name, router ports, the agent as the TLD. Never
# committed: the checkout keeps its own name, the job rewrites it.
# Usage: ci_ddev_config <project name>
ci_ddev_config() {
  local name="$1" project_type
  mkdir -p .ddev/nginx .ddev/custom_certs
  # HTTP -> HTTPS behind the router (nginx variables, not shell).
  # shellcheck disable=SC2016
  echo 'if ($http_x_forwarded_proto = "http") { return 301 https://$host$request_uri; }' > .ddev/nginx/jenkins_redirect.conf
  sed -ri "s/^name:.*\$/name: ${name}/" .ddev/config.yaml
  # `ddev config` drops the project type, so read it before and set it again.
  project_type=$(grep -m 1 "^type: " .ddev/config.yaml | awk '{print $2}')
  rm -f .ddev/config.zz-jenkins-hostnames.yaml
  ddev config --router-http-port="80" --router-https-port="443" \
    --project-tld="${AGENT_HOST}" --project-type="${project_type}"
  ci_no_extra_hostnames "${name}"
  ci_env_file
  # Before `ddev start`: DDEV reads the env files when it creates the containers.
  DDEV_APPROOT="${PWD}" std_download_env
}

# The env file of project.toml (env_file) as .ddev/.env, as `ddev project-setup` makes it.
ci_env_file() {
  [ -z "${STD_ENV_FILE}" ] || cp "${STD_ENV_FILE}" .ddev/.env
}

# Shared dev sites use project.toml. A reused workbench can still have that override
# in its slot-owned config.yaml, so recover the profile of the checkout the tests build.
ci_drupal_env() {
  local value
  case "$1" in
    dev-a|dev-b) value="$(std_toml drupal_env)" ;;
    workbench-*)
      value="$(git show HEAD:./.ddev/config.yaml |
        sed -nE "s/^[[:space:]]*-[[:space:]]+['\"]?D_CURRENT_ENV=([[:alnum:]_-]+)['\"]?[[:space:]]*(#.*)?$/\1/p")"
      ;;
    *) return 0 ;;
  esac
  [ -n "${value}" ] || return 0
  sed -E "s/^([[:space:]]*- D_CURRENT_ENV=).*\$/\1${value}/" .ddev/config.yaml > .ddev/config.yaml.jenkins
  mv .ddev/config.yaml.jenkins .ddev/config.yaml
  grep -q "D_CURRENT_ENV=${value}\$" .ddev/config.yaml \
    || std_stop "Cannot set D_CURRENT_ENV in .ddev/config.yaml: missing - D_CURRENT_ENV= line."
  echo "D_CURRENT_ENV=${value}"
}

# HTTP basic auth in front of a test environment, when the job hands over the htpasswd
# file HTPASSWD_FILE or the pair BASIC_AUTH_USER and BASIC_AUTH_PASSWORD. Without either
# the site answers without basic auth. /.well-known stays open for the certificate. A
# password goes to openssl on stdin, never on a command line, and only its hash is written.
ci_basic_auth() {
  # rm -r: a bind mount of a missing file leaves a folder Docker made in its place.
  rm -rf .ddev/nginx/jenkins_htpasswd.conf .ddev/jenkins/.htpasswd
  mkdir -p .ddev/jenkins .ddev/nginx
  if [ -s "${HTPASSWD_FILE:-}" ]; then
    install -m 0644 "${HTPASSWD_FILE}" .ddev/jenkins/.htpasswd
  elif [ -n "${BASIC_AUTH_USER:-}" ] && [ -n "${BASIC_AUTH_PASSWORD:-}" ]; then
    printf '%s:%s\n' "${BASIC_AUTH_USER}" "$(printf '%s' "${BASIC_AUTH_PASSWORD}" | openssl passwd -apr1 -stdin)" > .ddev/jenkins/.htpasswd
  else
    echo "No basic auth credential: the site answers without basic auth."
    return 0
  fi
  {
    echo 'auth_basic "Restricted Content"; auth_basic_user_file /var/www/html/.ddev/jenkins/.htpasswd;'
    echo 'location /.well-known/ { auth_basic off; }'
  } > .ddev/nginx/jenkins_htpasswd.conf
  echo "Basic auth on."
}

# The password of user 1 on a test environment, for the testers, when the job hands over
# ADMIN_PASSWORD (Jenkins credential <site>-admin-password). Without it the password of the
# data stays. The password goes to Drupal on stdin, never on a command line, and the PHP
# has no $ for a shell to expand.
ci_admin_password() {
  if [ -z "${ADMIN_PASSWORD:-}" ]; then
    echo "No admin password credential: user 1 keeps the password of the data."
    return 0
  fi
  printf '%s' "${ADMIN_PASSWORD}" \
    | ddev drush php:eval '\Drupal\user\Entity\User::load(1)->setPassword(stream_get_contents(STDIN))->save();'
  echo "Password of user 1 set from the admin password credential."
}

# The variables of the file TESTS_ENV_FILE, one NAME=value per line, in the web container.
# The tests job keeps the file in <data dir>/tests.env, readable by the agent user only, and
# a slot of the bot, which has no credential, takes it from there: the bot tests on what the
# night tests on. Only their number is printed.
ci_tests_env() {
  local line count=0 file="${TESTS_ENV_FILE:-}" kept="${STD_DATA_DIR}/tests.env"
  if [ -s "${file}" ]; then
    (umask 077 && mkdir -p "${STD_DATA_DIR}" && cp "${file}" "${kept}" && chmod 600 "${kept}") \
      || echo "W: the test variables were not kept on the server." >&2
  else
    file="${kept}"
  fi
  [ -s "${file}" ] || return 0
  while IFS= read -r line || [ -n "${line}" ]; do
    case "${line}" in "" | "#"*) continue ;; esac
    ddev config --web-environment-add="${line}" > /dev/null
    count=$((count + 1))
  done < "${file}"
  echo "${count} variable(s) of the test credential."
}

# Starts the project. A project that already runs is restarted only when the DDEV files
# of the checkout, the configuration the job wrote or the certificate changed since its
# last start from this workspace.
# Usage: ci_ddev_start <project name>
ci_ddev_start() {
  local name="$1" state stamp
  state="$(git rev-parse HEAD:./.ddev) $(cat .ddev/config.yaml .ddev/nginx/*.conf .ddev/.env "${STD_ENV_DATA}" ".ddev/custom_certs/${name}.crt" 2> /dev/null | cksum || true)"
  stamp="$(git rev-parse --absolute-git-dir)/jenkins-ddev-state"
  if [ "$(cat "${stamp}" 2> /dev/null)" = "${state}" ] && ddev exec true > /dev/null 2>&1; then
    echo "DDEV runs on the same configuration: not restarted."
    return 0
  fi
  ddev restart
  echo "${state}" > "${stamp}"
}

# Let's Encrypt certificate (DNS-01 via Cloudflare), kept in the workspace and in
# <data dir>/certs of the server, so a new workspace or slot takes it from there. Asked for
# again only in its last 30 days or when it lacks a name the project needs. Call it before
# `ddev start`, which hands the certificate to the router. A failure does not stop the
# build: the site then answers with the certificate of DDEV.
# Usage: ci_certificate <project name>
ci_certificate() {
  local cert=".ddev/custom_certs/$1.crt" key=".ddev/custom_certs/$1.key" kept="${STD_DATA_DIR}/certs/$1"
  if ! ci_certificate_fits "${cert}" "$1" && ci_certificate_fits "${kept}.crt" "$1"; then
    mkdir -p .ddev/custom_certs
    cp "${kept}.crt" "${cert}" && cp "${kept}.key" "${key}"
  fi
  if ci_certificate_fits "${cert}" "$1"; then
    echo "Certificate kept: $(openssl x509 -enddate -noout -in "${cert}")"
    return 0
  fi
  if [ -z "${CLOUDFLARE_API_TOKEN_DDEV:-}" ]; then
    echo "CLOUDFLARE_API_TOKEN_DDEV is not set: no certificate."
    return 0
  fi
  if CLOUDFLARE_API_TOKEN="${CLOUDFLARE_API_TOKEN_DDEV}" CLOUDFLARE_PROPAGATION_SECONDS=120 ddev certbot-dns "${CERT_EMAIL}"; then
    sudo chown -R dropadmin:dropadmin .ddev/custom_certs
    { mkdir -p "${STD_DATA_DIR}/certs" && cp "${cert}" "${kept}.crt" \
      && (umask 077 && cp "${key}" "${kept}.key") && chmod 600 "${kept}.key"; } \
      || echo "W: the certificate was not kept on the server." >&2
  else
    echo "W: no certificate, the build goes on."
  fi
}

# Whether a certificate file has every name of the project and 30 more days.
# Usage: ci_certificate_fits <file> <project name>
ci_certificate_fits() {
  local fqdn="$2.${AGENT_HOST}" host sans
  [ -f "$1" ] || return 1
  sans=" $( (openssl x509 -noout -text -in "$1" 2> /dev/null || true) | tr ',\n' '  ') "
  for host in "${fqdn}" "www.${fqdn}" ${STD_HOSTS[@]+"${STD_HOSTS[@]/%/.${fqdn}}"}; do
    case "${sans}" in *" DNS:${host} "*) ;; *) return 1 ;; esac
  done
  openssl x509 -checkend 2592000 -noout -in "$1" > /dev/null
}
