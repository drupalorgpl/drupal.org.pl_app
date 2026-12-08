// Agent cleanup: frees disk on the agent without touching the data of any project on it.
// It removes images older than 14 days that no container uses, build cache older than 7
// days, and a volume only when no container uses it, no DDEV project of the agent owns it,
// no docker compose project made it and it is older than 30 days. The build turns yellow
// over 80% of the disk. It lists the DDEV projects in the Development workspaces of this
// site that no standard job owns, and turns yellow when there is one: a dry run. A build with
// DELETE set to names from that list removes those projects. Shell: Development/scripts/cleanup.sh.
// tools/ddev-standard of client_team_hania writes this file from project.toml: change it there.
pipeline {
  agent { label 'devh-01.dptsys.net' }
  options {
    buildDiscarder(logRotator(numToKeepStr: '14'))
    disableConcurrentBuilds()
    timeout(time: 5, unit: 'HOURS')
    skipDefaultCheckout()
  }
  triggers { cron('H 3 * * 0') }
  parameters {
    string(name: 'DELETE', defaultValue: '', trim: true,
           description: 'Names from the list of DDEV projects of a dry run, approved for removal. Empty: a dry run.')
  }
  stages {
    stage('Checkout') {
      steps {
        // Job scripts: same branch and revision as this Jenkinsfile (the SCM of the job).
        dir("${env.WORKSPACE}@ci") {
          checkout(scm: scm, changelog: false, poll: false)
        }
      }
    }
    stage('Cleanup') {
      steps {
        sh '"${WORKSPACE}@ci/.ddev/jenkins/Development/scripts/cleanup.sh" images'
      }
    }
    stage('Volumes nobody uses') {
      steps {
        sh '"${WORKSPACE}@ci/.ddev/jenkins/Development/scripts/cleanup.sh" volumes'
        archiveArtifacts(artifacts: 'removed-volumes.txt, unused-volumes.txt', allowEmptyArchive: true)
      }
    }
    stage('DDEV projects of no standard job') {
      steps {
        catchError(buildResult: 'UNSTABLE', stageResult: 'UNSTABLE', message: 'DDEV projects that no standard job owns: see stray-projects.txt.') {
          sh 'DELETE="${DELETE:-}" "${WORKSPACE}@ci/.ddev/jenkins/Development/scripts/cleanup.sh" projects'
        }
        archiveArtifacts(artifacts: 'stray-projects.txt', allowEmptyArchive: true)
      }
    }
    stage('Disk') {
      steps {
        catchError(buildResult: 'UNSTABLE', stageResult: 'UNSTABLE', message: 'The disk of the agent is over 80% full.') {
          sh '"${WORKSPACE}@ci/.ddev/jenkins/Development/scripts/cleanup.sh" disk'
        }
      }
    }
  }
}
