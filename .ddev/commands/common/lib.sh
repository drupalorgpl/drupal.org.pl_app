# shellcheck shell=bash
# The shared part of every DDEV command of the standard. Sourced, not run. The same file
# in every project: change it in tools/ddev-standard of client_team_hania and sync it.
# The values of the project come from project.toml next to .ddev (schema: tools/lib/project.md
# of client_team_hania) and composer_root of .ddev/config.yaml; see the end of this file.
# DDEV makes every file under commands/ executable at start, so this file is committed
# executable: a start then leaves the tree clean.
#
# Every command starts with `std_begin <name>` and then prints one last line,
# `ddev <name>: exit N after S s`. Exit codes: 0 done, 1 the result is bad (a red test, a
# finding, a failed step), 2 the command could not run (wrong usage, a missing dump, no
# connection). Errors start with `E: ` and warnings with `W: `, both on stderr. No colour,
# no question, no browser.

std_error() { echo "E: $*" >&2; }
std_warn() { echo "W: $*" >&2; }

# The result is bad.
std_fail() {
  std_error "$@"
  exit 1
}

# The command could not run.
std_stop() {
  std_error "$@"
  exit 2
}

std_end() {
  local code="$1"
  eval "${STD_ON_EXIT:-:}" || true
  case "${code}" in 0 | 1 | 2) ;; *) code=2 ;; esac
  echo "ddev ${STD_COMMAND}: exit ${code} after $((SECONDS - STD_STARTED)) s"
  exit "${code}"
}

# Usage: std_begin <command name>
std_begin() {
  STD_COMMAND="$1"
  STD_STARTED=${SECONDS}
  trap 'std_end $?' EXIT
}

# A command line that runs when the command ends, before its last line.
# Usage: std_on_exit '<command line>'
std_on_exit() {
  STD_ON_EXIT="$1"
}

# Usage: std_no_arguments "$@"
std_no_arguments() {
  [ "$#" -eq 0 ] || std_stop "ddev ${STD_COMMAND} takes no argument, got '$1'."
}

# One published file of the dev server into the project. On the dev server itself the
# file is linked, never copied. Anywhere else rsync fetches it and skips a file that did
# not change since the last download.
# Usage: std_download <path under STD_DATA_DIR> <path in the project>
std_download() {
  local source="${STD_DATA_DIR}/$1" target="${DDEV_APPROOT}/$2"
  mkdir -p "$(dirname "${target}")"
  if [ -f "${source}" ]; then
    ln -sfn "${source}" "${target}"
    echo "$2: linked to ${source}"
    return 0
  fi
  rsync -tL --partial -e "ssh -p ${STD_DATA_PORT} -o BatchMode=yes -o ConnectTimeout=15" \
    "${STD_DATA_USER:+${STD_DATA_USER}@}${STD_DATA_HOST}:${source}" "${target}" \
    || std_stop "could not download ${source} from ${STD_DATA_HOST}: is the VPN up, and does your SSH key work there?"
  echo "$2: $(wc -c < "${target}" | tr -d ' ') bytes"
}

# The shared variables of the test environments, `NAME=value` lines in env/web.env of the
# dev server (not production values: production keeps its own), as
# .ddev/.env.web.devdata.local, which DDEV 1.25.4+ applies to the web container after the
# project's own .ddev/.env and keeps out of git. On the dev server itself the file is
# linked. A server without the file removes a copy left from before. `ddev restart`
# applies a change. Prints the number of variables, never a value.
STD_ENV_DATA=".ddev/.env.web.devdata.local"
std_download_env() {
  local source="${STD_DATA_DIR}/env/web.env" target="${DDEV_APPROOT}/${STD_ENV_DATA}" rc=0
  if [ -f "${source}" ]; then
    ln -sfn "${source}" "${target}"
    echo "${STD_ENV_DATA}: linked to ${source}"
    return 0
  fi
  if [ -d "${STD_DATA_DIR}" ]; then
    rm -f "${target}"
    echo "${STD_ENV_DATA}: none, ${source} does not exist"
    return 0
  fi
  (umask 077 && ssh -p "${STD_DATA_PORT}" -o BatchMode=yes -o ConnectTimeout=15 \
    "${STD_DATA_USER:+${STD_DATA_USER}@}${STD_DATA_HOST}" \
    "test -f '${source}' || exit 3; cat '${source}'" > "${target}.part") || rc=$?
  case "${rc}" in
    0)
      rm -f "${target}"
      mv "${target}.part" "${target}"
      echo "${STD_ENV_DATA}: $(grep -c '^[A-Za-z_]' "${target}" || true) variable(s)"
      ;;
    3)
      rm -f "${target}.part" "${target}"
      echo "${STD_ENV_DATA}: none, ${STD_DATA_HOST} has no ${source}"
      ;;
    *)
      rm -f "${target}.part"
      std_stop "could not download ${source} from ${STD_DATA_HOST}: is the VPN up, and does your SSH key work there?"
      ;;
  esac
}

