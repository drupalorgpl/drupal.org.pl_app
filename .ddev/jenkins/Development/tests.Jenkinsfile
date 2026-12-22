// Nightly tests: GIT_REF on the sanitised production data, the checks of the bot and
// `ddev tests` of the project, published as the baseline of the commit for the bot and the
// update tool. The run of the timer tests the integration branch and then starts this job on
// the tip of the production branch, where a security update starts, unless both are the
// same commit.
// Shell: Development/scripts/tests.sh. The Slack card of the post section reads the summary
// of the junit step and the stage that did not pass.
// tools/ddev-standard of client_team_hania writes this file from project.toml: change it there.

// Runs the body with the credentials of the list that Jenkins holds and leaves out the
// others: the variables of the tests (<site>-tests-env) are there only for a project that
// has them.
// Usage: withSome([binding, ...], 0) { ... }
def withSome(List bindings, int from, Closure body) {
  if (from >= bindings.size()) {
    body()
    return
  }
  def bound = false
  try {
    withCredentials([bindings[from]]) {
      bound = true
      withSome(bindings, from + 1, body)
    }
  } catch (e) {
    if (bound || !"${e.message}".contains('Could not find credentials entry')) {
      throw e
    }
    withSome(bindings, from + 1, body)
  }
}

def tests = null
def failedStage = ''
pipeline {
  agent { label 'devh-01.dptsys.net' }
  options {
    buildDiscarder(logRotator(numToKeepStr: '14'))
    disableConcurrentBuilds()
    timeout(time: 5, unit: 'HOURS')
    skipDefaultCheckout()
  }
  triggers { cron('0 4 * * *') }
  parameters {
    gitParameter(name: 'GIT_REF', type: 'PT_BRANCH_TAG', defaultValue: 'origin/develop',
      description: 'Choose which branch or tag you would like to test.',
      branchFilter: '.*', tagFilter: '*', sortMode: 'ASCENDING_SMART', selectedValue: 'DEFAULT',
      quickFilterEnabled: true, listSize: '10', requiredParameter: false)
  }
  stages {
    stage('Checkout') {
      steps {
        dir("${env.WORKSPACE}@ci") {
          checkout(scm: scm, changelog: false, poll: false)
        }
        sh 'sudo chown -R dropadmin:dropadmin "${WORKSPACE}" || true'
        // A build may leave tracked files of a submodule changed, which blocks its checkout.
        sh 'git submodule foreach --quiet --recursive "git checkout -q -- ." 2> /dev/null || true'
        checkout(scmGit(branches: [[name: params.GIT_REF ?: 'origin/develop']],
          extensions: [submodule(recursiveSubmodules: true, parentCredentials: true, timeout: 8)],
          userRemoteConfigs: scm.userRemoteConfigs))
      }
      post { unsuccessful { script { failedStage = env.STAGE_NAME } } }
    }
    // Build and tests as two stages, so the Stage View shows how long each took. The agent
    // lock the Build stage takes stays held to the teardown of the post section (tests.sh).
    stage('Build') {
      steps {
        script {
          withSome([string(credentialsId: 'CLOUDFLARE_API_TOKEN_DDEV', variable: 'CLOUDFLARE_API_TOKEN_DDEV'),
              file(credentialsId: 'drupal.org.pl-tests-env', variable: 'TESTS_ENV_FILE')], 0) {
            sh '"${WORKSPACE}@ci/.ddev/jenkins/Development/scripts/tests.sh" build'
          }
        }
      }
      post { unsuccessful { script { failedStage = env.STAGE_NAME } } }
    }
    stage('Tests') {
      steps {
        script {
          withSome([file(credentialsId: 'drupal.org.pl-tests-env', variable: 'TESTS_ENV_FILE')], 0) {
            sh '"${WORKSPACE}@ci/.ddev/jenkins/Development/scripts/tests.sh" run'
          }
        }
      }
      post { unsuccessful { script { failedStage = env.STAGE_NAME } } }
    }
  }
  post {
    always {
      // After any result, an abort included, and before the job scripts go: the DDEV project
      // of the tests goes, then the agent lock the Build stage took. A build stopped before
      // its checkout has no script and nothing to delete.
      script {
        try {
          sh '''
            script="${WORKSPACE}@ci/.ddev/jenkins/Development/scripts/tests.sh"
            [ ! -x "${script}" ] || "${script}" teardown
          '''
        } catch (e) { echo "No teardown: ${e.message}" }
      }
      dir("${env.WORKSPACE}@ci") { deleteDir() }
      script {
        if (currentBuild.getBuildCauses('hudson.triggers.TimerTrigger$TimerTriggerCause')) {
          def tips = sh(returnStdout: true, script: 'git rev-parse HEAD origin/master 2> /dev/null || true').trim().split('\n')
          if (tips.size() == 2 && tips[0] != tips[1]) {
            build(job: env.JOB_NAME, wait: false, parameters: [string(name: 'GIT_REF', value: 'origin/master')])
          }
        }
      }
      // Without a workspace (a build stopped in the queue) there is no report to read.
      script { try { tests = junit(testResults: 'tmp/jenkins-junit/**/*.xml', allowEmptyResults: true) } catch (e) { echo "No test report: ${e.message}" } }
      // One Slack card per build: what happened, whether it is new, and one link to the detail.
      script {
        def dot = '  \u00b7  '
        def total = tests?.totalCount ?: 0
        def failed = tests?.failCount ?: 0
        def skipped = tests?.skipCount ?: 0
        def result = currentBuild.currentResult
        def before = currentBuild.previousBuild
        def days = [currentBuild.startTimeInMillis.intdiv(86400000)] as Set
        for (def b = before; b != null && b.result != 'SUCCESS'; b = b.previousBuild) {
          days << b.startTimeInMillis.intdiv(86400000)
        }
        def streak = days.size() > 1 ? "red for ${days.size()} nights" : 'first red night'
        def at = failedStage ? " at *${failedStage}*" : ''
        def url = env.BUILD_URL
        def color = '#E01E5A'
        def head = ''
        def links = "<${url}console|Open the log>"
        if (result == 'SUCCESS' && total > 0) {
          color = '#2EB67D'
          head = ":pepejam:  *DRP_ORGPL*${dot}${skipped ? "${total - skipped} of ${total} tests passed" : "all ${total} tests passed"}"
          if (before != null && before.result != 'SUCCESS') { head += "${dot}back to green" }
          head += "${dot}<${url}|Open>"
          links = ''
        } else if (total == 0) {
          color = '#ECB22E'
          def why = result == 'SUCCESS' ? 'the build left no test report' : "the build ${result == 'ABORTED' ? 'was aborted' : 'failed'}${at}"
          head = ":pepe-shocked:  *DRP_ORGPL*${dot}no tests ran, ${why}${dot}${streak}"
        } else if (failed > 0) {
          head = ":pepe-cross:  *DRP_ORGPL*${dot}*${failed}* of ${total} tests failed${dot}${streak}"
          links = "<${url}testReport/|See the failed tests>${dot}<${url}console|Log>"
        } else {
          head = ":pepe-cross:  *DRP_ORGPL*${dot}all ${total} tests passed, a later step failed${at}${dot}${streak}"
        }
        def commit = ''
        try { commit = sh(returnStdout: true, script: 'git rev-parse --short HEAD 2> /dev/null || true').trim() } catch (e) { }
        def ref = (params.GIT_REF ?: 'origin/develop').replaceFirst('^origin/', '')
        def minutes = currentBuild.duration.intdiv(60000)
        def foot = [commit ? "${ref} @ ${commit}" : ref, "${minutes > 0 ? minutes : 1} min"]
        if (skipped) { foot << "${skipped} skipped" }
        slackSend(channel: '#codeception_reports', tokenCredentialId: 'slack-key',
          attachments: [[color: color, fallback: head.replace('*', ''), text: links ? "${head}\n${links}" : head,
            mrkdwn_in: ['text'], footer: foot.join(dot)]])
      }
    }
  }
}
