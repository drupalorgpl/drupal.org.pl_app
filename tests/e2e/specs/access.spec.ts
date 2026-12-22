/** Anonymous visitors get 200 on the public pages and 403 on the admin and editing routes. Read-only. */
import { expect, test } from '@playwright/test';
import { watchPhpLog } from '../support/log';
import { expectNoErrorText } from '../support/site';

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
  expect(new URL(page.url()).pathname).not.toBe('/partners');
  await expectNoErrorText(page);
});

test('the front page node alias redirects to /', async ({ request }) => {
  const res = await request.get('/home-page', { maxRedirects: 0 });
  expect(res.status()).toBe(301);
});

for (const path of ['/admin', '/admin/content', '/admin/config', '/node/add/content_page', '/admin/reports/status']) {
  test(`anonymous gets 403 on ${path}`, async ({ page }) => {
    const res = await page.goto(path);
    expect(res?.status()).toBe(403);
  });
}