# One published folder of the dev server into the project. On the dev server itself the
# folder is linked. Anywhere else rsync fetches what changed since the last download and
# removes what the server no longer has.
# Usage: std_download_tree <folder under STD_DATA_DIR> <folder in the project>
std_download_tree() {
  local source="${STD_DATA_DIR}/$1" target="${DDEV_APPROOT}/$2"
  mkdir -p "$(dirname "${target}")"
  if [ -d "${source}" ]; then
    if [ -d "${target}" ] && [ ! -L "${target}" ]; then
      rmdir "${target}" 2> /dev/null || std_stop "$2 is a folder with files: remove it, it becomes a link."
    fi
    ln -sfn "${source}" "${target}"
    echo "$2: linked to ${source}"
    return 0
  fi
  rsync -a --delete --partial -e "ssh -p ${STD_DATA_PORT} -o BatchMode=yes -o ConnectTimeout=15" \
    "${STD_DATA_USER:+${STD_DATA_USER}@}${STD_DATA_HOST}:${source}/" "${target}/" \
    || std_stop "could not download ${source} from ${STD_DATA_HOST}: is the VPN up, and does your SSH key work there?"
  echo "$2: $(find "${target}" -type f | wc -l | tr -d ' ') files"
}

# Runs one step of a build, prints how long it took and returns its exit code.
# Usage: std_step <label> <command...>
std_step() {
  local label="$1" from=${SECONDS} rc=0
  shift
  "$@" || rc=$?
  echo "[time] ${label}: $((SECONDS - from)) s"
  return "${rc}"
}

# Runs a step of a build only when the files it reads changed since its last success. The
# stamp is a file inside what the step makes, such as node_modules/.std-cached, so a
# removed result runs the step again. The paths are of the project, a file or a folder.
# Usage: std_cached <stamp> <path>... -- <command...>
std_cached() {
  local stamp="${DDEV_APPROOT}/$1" paths=() state
  shift
  while [ "$#" -gt 0 ] && [ "$1" != -- ]; do paths+=("$1") && shift; done
  [ "$#" -gt 1 ] || std_stop "usage: std_cached <stamp> <path>... -- <command...>"
  shift
  state="$(cd "${DDEV_APPROOT}" && {
    git ls-files -s -- "${paths[@]}"
    git diff HEAD -- "${paths[@]}"
    git ls-files -o --exclude-standard -- "${paths[@]}" | while IFS= read -r file; do
      cksum "${file}"
    done
  } | cksum)"
  if [ "$(cat "${stamp}" 2> /dev/null)" = "${state}" ]; then
    echo "Unchanged since the last run: $*"
    return 0
  fi
  "$@" || return
  mkdir -p "$(dirname "${stamp}")" && echo "${state}" > "${stamp}"
}

# The tests `ddev tests --only <file>` names, for one runner: `classes`, the test classes
# (the names before the first colon that hold a backslash), or `files`, the files (the
# others). Each once, in the order of the file. See docs/contract.md of tools/site-update.
# Usage: std_only <file> classes|files
std_only() {
  case "$2" in classes | files) ;; *) std_stop "usage: std_only <file> classes|files" ;; esac
  awk -v kind="$2" '{
    name = substr($0, 1, index($0, ":") - 1)
    if (name == "" || seen[name]++) next
    if ((index(name, "\\") > 0) == (kind == "classes")) print name
  }' "$1"
}

