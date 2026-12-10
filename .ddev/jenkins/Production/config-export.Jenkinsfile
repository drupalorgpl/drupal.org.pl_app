// Production configuration export of drupal.org.pl: `drush config:export` on
// production -> /opt/internal/drupal.org.pl/config/config.tar.gz on devh-01,
// read by `ddev download-config`. Run on demand before a release. The export runs on the agent
// the Hetzner host lets in on its SSH port; the archive moves to devh-01 by stash.
pipeline {
  agent none
  options {
    buildDiscarder(logRotator(numToKeepStr: '14'))
    disableConcurrentBuilds()
    timeout(time: 30, unit: 'MINUTES')
    timestamps()
  }
  environment {
    PROD = 'yjmbfy@www563.your-server.de'
    PROD_PORT = '222'
    SITE = 'drupal.org.pl'
    // drupal_config/sync holds about 596 files: far fewer means a broken export.
    MIN_CONFIG_FILES = '450'
  }
  stages {
    stage('Export') {
      agent { label 'devh-scm.dptsys.net' }
      steps {
        withCredentials([sshUserPrivateKey(credentialsId: 'hetzner-deployment', keyFileVariable: 'SSH_KEY')]) {
          sh '''#!/bin/bash
set -euo pipefail
jobs="${WORKSPACE}/.ddev/jenkins/Production"
rm -f config.tar.gz files.txt
ssh -T -i "${SSH_KEY}" -p "${PROD_PORT}" \
  -o BatchMode=yes -o IdentitiesOnly=yes -o ConnectTimeout=20 \
  -o StrictHostKeyChecking=yes -o UserKnownHostsFile="${jobs}/known_hosts" \
  "${PROD}" bash -s -- "${SITE}" < "${jobs}/scripts/config-export.sh" > config.tar.gz
'''
        }
        // Only config-export/, the site's own config, a sane file count: a broken export never
        // replaces the published one.
        sh '''#!/bin/bash
set -euo pipefail
tar tzf config.tar.gz > files.txt
if grep -vE '^(\\./)?config-export(/|$)' files.txt; then echo "E: unexpected paths in the archive"; exit 1; fi
grep -qx 'config-export/system.site.yml' files.txt || { echo "E: no system.site.yml in the archive"; exit 1; }
count=$(grep -c '\\.yml$' files.txt)
[ "${count}" -gt "${MIN_CONFIG_FILES}" ] || { echo "E: only ${count} config files"; exit 1; }
echo "OK: ${count} config files"
'''
        stash(name: 'config', includes: 'config.tar.gz')
      }
      // The archive holds the whole site config (API keys included): no copy stays in the workspace.
      post { always { sh 'rm -f config.tar.gz files.txt' } }
    }
    stage('Publish') {
      agent { label 'devh-01.dptsys.net' }
      options { skipDefaultCheckout() }
      steps {
        unstash 'config'
        sh '''#!/bin/bash
set -euo pipefail
TARGET="/opt/internal/${SITE}/config/config.tar.gz"
# Next to what Development/download-data publishes: one place, the newest wins.
mkdir -p "$(dirname "${TARGET}")"
# Atomic: a download never reads a half-written archive.
cp config.tar.gz "${TARGET}.part"
# Owner and group dropadmin (the developers who run ddev download-config), no one else.
chmod 0640 "${TARGET}.part"
mv -f "${TARGET}.part" "${TARGET}"
echo "Published ${TARGET} ($(stat -c %s "${TARGET}") bytes)"
'''
        script { currentBuild.description = 'config.tar.gz on devh-01' }
      }
      post { always { sh 'rm -f config.tar.gz' } }
    }
  }
}
