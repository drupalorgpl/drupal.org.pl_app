/** Content of the test's own and what the site says about its content. Titles start with "E2E ", so the sweeper takes a leftover. */
import { drush, sqlValue } from './site';

/** Creates a node on the site of the running project and returns its id. */
export function createPage(title: string, published: boolean, type = 'content_page', langcode = ''): string {
  const code = `
    $node = \\Drupal::entityTypeManager()->getStorage('node')->create(['type' => '${type}', 'title' => '${title}', 'status' => ${published ? 1 : 0}]);
    if ('${langcode}' !== '') { $node->set('langcode', '${langcode}'); }
    $node->save();
    echo $node->id();`;
  const nid = drush(['php:eval', code]);
  if (!/^\d+$/.test(nid)) throw new Error(`${type} "${title}" was not created: ${nid}`);
  return nid;
}

/** The alias of the page, the system path when it has none. */
export function pathOf(nid: string): string {
  return sqlValue(`SELECT alias FROM path_alias WHERE path = '/node/${nid}' ORDER BY id DESC LIMIT 1`) || `/node/${nid}`;
}

/** Rebuilds the stored XML sitemap (rebuild first: generate would continue a half done queue). */
export function regenerateSitemap(): void {
  drush(['simple-sitemap:rebuild-queue']);
  drush(['simple-sitemap:generate']);
}

/** Indexes everything core search has not indexed yet (new pages come last). */
export function indexContent(): void {
  drush(['php:eval', `
    $search = \\Drupal::service('plugin.manager.search')->createInstance('node_search');
    for ($i = 0; $i < 100 && $search->indexStatus()['remaining'] > 0; $i++) { $search->updateIndex(); }`]);
}

/**
 * The paths of the published nodes of a type, in the order of their ids, as the site itself
 * builds them (alias and language prefix). One per published translation, or only the one of
 * the default language; `limit` takes the first nodes.
 */
export function publishedPaths(type: string, { translations = true, limit = 0 } = {}): string[] {
  const out = drush(['php:eval', `
    $storage = \\Drupal::entityTypeManager()->getStorage('node');
    $query = $storage->getQuery()->accessCheck(FALSE)->condition('type', '${type}')->condition('status', 1)->sort('nid');
    if (${limit}) { $query->range(0, ${limit}); }
    foreach ($storage->loadMultiple($query->execute()) as $node) {
      foreach (${translations} ? array_keys($node->getTranslationLanguages()) : [$node->language()->getId()] as $langcode) {
        $t = $node->getTranslation($langcode);
        if ($t->isPublished()) { echo $t->toUrl('canonical', ['language' => $t->language()])->toString(), "\\n"; }
      }
    }`]);
  return out === '' ? [] : out.split('\n').map((l) => l.trim());
}
