// Agent cleanup, every night: frees disk on the agent without touching the data of any
// project on it. It removes images older than 7 days that no container uses, build cache
// unused for 7 days, and a volume no container uses and no DDEV project of the agent owns,
// never one of a docker compose project. It removes the DDEV projects in the Development
// workspaces of this site that no standard job owns, the checkouts of job scripts and
// temporary folders older than any build runs, and the copies of restored snapshots in the
// database containers. The build turns yellow over 80% of the disk.
// Shell: Development/scripts/cleanup.sh.
// tools/ddev-standard of client_team_hania writes this file from project.toml: change it there.
pipeline {
  agent { label 'devh-01.dptsys.net' }
  options {
    buildDiscarder(logRotator(numToKeepStr: '14'))
    disableConcurrentBuilds()
    timeout(time: 5, unit: 'HOURS')
    skipDefaultCheckout()
  }
  triggers { cron('H 2 * * *') }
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
        sh '"${WORKSPACE}@ci/.ddev/jenkins/Development/scripts/cleanup.sh" projects'
        archiveArtifacts(artifacts: 'stray-projects.txt', allowEmptyArchive: true)
      }
    }
    stage('Leftovers') {
      steps {
        sh '"${WORKSPACE}@ci/.ddev/jenkins/Development/scripts/cleanup.sh" leftovers'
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
  post {
    always {
      dir("${env.WORKSPACE}@ci") { deleteDir() }
    }
  }
}
