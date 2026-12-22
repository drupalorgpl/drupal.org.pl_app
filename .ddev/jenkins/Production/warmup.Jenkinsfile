// Production warm-up and health check: public HTTP GETs of the production URL (`url` of
// project.toml; with [[sites]] every site in turn, or the one of SITE) only, started by
// site-release after the production deploy
// ([[release.jobs]] warmup of project.toml) or by hand. A deploy rebuilds Drupal's caches;
// this walks the start pages, the header + footer links (SCOPE=all: + the sitemap) and their
// CSS / JS aggregates so visitors meet warm caches, and fails the build when any URL answers
// 5xx or times out (the log lists them). 200, 3xx, 403 and 404 pass. No SSH to production,
// no drush, no purge, no credential besides the checkout: `ddev warm-prod --ci` of
// .ddev/commands/host/warm-prod. The first build registers the parameters and runs with
// their defaults.
// tools/ddev-standard of client_team_hania writes this file from project.toml: change it there.
pipeline {
  agent { label 'devh-01.dptsys.net' }
  options {
    buildDiscarder(logRotator(numToKeepStr: '30'))
    disableConcurrentBuilds()
    timeout(time: 30, unit: 'MINUTES')
    timestamps()
    // Only the script is needed: shallow checkout of the Jenkinsfile's branch.
    skipDefaultCheckout()
  }
  parameters {
    choice(name: 'SCOPE', choices: ['header-footer', 'all'],
      description: 'header-footer: the start pages and their header and footer links. all: + every URL of /sitemap.xml.')
    choice(name: 'PARALLEL', choices: ['4', '2', '1'],
      description: 'Requests in flight at a time.')
    booleanParam(name: 'IMAGES', defaultValue: false,
      description: 'Also the image style derivatives found on those pages. Not needed after a normal deploy.')
    string(name: 'SITE', defaultValue: '',
      description: 'A project with [[sites]] in project.toml: the id of one site. Empty: every site in turn.')
  }
  stages {
    stage('Checkout') {
      steps {
        checkout(scmGit(branches: scm.branches, userRemoteConfigs: scm.userRemoteConfigs,
          extensions: [cloneOption(shallow: true, depth: 1, noTags: true, honorRefspec: false)]))
      }
    }
    stage('Warm and check') {
      steps {
        sh '''#!/bin/bash
set -euo pipefail
args=(--ci --parallel "${PARALLEL:-4}")
[ "${SCOPE:-header-footer}" = "all" ] && args+=(--all)
[ "${IMAGES:-false}" = "true" ] && args+=(--images)
if [ -n "${SITE:-}" ]; then args+=(--site "${SITE}"); else args+=(--each-site); fi
bash "${WORKSPACE}/.ddev/commands/host/warm-prod" "${args[@]}"
'''
      }
    }
  }
}
