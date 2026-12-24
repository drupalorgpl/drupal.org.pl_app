/** The XML sitemap: valid, lists /blog posts and a published page, no e2e node. Creates two pages of its own and regenerates. */
import { expect, test } from '@playwright/test';
import { createPage, pathOf, regenerateSitemap } from '../support/content';
import { watchPhpLog } from '../support/log';
import { deleteNode, E2E_TITLE } from '../support/site';

watchPhpLog();

test('/sitemap.xml is XML with urls of blog posts and a published page, not an unpublished one', async ({ request }) => {
  test.setTimeout(5 * 60_000);
  const stamp = Date.now().toString(36);
  const nids: string[] = [];
  try {
    nids.push(createPage(`${E2E_TITLE}sitemap ${stamp}`, true));
    nids.push(createPage(`${E2E_TITLE}sitemap hidden ${stamp}`, false));
    const [published, hidden] = nids.map(pathOf);
    regenerateSitemap();
    const res = await request.get('/sitemap.xml');
    expect(res.status()).toBe(200);
    expect(res.headers()['content-type']).toContain('xml');
    const body = await res.text();
    expect(body).toContain('<urlset');
    expect(body).toContain('/blog/');
    // The sitemap carries the production host (DRP-988: the base URL of project.toml), compare the path below.
    for (const loc of body.match(/(?<=<loc>)[^<]+/g) ?? []) expect(loc, 'sitemap URL base').toMatch(/^https:\/\/drupal\.org\.pl\//);
    expect(body).toContain(`${published}</loc>`);
    expect(body).not.toContain(`${hidden}</loc>`);
  } finally {
    for (const nid of nids) deleteNode(nid);
    regenerateSitemap();
  }
});

test('the sitemap lists no e2e node', async ({ request }) => {
  const body = await (await request.get('/sitemap.xml')).text();
  expect(body.toLowerCase()).not.toContain('e2e-');
});
