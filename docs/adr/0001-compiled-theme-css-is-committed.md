# 0001 - Compiled theme CSS and JS are committed; production never builds front-end assets

- Status: Accepted
- Date: 2026-12-10

## Context

The subtheme `web/themes/custom/droopler_subtheme` compiles SCSS and JS with Gulp 5 and
dart-sass into `css/` and `js/min/`. Its SCSS imports the SCSS of the parent
`droopler_theme` and Bootstrap from the parent's `node_modules`.

Until now the Jenkins job `Production/Build_for_cpanel` ran `composer install` and Gulp for
both themes, committed the whole build (vendor, core, contrib, compiled CSS) to the branch
`a2_cpanel_deploy` and tagged it; `Production/Deploy_hetzner` checked that tag out on the
Hetzner web host. Those build commits made up about 99% of the repository size.

The team standard (paripark.fr, edenred.pl, the develey shop branch) deploys a tag of the
production branch with `composer install` on the server and no Node step.

## Decision

- The output of `ddev theme` (`gulp clean` + `gulp dist`: compressed CSS without sourcemaps,
  minified JS) is committed in the same commit as the SCSS or JS change. `css/` and
  `js/min/` are not git-ignored; sourcemaps (`*.map`, `css/maps/`) are.
- The parent `droopler_theme` is not built: its Composer package (`droptica/droopler`)
  ships `css/style.css`, `css/print.css` and its JS. The three parent files it does not ship,
  `css/libraries/{dropbutton,file,maintenance}.css`, are replaced through `libraries-override`
  by the subtheme's own compiled copies. `ddev theme` runs only `yarn install` in the parent,
  for the Bootstrap SCSS.
- `ddev build` and `ddev build-soft`, and so every Jenkins job that builds the site (tests,
  dev-a, dev-b, workbench slots), use the committed files and never run Node.
- The pull request checks (`.github/workflows/checks.yml`, GitHub Actions) rebuild the theme
  with Node 24 and fail when the result differs from the committed files.

The first build under this rule (2026-12-10) was byte-identical to the files production
served from tag `26.11.25`.

## Consequences

- A PR that changes SCSS or JS without the compiled files fails the `Theme build` job.
- Two branches that both recompile conflict on the minified files: merge the sources and run
  `ddev theme` again, never edit compiled files by hand.
- An update of `droptica/droopler` can change the parent SCSS the subtheme imports: the update
  must rebuild the theme and commit the result (the PR checks catch a missed rebuild).
- Production needs PHP and Composer only.
