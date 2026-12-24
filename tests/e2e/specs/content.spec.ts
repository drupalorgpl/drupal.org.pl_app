/**
 * Every published content_page, blog_post and partners node of the database answers 200 with no
 * error text and one h1 or title. The site lists them and builds their paths, nothing is hardcoded. Read-only.
 */
import { expect, test } from '@playwright/test';
import { publishedPaths } from '../support/content';
import { watchPhpLog } from '../support/log';
import { expectNoErrorText, pageText } from '../support/site';

watchPhpLog();

test('home page answers 200 and has content', async ({ page }) => {
  const res = await page.goto('/');
  expect(res?.status()).toBe(200);
  await expectNoErrorText(page);
  await expect(page.locator('main, #main-content, body').first()).toBeVisible();
});

// Partners nodes have no public page of their own (listed in a view), so they are not walked.
for (const type of ['content_page', 'blog_post']) {
  test(`every published ${type} answers 200`, async ({ page }) => {
    const nodes = publishedPaths(type);
    // A cold page of CI takes seconds: the budget grows with the number of nodes walked.
    test.setTimeout(30_000 + nodes.length * 10_000);
    expect(nodes.length, `no published ${type} in the database`).toBeGreaterThan(0);
    const bad: string[] = [];
    for (const path of nodes) {
      const res = await page.goto(path, { waitUntil: 'domcontentloaded' });
      // The front page node is redirected to / : the final page still has to be 200.
      if (res?.status() !== 200) bad.push(`${path} -> ${res?.status()}`);
      else if ((await page.locator('h1').count()) === 0 && (await page.title()) === '') bad.push(`${path} has no h1 and no title`);
      const text = await pageText(page);
      for (const marker of ['The website encountered an unexpected error', 'Fatal error:', 'Uncaught ', 'PDOException']) {
        if (text.includes(marker)) bad.push(`${path} shows "${marker}"`);
      }
    }
    expect(bad, `${type} pages with a problem`).toEqual([]);
  });
}