# Usage: std_need_dump <path in the project> <command that downloads it>
std_need_dump() {
  [ -s "${DDEV_APPROOT}/$1" ] || std_stop "$1 is missing or empty: run ddev $2."
}

# A tool of the project's vendor/bin, run in the app root with its own config file there.
# Usage: std_vendor <tool> [arguments]
std_vendor() {
  local tool="$1" dir="/var/www/html/${STD_APP_DIR}"
  shift
  ddev exec --dir "${dir}" test -x "vendor/bin/${tool}" \
    || std_stop "vendor/bin/${tool} is missing: add it to require-dev and run ddev composer install."
  ddev exec --dir "${dir}" "vendor/bin/${tool}" "$@"
}

# The strings of a top-level key of project.toml, one per line: `key = "a"` gives a,
# `key = ["a", "b"]` gives a and b. Only for the keys that stay on one line ([sh] in
# tools/lib/project.md). A comment after the value is skipped.
# Usage: std_toml <key>
std_toml() {
  awk -v key="$1" -v q="'" '
    /^[[:space:]]*\[/ { exit }
    $0 ~ "^[[:space:]]*" key "[[:space:]]*=" {
      sub(/^[^=]*=/, "")
      while (match($0, "\"[^\"]*\"|" q "[^" q "]*" q)) {
        if (index(substr($0, 1, RSTART - 1), "#")) break
        print substr($0, RSTART + 1, RLENGTH - 2)
        $0 = substr($0, RSTART + RLENGTH)
      }
      exit
    }' "${STD_PROJECT_FILE}"
}

STD_PROJECT_FILE="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)/project.toml"
# In a container the commands are mounted at /mnt/ddev_config/commands, away from the project.
[ -f "${STD_PROJECT_FILE}" ] || STD_PROJECT_FILE="${DDEV_APPROOT:-/var/www/html}/project.toml"
[ -f "${STD_PROJECT_FILE}" ] || std_stop "${STD_PROJECT_FILE} is missing: the DDEV commands read the values of the project from it."
STD_DATA_HOST="$(std_toml server)"
STD_SITE="$(std_toml site)"
[ -n "${STD_DATA_HOST}" ] && [ -n "${STD_SITE}" ] || std_stop "${STD_PROJECT_FILE} must set server and site."
STD_DATA_PORT=59184
# A developer whose account on the server has another name sets STD_DATA_USER in the shell.
STD_DATA_USER="${STD_DATA_USER:-}"
# The tests of tools/ddev-standard set STD_DATA_DIR to a local folder.
STD_DATA_DIR="${STD_DATA_DIR:-/opt/internal/${STD_SITE}}"
STD_FILES="$(std_toml files)"
STD_FILES="${STD_FILES:-tree}"
case "${STD_FILES}" in tree | proxy | none) ;; *) std_stop "${STD_PROJECT_FILE}: files is tree, proxy or none, not '${STD_FILES}'." ;; esac
STD_TREES=()
while IFS= read -r std_tree; do STD_TREES+=("${std_tree}"); done < <(std_toml trees)
[ "${#STD_TREES[@]}" -gt 0 ] || STD_TREES=("tree/files:files:web/sites/default/files")
STD_HOSTS=()
while IFS= read -r std_host; do STD_HOSTS+=("${std_host}"); done < <(std_toml hosts)
# shellcheck disable=SC2034 # read by host/project-setup
STD_ENV_FILE="$(std_toml env_file)"
# The folder of composer.json under the project: composer_root of .ddev/config.yaml, or `.`.
STD_APP_DIR="$(awk -v q="'" '/^composer_root:/ {
  sub(/^composer_root:[[:space:]]*/, ""); sub(/[[:space:]]*#.*$/, ""); gsub("[\"" q "]", "")
  sub(/\/+$/, ""); print; exit
}' "$(dirname "${STD_PROJECT_FILE}")/.ddev/config.yaml")"
STD_APP_DIR="${STD_APP_DIR:-.}"
