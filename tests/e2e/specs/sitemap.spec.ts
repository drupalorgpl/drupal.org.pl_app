/** The XML sitemap: valid, lists /blog posts and a published page, no e2e node. Read-only. */
import { expect, test } from '@playwright/test';
import { watchPhpLog } from '../support/log';
import { sqlValue } from '../support/site';

watchPhpLog();

test('/sitemap.xml is XML with urls of blog posts and a content page', async ({ request }) => {
  const res = await request.get('/sitemap.xml');
  expect(res.status()).toBe(200);
  expect(res.headers()['content-type']).toContain('xml');
  const body = await res.text();
  expect(body).toContain('<urlset');
  expect(body).toContain('/blog/');
  // The sitemap carries the production host (DRP-988: the base URL of project.toml), compare the path below.
  for (const loc of body.match(/(?<=<loc>)[^<]+/g) ?? []) expect(loc, 'sitemap URL base').toMatch(/^https:\/\/drupal\.org\.pl\//);
  const alias = sqlValue("SELECT a.alias FROM path_alias a JOIN node_field_data n ON a.path = CONCAT('/node/', n.nid) WHERE n.type = 'content_page' AND n.status = 1 AND a.alias <> '/contact' ORDER BY n.nid LIMIT 1");
  expect(alias).not.toBe('');
  expect(body).toContain(`${alias}</loc>`);
});

test('the sitemap lists no e2e node', async ({ request }) => {
  const body = await (await request.get('/sitemap.xml')).text();
  expect(body.toLowerCase()).not.toContain('e2e-');
});
