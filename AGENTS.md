# AGENTS.md

Orientation for anyone, human or AI agent, working on drupal.org.pl. Tool-agnostic.
`CLAUDE.md` imports it. Facts live once: branches, dev server, test environment prefix and
URL are in `project.toml`, versions in `composer.json`, `composer.lock` and
`.ddev/config.yaml`.

## Project

- Site of the Polish Drupal community, built on the Droopler distribution
  (`droptica/droopler`, profile `droopler`). Polish only.
- Custom code: modules `d_application` (installs the modules and features of the site) and
  `d_partners` (the Partners content type) in `web/modules/custom/`, subtheme
  `droopler_subtheme` in `web/themes/custom/`. `ddev theme` builds its SCSS and JS with
  Gulp. Its compiled `css/` and `js/min/` are committed, production never builds them:
  [docs/adr/0001](docs/adr/0001-compiled-theme-css-is-committed.md).
- Config sync: `drupal_config/sync/`. No config_split, no config_ignore.
- `web/sites/` is not tracked. `ddev build` copies `.ddev/droptica/settings.php` to
  `web/sites/default/settings.php`. That file serves DDEV only and points the smtp module
  at Mailpit.
- Composer scaffold files (`web/*.php`, `web/.*`, `web/robots.txt`) are not tracked. The
  scaffold writes only what the site needs: `file-mapping` of `composer.json` turns off the
  README, INSTALL, example and lint files, so none reaches the public `web/` of production.
- Production: a shared Hetzner account, see [docs/operations.md](docs/operations.md).
  Jira project `DRP`, shared with the other Droopler sites.

## Commands

```bash
ddev project-setup          # first time: download-data, ddev start, ddev build
ddev download-data          # sanitised database and files from the dev server (VPN, SSH key)
ddev build                  # composer install, settings.php, restore dumps, drush deploy, admin / 123 (no theme build)
ddev build-soft             # the same on the current database, no restore
ddev theme [watch|compile]  # subtheme: gulp dist into css/ and js/min/ (commit the result); watch; dev build with sourcemaps
ddev export-config          # the only config export, drupal_config/sync stays as it was on failure
ddev phpcs && ddev phpstan && ddev twigcs   # phpcs.xml, phpstan.neon, .twig-cs-fixer.php
ddev phpcbf                 # fixes what phpcs can fix
ddev tests [--junit <dir>]  # PHPUnit of the custom code (when it has tests) and the Playwright smoke
ddev e2e [playwright args]  # Playwright tests of tests/e2e (specs per area, they create and delete their own e2e_ data, never submit a form)
ddev sanitize [--check]     # sanitise the local database, or check that it is
ddev warm-prod [--all] [--ci] [--local]   # production warm-up after a deploy (public GETs); --local: every sitemap URL of the local site 200 (also in the Jenkins tests)
ddev download-config && ddev restore-config   # production config (Production/config-export) into drupal_config/sync, review with git diff
```

- Always `ddev composer` and `ddev drush`, never the host PHP.
- Local login after a build: `admin` / `123`.
- Custom DDEV commands live in `.ddev/commands/{host,web}/`. The shared ones come from
  `tools/ddev-standard` of `droptica/client_team_hania`: change them there, never here.

## Jenkins

Folder `drupal.org.pl/Development` on the dev server of `project.toml`:

| Job | Does |
|---|---|
| `download-data` | Dumps production read-only, sanitises it and publishes it under `/opt/internal/drupal.org.pl` |
| `dev-a`, `dev-b` | Test environments `https://<prefix>-dev-a\|dev-b.<server>` built from a branch |
| `tests` | `ddev build` on the published data, then `ddev tests` |
| `cleanup` | Removes the DDEV projects of the jobs |
| `site-update` | Dependency update of the update tool (`tools/site-update`) |
| `workbench` | Slots of the bot on the dev server |

Folder `drupal.org.pl/Production` (host and backups: [docs/operations.md](docs/operations.md)):

| Job | Does |
|---|---|
| `deploy` | Deploy of a tag of master: checkout, composer install, drush deploy; `backup` MODE=predeploy runs before it ([docs/deploy.md](docs/deploy.md)) |
| `backup` | Nightly database dump (a week of slots) and an rsync mirror of the files, on production; `MODE=predeploy` before a release |
| `config-export` | `drush config:export` of production published on the dev server for `ddev download-config` |
| `warmup` | `ddev warm-prod --ci` (public GETs, fails on any 5xx or timeout); site-release runs it after the deploy, then `Development/download-data` (`project.toml` `[[release.jobs]]`) |
| `uli` | One-time admin login link of production, with the production address (one click) |
| `cron` | `drush cron` hourly (`build/jenkins/hetzner/cron` of droopler_wrapper) |

The jobs read their scripts from `.ddev/jenkins/Development/` and `.ddev/jenkins/Production/`
(`warmup.Jenkinsfile` and `warm-prod` come from the team standard `tools/ddev-standard`: never edit them here).

## Git

- Feature branches start from the integration branch of `project.toml` and land by pull
  request. Never push to the production branch.
- Commit subject `DRP-<n>: <imperative summary>`, `DRP-0: ...` without a ticket, one line.
  `.ddev/scripts/git/commit-msg` checks it.
- Before a pull request: `ddev phpcs`, `ddev phpstan`, `ddev twigcs`, `ddev theme` with its
  output committed, config exported with `ddev export-config`, `ddev tests` green.
- Pull requests and pushes to develop and master run `.github/workflows/checks.yml` (GitHub
  Actions): `composer install` (lock and every patch), PHPCS, PHPStan, twigcs, and the theme
  rebuilt against the committed CSS and JS.
- Secret scan: `gitleaks dir . --no-banner --redact` on a clean checkout (`.gitleaks.toml`).
  The repository is public: nothing secret, no dump and no `.env` is ever committed.

## Hard rules

- No command against production outside the Jenkins jobs above (`download-data` only reads).
- The local database is a sanitised copy of production. Never print, commit or attach
  database rows, dumps (`*.sql*`) or `.ddev/.env`.
- Configuration changes go through the site, then `ddev export-config`. Never hand-edit a
  UUID.
- Custom PHP: constructor dependency injection, no `\Drupal::service()` inside classes,
  cache metadata and access checks on render arrays, user-facing strings through `t()`.
- `tests/smoke.json` and `tests/isolation.json` are the contract of the update tool. Keep
  them true when a page or the mail setup changes.
