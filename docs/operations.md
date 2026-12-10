# Operations

## Production host

- Shared Hetzner webhosting account `yjmbfy` on `www563.your-server.de`, SSH port 222. The
  account holds every Droopler site on Hetzner, one folder each under `~/public_html/<site>`;
  this site: `~/public_html/drupal.org.pl`, docroot `web/`.
- Jenkins reaches it from the agent `devh-scm.dptsys.net` with the credential
  `hetzner-deployment`; the host key is pinned in `.ddev/jenkins/Production/known_hosts`.
- The account has no filesystem quota: `df` shows the whole shared disk. The package limit
  lives in konsoleH. `quota -v` shows what the account uses (14.4 GiB on 2026-12-10, every
  site together).
- Composer for Drupal 11: `php -d allow_url_fopen=On ~/bin/composer` (user-space 2.11.4; the
  system `/usr/bin/composer` 2.5.5 is too old).

## Backups (`Production/backup`)

On production, outside `public_html`, mode 700: `~/backups/<site>/`.

| Path | Content | Kept |
|---|---|---|
| `DAY-<1..7>/database-DAY-<n>.sql.gz` | nightly dump, about 02:00 | a week, each slot overwritten |
| `last/database.sql.gz` | hard link to the newest nightly | - |
| `predeploy/predeploy-<date>-<time>-<version>.sql.gz` | `MODE=predeploy`, before a release | newest 3 |
| `files/` | rsync mirror of `web/sites/default/files` without styles, css, js, php, xmlsitemap | state of the last run |

- Cache bins, sessions and watchdog are dumped as structure only. A dump replaces nothing
  until `gzip -t`, the `-- Dump completed` line and the size floor (`MIN_DUMP_BYTES`) pass.
- Nothing leaves the server. The sanitised copy for developers is `Development/download-data`,
  which takes its own dump.

Restore of a dump, on production, in maintenance mode:

```bash
cd ~/public_html/drupal.org.pl
vendor/bin/drush state:set system.maintenance_mode 1
zcat ~/backups/drupal.org.pl/last/database.sql.gz | vendor/bin/drush sql:cli
vendor/bin/drush cr && vendor/bin/drush state:set system.maintenance_mode 0
```

Files: `rsync -a ~/backups/<site>/files/ ~/public_html/<site>/web/sites/default/files/`.

## Configuration export (`Production/config-export`)

`drush config:export` on production into a temporary folder, archived to
`/opt/internal/drupal.org.pl/config/config.tar.gz` on devh-01. Then locally:
`ddev download-config && ddev restore-config` and `git diff --stat drupal_config/sync` shows
the drift of production against the repo.
