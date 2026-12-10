// Production backup of drupal.org.pl, on production itself
// (~/backups/<site> of the shared Hetzner account yjmbfy@www563): the database (a week of
// nightly slots + predeploy) and an rsync mirror of the public files. The agent only opens SSH to
// production and feeds it scripts/backup-db.sh and scripts/backup-files.sh: nothing leaves the
// server. Sanitising is not part of this job: Development/download-data takes its own dump.
// The scripts take the site as an argument: every Droopler site of the account uses the same files.
pipeline {
  // The agent the Hetzner host lets in on its SSH port.
  agent { label 'devh-scm.dptsys.net' }
  options {
    buildDiscarder(logRotator(numToKeepStr: '30'))
    disableConcurrentBuilds()
    timeout(time: 2, unit: 'HOURS')
    timestamps()
  }
  // Nightly at about 02:00, after Development/download-data (about 01:00) has read production.
  triggers {
    cron('H 2 * * *')
  }
  parameters {
    choice(name: 'MODE', choices: ['nightly', 'predeploy'],
      description: 'nightly: slot DAY-1..7 (overwritten after a week) + last/. predeploy: predeploy/ with the live version in the name, newest 3 kept, never overwritten by a nightly.')
    booleanParam(name: 'FILES', defaultValue: true,
      description: 'Also mirror the public files (without image styles, CSS/JS aggregates, Twig cache) to ~/backups/<site>/files/ with rsync: the state of the last run, one copy.')
  }
  environment {
    PROD = 'yjmbfy@www563.your-server.de'
    PROD_PORT = '222'
    SITE = 'drupal.org.pl'
    // Floors that catch a broken run, far below the real size (set from the first runs).
    MIN_DUMP_BYTES = '500000'
    MIN_FILES = '100'
  }
  stages {
    stage('Database') {
      steps {
        withCredentials([sshUserPrivateKey(credentialsId: 'hetzner-deployment', keyFileVariable: 'SSH_KEY')]) {
          sh '''#!/bin/bash
set -euo pipefail
jobs="${WORKSPACE}/.ddev/jenkins/Production"
ssh -T -i "${SSH_KEY}" -p "${PROD_PORT}" \
  -o BatchMode=yes -o IdentitiesOnly=yes -o ConnectTimeout=20 \
  -o StrictHostKeyChecking=yes -o UserKnownHostsFile="${jobs}/known_hosts" \
  "${PROD}" bash -s -- "${MODE:-nightly}" "${SITE}" "${MIN_DUMP_BYTES}" < "${jobs}/scripts/backup-db.sh" | tee backup.log
'''
        }
        script {
          def file = sh(returnStdout: true, script: "sed -n 's/^BACKUP_FILE=//p' backup.log").trim()
          currentBuild.description = "${params.MODE}: ${file}"
        }
      }
    }
    stage('Files') {
      // The first build of the job knows no parameters yet: MODE nightly, FILES on.
      when { expression { params.FILES != false } }
      steps {
        withCredentials([sshUserPrivateKey(credentialsId: 'hetzner-deployment', keyFileVariable: 'SSH_KEY')]) {
          sh '''#!/bin/bash
set -euo pipefail
jobs="${WORKSPACE}/.ddev/jenkins/Production"
ssh -T -i "${SSH_KEY}" -p "${PROD_PORT}" \
  -o BatchMode=yes -o IdentitiesOnly=yes -o ConnectTimeout=20 \
  -o StrictHostKeyChecking=yes -o UserKnownHostsFile="${jobs}/known_hosts" \
  "${PROD}" bash -s -- "${SITE}" "${MIN_FILES}" < "${jobs}/scripts/backup-files.sh"
'''
        }
      }
    }
  }
}
