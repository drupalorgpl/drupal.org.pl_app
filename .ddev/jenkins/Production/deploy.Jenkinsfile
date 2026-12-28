// Production deploy of a tag of drupal.org.pl (job Production/deploy), the
// steps of docs/deploy.md. Release flow (site-release runs it, as on edenred.pl): config-export
// (+ drift into develop) -> Production/backup MODE=predeploy (a separate job) -> develop into
// master, tag on master -> this job: checks, maintenance on, checkout, composer install,
// drush deploy, maintenance off, checks. By hand: run the backup job first.
// Every step runs ON production (shared Hetzner account yjmbfy@www563), fed with
// scripts/deploy.sh over SSH (nothing installed there).
pipeline {
  // The agent the Hetzner host lets in on its SSH port.
  agent { label 'devh-scm.dptsys.net' }
  options {
    buildDiscarder(logRotator(numToKeepStr: '30'))
    disableConcurrentBuilds()
    timeout(time: 1, unit: 'HOURS')
    timestamps()
  }
  parameters {
    gitParameter(name: 'GIT_TAG', type: 'PT_TAG', defaultValue: '',
      description: 'Tag to deploy (a release tag of master, YYYY.MM.N).', tagFilter: '20*', branchFilter: '.*', sortMode: 'DESCENDING_SMART',
      selectedValue: 'TOP', useRepository: 'git@github.com:drupalorgpl/drupal.org.pl_app.git',
      quickFilterEnabled: true, listSize: '10', requiredParameter: true)
    booleanParam(name: 'DRY_RUN', defaultValue: false,
      description: 'Only the read-only checks on production (clean tree, tag on master, composer, patch, config sync dir); deploys nothing.')
  }
  environment {
    PROD = 'yjmbfy@www563.your-server.de'
    PROD_PORT = '222'
    SITE = 'drupal.org.pl'
    SITE_URL = 'https://drupal.org.pl/'
  }
  stages {
    stage('Checks') {
      steps {
        script {
          env.TAG = (params.GIT_TAG ?: '').replaceFirst('^origin/', '')
          if (!env.TAG) { error('GIT_TAG is empty: pick a tag of master.') }
          def out = prod('check', env.TAG)
          env.LIVE_VERSION = keyValue(out, 'LIVE_VERSION')
          currentBuild.description = "${env.LIVE_VERSION} -> ${env.TAG}${params.DRY_RUN ? ' (dry run)' : ''}"
        }
      }
    }
    stage('Deploy') {
      when { expression { !params.DRY_RUN } }
      steps {
        script {
          env.MAINTENANCE = 'on'
          prod('maintenance-on')
          prod('code', env.TAG)
          prod('composer')
          // updb, config import, cache rebuild, deploy hooks.
          prod('drupal')
          prod('maintenance-off')
          env.MAINTENANCE = 'off'
        }
      }
    }
    stage('Verify') {
      when { expression { !params.DRY_RUN } }
      steps {
        script {
          def out = prod('status')
          // Config the import left different keeps the build green: the site runs, and
          // site-release reads CONFIG_STATUS with the list above it into its report.
          if (keyValue(out, 'CONFIG_STATUS') != 'clean') {
            echo 'NOTE: config:status lists items after drush deploy, see the list above: the repository config needs them.'
          }
          if (keyValue(out, 'TREE') != 'clean') {
            unstable('git status on production is not clean after the checkout: see the list above.')
          }
        }
        // The front page as a visitor sees it: 200 and no PHP message in the body.
        sh '''#!/bin/bash
set -euo pipefail
code=$(curl -sS -o page.html -w '%{http_code}' --max-time 60 "${SITE_URL}")
[ "${code}" = 200 ] || { echo "E: ${SITE_URL} answered ${code}"; exit 1; }
if grep -nE 'Fatal error|Deprecated:|Warning:|Notice:|The website encountered an unexpected error|Site under maintenance' page.html; then
  echo "E: PHP message or maintenance page on ${SITE_URL}"; exit 1
fi
echo "OK: ${SITE_URL} 200, no PHP message"
'''
      }
      post { always { sh 'rm -f page.html' } }
    }
  }
  post {
    failure {
      echo """Deploy of ${env.TAG} failed. Live before: ${env.LIVE_VERSION ?: 'unknown'}. Maintenance mode: ${env.MAINTENANCE ?: 'never switched on'}.
Rollback (docs/deploy.md): on production in public_html/${env.SITE}: git checkout -f ${env.LIVE_VERSION ?: '<previous tag>'},
then composer install (not after a rollback to the build artifact 26.11.25, which tracks vendor), the newest dump of
~/backups/${env.SITE}/predeploy/ only if drush deploy already changed the database, then maintenance off."""
    }
  }
}

// Runs one step of scripts/deploy.sh on production. The output streams to the console (a failed
// step keeps its log) and is returned for the KEY=value lines.
def prod(String step, String tag = '') {
  withCredentials([sshUserPrivateKey(credentialsId: 'hetzner-deployment', keyFileVariable: 'SSH_KEY')]) {
    withEnv(["STEP=${step}", "STEP_TAG=${tag}"]) {
      sh '''#!/bin/bash
set -euo pipefail
jobs="${WORKSPACE}/.ddev/jenkins/Production"
ssh -T -i "${SSH_KEY}" -p "${PROD_PORT}" \
  -o BatchMode=yes -o IdentitiesOnly=yes -o ConnectTimeout=20 -o ServerAliveInterval=30 \
  -o StrictHostKeyChecking=yes -o UserKnownHostsFile="${jobs}/known_hosts" \
  "${PROD}" bash -s -- "${STEP}" "${SITE}" "${STEP_TAG:-}" 2>&1 < <(
    # The deployed tag may not have this script yet: it goes along, as the first line.
    printf 'EQUIVALENT_PHP=%s\\n' "$(base64 < "${jobs}/scripts/config-equivalent.php" | tr -d '\\n')"
    cat "${jobs}/scripts/deploy.sh"
  ) | tee step.log
'''
    }
  }
  return readFile('step.log')
}

// The value of the last KEY=value line of a step's output ('' if none). A plain loop: CPS
// mishandles closures in find / each.
def keyValue(String out, String key) {
  def value = ''
  for (String line : out.readLines()) {
    if (line.startsWith(key + '=')) {
      value = line.substring(key.length() + 1).trim()
    }
  }
  return value
}
