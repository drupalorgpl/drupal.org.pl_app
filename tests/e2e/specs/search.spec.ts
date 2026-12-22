/** Core search: /search redirects to /search/node, a title from the database is found, a nonsense key finds nothing. */
import { expect, test } from '@playwright/test';
import { watchPhpLog } from '../support/log';
import { expectNoErrorText, sqlValue } from '../support/site';

watchPhpLog();

const KEYS = '#search-form input[name="keys"]';

test('/search redirects to /search/node and finds a published node', async ({ page }) => {
  const title = sqlValue("SELECT title FROM node_field_data WHERE type = 'blog_post' AND status = 1 ORDER BY nid LIMIT 1");
  expect(title, 'no published blog_post').not.toBe('');
  const res = await page.goto('/search');
  expect(res?.status()).toBe(200);
  await expect(page).toHaveURL(/\/search\/node/);
  await page.locator(KEYS).fill(title);
  await Promise.all([page.waitForLoadState('load'), page.locator(KEYS).press('Enter')]);
  await expectNoErrorText(page);
  await expect(page.locator('.search-results')).toContainText(title);
});

test('a nonsense key shows no results', async ({ page }) => {
  await page.goto('/search/node');
  await page.locator(KEYS).fill('zzqxjvk9wqpl');
  await Promise.all([page.waitForLoadState('load'), page.locator(KEYS).press('Enter')]);
  await expect(page.locator('.search-results li')).toHaveCount(0);
  await expectNoErrorText(page);
});
