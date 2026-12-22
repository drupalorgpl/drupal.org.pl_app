# Deploy

Production: the shared Hetzner account of [operations.md](operations.md). Job
`Production/deploy` (`.ddev/jenkins/Production/deploy.Jenkinsfile`), every step runs on
production through `scripts/deploy.sh` over SSH.

## Release flow

1. `Production/config-export`, then locally `ddev download-config && ddev restore-config`;
   drift goes into develop.
2. develop into master, a tag on master (`YYYY.MM.N`).
3. `Production/backup` with `MODE=predeploy` (database), a separate job as on edenred.pl.
4. `Production/deploy` with `GIT_TAG` (`DRY_RUN` first when in doubt):
   - `check`: clean tree, the tag on master, composer, patch, config sync directory;
   - maintenance on, `code` (checkout of the tag), `composer install --no-dev`,
     `drush deploy`, maintenance off;
   - `status`: `git status` clean and the front page 200 without PHP messages, or the build is
     unstable or failed. Config `config:status` still lists after the import is printed with
     `CONFIG_STATUS=N items` and keeps the build green: site-release reports it (since 11.12.2026).

5. `Production/warmup` (`SCOPE=all`): warms the caches `drush deploy` emptied and fails on any
   5xx or timeout ([operations.md](operations.md#warm-production-after-a-deploy)).
6. `Development/download-data`: a fresh sanitised copy of the released data.

Steps 5 and 6 are `[[release.jobs]]` of `project.toml` (stage `after_tag`): site-release runs
them after the deploy, the tag and the back-merge, with no stop for a person.

The repo is fetched from GitHub (`git@github.com:drupalorgpl/drupal.org.pl_app.git`) with
`~/.ssh/id_deployment` of the account, a read-only deploy key of the repository, and pinned host
keys of github.com.

## First switch from the build artifact

Until 2026-12 production ran a commit of the `a2_cpanel_deploy` branch (tag `26.11.25`) that
tracked vendor, core, contrib and `settings.php`. A plain checkout of a master tag would delete
them before composer runs. `code` sees the artifact (`vendor/autoload.php` tracked), empties
the index (`git rm -r --cached .`, the files stay), checks out the tag, and removes what only
the artifact tracked (`git clean -fd`, never `-x`: vendor, core, settings and the public files
are ignored and stay). Rehearsed on 2026-12-10 on a clone of `26.11.25` outside `public_html`
(develop `2435599f8`): `composer install` had nothing to install, drush bootstrapped,
`updatedb:status` and `config:status` clean, the compiled theme identical to the live one,
`git status` clean. Removed only artifact leftovers: old `.ddev` commands, a Drush 8
`drush/policy.drush.inc`, scaffold README/example/lint files and a sourcemap.

Before the first switch, a whole copy of the site folder goes next to the backups (outside
`public_html`, `~/backups` is mode 700, the copy holds `local.settings.php`); run it again
right before the deploy, rsync copies only what changed:

```bash
nice -n 19 ionice -c2 -n7 rsync -a ~/public_html/<site>/ ~/backups/<site>/pre-switch-26.11.25/
```

Delete the copy a week after a calm switch.

## Rollback

On production in `~/public_html/<site>`:

```bash
git checkout -f <previous tag>
php -d allow_url_fopen=On ~/bin/composer install --no-dev --optimize-autoloader
zcat ~/backups/<site>/predeploy/<newest>.sql.gz | vendor/bin/drush sql:cli   # only if drush deploy changed the database
vendor/bin/drush state:set system.maintenance_mode 0 --input-format=integer && vendor/bin/drush cr
```

Back to the build artifact `26.11.25` (until it is deleted): `git checkout -f 26.11.25` without
composer, it tracks vendor again.
After the first switch the quickest way back is the folder copy: move `~/public_html/<site>`
aside and `cp -a ~/backups/<site>/pre-switch-26.11.25 ~/public_html/<site>`.
