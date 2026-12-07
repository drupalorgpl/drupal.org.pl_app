// Sanitised production data of the site: the database and the public files of production
// for the dev, test and update jobs and for developers.
//
// The first stage streams a database dump and the public files of production (Hetzner
// web hosting, the host and account of Production/Download_data) over SSH into the
// workspace: nothing is written on production and nothing there changes. The second stage
// imports the dump into the DDEV project of this job, runs `ddev sanitize` of GIT_REF
// and `ddev sanitize --check`, and publishes the sanitised database and the files under
// /opt/internal/<site> for `ddev download-data`. The raw data exists only inside the
// workspace and that project while the build runs, and both are emptied at the end,
// whatever the result. Shell: Development/scripts/download-data.sh.
pipeline {
  agent { label 'devh-01.dptsys.net' }
  options {
    buildDiscarder(logRotator(numToKeepStr: '14'))
    disableConcurrentBuilds()
    timeout(time: 5, unit: 'HOURS')
    // The code that sanitises is GIT_REF, checked out below.
    skipDefaultCheckout()
  }
  // Before the nightly tests at 04:00.
  triggers { cron('H 1 * * *') }
  parameters {
    string(name: 'GIT_REF', defaultValue: 'develop', description: 'Branch whose ddev sanitize runs')
  }
  stages {
    stage('Checkout') {
      steps {
        // Job scripts: same branch and revision as this Jenkinsfile (the SCM of the job).
        dir("${env.WORKSPACE}@ci") {
          checkout(scm: scm, changelog: false, poll: false)
        }
        sh 'sudo chown -R dropadmin:dropadmin "${WORKSPACE}" || true'
        checkout(scmGit(branches: [[name: params.GIT_REF ?: 'develop']], userRemoteConfigs: scm.userRemoteConfigs))
      }
    }
    stage('Production dump') {
      steps {
        withCredentials([sshUserPrivateKey(credentialsId: 'hetzner-deployment', keyFileVariable: 'SSH_KEY')]) {
          sh '"${WORKSPACE}@ci/.ddev/jenkins/Development/scripts/download-data.sh" dump'
        }
      }
    }
    stage('Sanitise and publish') {
      steps {
        sh '"${WORKSPACE}@ci/.ddev/jenkins/Development/scripts/download-data.sh" run'
      }
    }
  }
  post {
    always {
      sh '"${WORKSPACE}@ci/.ddev/jenkins/Development/scripts/download-data.sh" clean'
    }
  }
}
