/** Anonymous visitors get 200 on the public pages and 403 on the admin and editing routes. Read-only. */
import { expect, test } from '@playwright/test';
import { watchPhpLog } from '../support/log';
import { drush, expectNoErrorText, sqlValue } from '../support/site';

watchPhpLog();

for (const path of ['/', '/blog', '/contact/feedback', '/user/login', '/sitemap.xml']) {
  test(`anonymous gets 200 on ${path}`, async ({ page }) => {
    const res = await page.goto(path);
    expect(res?.status()).toBe(200);
    if (path !== '/sitemap.xml') await expectNoErrorText(page);
  });
}

test('/partners redirects to the partners page and it answers 200', async ({ page }) => {
  const res = await page.goto('/partners');
  expect(res?.status()).toBe(200);
  // Where it ends is the alias of the path, which editors may change or remove.
  const alias = sqlValue("SELECT alias FROM path_alias WHERE path = '/partners' AND status = 1 ORDER BY id DESC LIMIT 1") || '/partners';
  expect(new URL(page.url()).pathname).toBe(encodeURI(alias));
  await expect(page.locator('.view-id-partner_list').first()).toBeAttached();
  await expectNoErrorText(page);
});

test('the front page node alias redirects to /', async ({ request }) => {
  const front = drush(['config:get', 'system.site', 'page.front', '--format=string']);
  const alias = sqlValue(`SELECT alias FROM path_alias WHERE path = '${front}' AND status = 1 ORDER BY id DESC LIMIT 1`) || front;
  const res = await request.get(encodeURI(alias), { maxRedirects: 0 });
  expect(res.status(), `${alias} is the front page`).toBe(301);
});

for (const path of ['/admin', '/admin/content', '/admin/config', '/node/add/content_page', '/admin/reports/status']) {
  test(`anonymous gets 403 on ${path}`, async ({ page }) => {
    const res = await page.goto(path);
    expect(res?.status()).toBe(403);
  });
}
