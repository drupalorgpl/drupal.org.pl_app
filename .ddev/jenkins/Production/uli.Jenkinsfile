// One-time admin login link of drupal.org.pl production: `drush uli` on the
// shared Hetzner account with the production address, so the link in the console opens the
// site in one click. The link works once and expires in 24 h.
pipeline {
  // The agent the Hetzner host lets in on its SSH port.
  agent { label 'devh-scm.dptsys.net' }
  options {
    buildDiscarder(logRotator(numToKeepStr: '10'))
    disableConcurrentBuilds()
    timeout(time: 10, unit: 'MINUTES')
    timestamps()
  }
  environment {
    PROD = 'yjmbfy@www563.your-server.de'
    PROD_PORT = '222'
    SITE = 'drupal.org.pl'
    SITE_URL = 'https://drupal.org.pl'
  }
  stages {
    stage('Login link') {
      steps {
        withCredentials([sshUserPrivateKey(credentialsId: 'hetzner-deployment', keyFileVariable: 'SSH_KEY')]) {
          sh '''#!/bin/bash
set -euo pipefail
jobs="${WORKSPACE}/.ddev/jenkins/Production"
ssh -T -i "${SSH_KEY}" -p "${PROD_PORT}" \
  -o BatchMode=yes -o IdentitiesOnly=yes -o ConnectTimeout=20 \
  -o StrictHostKeyChecking=yes -o UserKnownHostsFile="${jobs}/known_hosts" \
  "${PROD}" "cd public_html/${SITE} && vendor/bin/drush uli --uri=${SITE_URL} --no-browser" < /dev/null
'''
        }
      }
    }
  }
}
