/** Core search: /search redirects to /search/node, a page of the test's own is found, a nonsense key finds nothing. */
import { expect, test } from '@playwright/test';
import { createPage, indexContent } from '../support/content';
import { watchPhpLog } from '../support/log';
import { deleteNode, E2E_TITLE, expectNoErrorText } from '../support/site';

watchPhpLog();

const KEYS = '#search-form input[name="keys"]';

test('/search redirects to /search/node and finds a published blog_post by its title, not an unpublished one', async ({ page }) => {
  test.setTimeout(3 * 60_000);
  const word = `zq${Date.now().toString(36)}`;
  const nids: string[] = [];
  try {
    nids.push(createPage(`${E2E_TITLE}${word} published`, true, 'blog_post'));
    nids.push(createPage(`${E2E_TITLE}${word} hidden`, false, 'blog_post'));
    indexContent();
    const res = await page.goto('/search');
    expect(res?.status()).toBe(200);
    await expect(page).toHaveURL(/\/search\/node/);
    await page.locator('#search-form input[name="keys"]').fill(word);
    await Promise.all([page.waitForLoadState('load'), page.locator('#search-form input[name="keys"]').press('Enter')]);
    await expectNoErrorText(page);
    await expect(page.locator('.search-results li')).toHaveCount(1);
    await expect(page.locator('.search-results')).toContainText(`${word} published`);
  } finally {
    for (const nid of nids) deleteNode(nid);
  }
});

test('a nonsense key shows no results', async ({ page }) => {
  await page.goto('/search/node');
  await page.locator(KEYS).fill('zzqxjvk9wqpl');
  await Promise.all([page.waitForLoadState('load'), page.locator(KEYS).press('Enter')]);
  await expect(page.locator('.search-results li')).toHaveCount(0);
  await expectNoErrorText(page);
});
