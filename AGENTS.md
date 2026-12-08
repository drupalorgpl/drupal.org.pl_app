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
  Gulp. The compiled CSS is not committed.
- Config sync: `drupal_config/sync/`. No config_split, no config_ignore.
- `web/sites/` is not tracked. `ddev build` copies `.ddev/droptica/settings.php` to
  `web/sites/default/settings.php`. That file serves DDEV only and points the smtp module
  at Mailpit.
- Production is a shared host, named in `.ddev/jenkins/Development/scripts/download-data.sh`.
  Jira project `DRP`, shared with the other Droopler sites.

## Commands

```bash
ddev project-setup          # first time: download-data, ddev start, ddev build
ddev download-data          # sanitised database and files from the dev server (VPN, SSH key)
ddev build                  # composer install, settings.php, theme, restore dumps, drush deploy
ddev build-soft             # the same on the current database, no restore
ddev theme [watch]          # compile droopler_subtheme
ddev export-config          # the only config export, drupal_config/sync stays as it was on failure
ddev phpcs | phpcbf | phpstan   # phpcs.xml and phpstan.neon of the repository root
ddev tests [--junit <dir>]  # PHPUnit of the custom code (when it has tests) and the Playwright smoke
ddev e2e [playwright args]  # Playwright tests of tests/e2e
ddev sanitize [--check]     # sanitise the local database, or check that it is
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

The jobs read their scripts from `.ddev/jenkins/Development/`.

## Git

- Feature branches start from the integration branch of `project.toml` and land by pull
  request. Never push to the production branch.
- Commit subject `DRP-<n>: <imperative summary>`, `DRP-0: ...` without a ticket, one line.
  `.ddev/scripts/git/commit-msg` checks it.

## Hard rules

- No command against production. The Jenkins job `download-data` is the only reader of it.
- The local database is a sanitised copy of production. Never print, commit or attach
  database rows, dumps (`*.sql*`) or `.ddev/.env`.
- Configuration changes go through the site, then `ddev export-config`. Never hand-edit a
  UUID.
- Custom PHP: constructor dependency injection, no `\Drupal::service()` inside classes,
  cache metadata and access checks on render arrays, user-facing strings through `t()`.
- `tests/smoke.json` and `tests/isolation.json` are the contract of the update tool. Keep
  them true when a page or the mail setup changes.
