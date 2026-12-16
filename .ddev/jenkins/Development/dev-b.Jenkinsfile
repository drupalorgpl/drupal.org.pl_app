// Test environment dev-b: GIT_REF on the sanitised production data, built on demand and
// left running at https://<prefix>-dev-b.<server>. Shell: Development/scripts/build-env.sh.
// tools/ddev-standard of client_team_hania writes this file from project.toml: change it there.

// Runs the body with the credentials of the list that Jenkins holds and leaves out the
// others: basic auth (<site>-dev-htpasswd or <site>-basic-auth) and the password of user 1
// (<site>-admin-password) are there only for a project that has them.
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

pipeline {
  agent { label 'devh-01.dptsys.net' }
  options {
    buildDiscarder(logRotator(numToKeepStr: '14'))
    disableConcurrentBuilds()
    timeout(time: 5, unit: 'HOURS')
    // The code under test is GIT_REF, checked out below.
    skipDefaultCheckout()
  }
  parameters {
    gitParameter(name: 'GIT_REF', type: 'PT_BRANCH_TAG', defaultValue: 'origin/develop',
      description: 'Choose which branch or tag you would like to build.',
      branchFilter: '.*', tagFilter: '*', sortMode: 'ASCENDING_SMART', selectedValue: 'DEFAULT',
      quickFilterEnabled: true, listSize: '10', requiredParameter: false)
    choice(name: 'BUILD_MODE', choices: ['normal', 'full', 'skip'], description: 'normal: data of the last full build, new code and deploy. full: fresh sanitised data. skip: only the checkout.')
  }
  stages {
    stage('Checkout') {
      steps {
        // Job scripts: same branch and revision as this Jenkinsfile (the SCM of the job).
        dir("${env.WORKSPACE}@ci") {
          checkout(scm: scm, changelog: false, poll: false)
        }
        // Code under test, from the repository of the job, with its submodules. The workspace
        // is kept: vendor, node_modules, the certificate and the data of the site stay in it.
        sh 'sudo chown -R dropadmin:dropadmin "${WORKSPACE}" || true'
        // A build may leave tracked files of a submodule changed, which blocks its checkout.
        sh 'git submodule foreach --quiet --recursive "git checkout -q -- ." 2> /dev/null || true'
        checkout(scmGit(branches: [[name: params.GIT_REF ?: 'origin/develop']],
          extensions: [submodule(recursiveSubmodules: true, parentCredentials: true, timeout: 8)],
          userRemoteConfigs: scm.userRemoteConfigs))
      }
    }
    stage('Build') {
      steps {
        script {
          withSome([string(credentialsId: 'CLOUDFLARE_API_TOKEN_DDEV', variable: 'CLOUDFLARE_API_TOKEN_DDEV'),
              file(credentialsId: 'drupal.org.pl-dev-htpasswd', variable: 'HTPASSWD_FILE'),
              usernamePassword(credentialsId: 'drupal.org.pl-basic-auth', usernameVariable: 'BASIC_AUTH_USER', passwordVariable: 'BASIC_AUTH_PASSWORD'),
              string(credentialsId: 'drupal.org.pl-admin-password', variable: 'ADMIN_PASSWORD')], 0) {
            sh '"${WORKSPACE}@ci/.ddev/jenkins/Development/scripts/build-env.sh" dev-b'
          }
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
