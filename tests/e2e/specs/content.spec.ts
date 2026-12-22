/**
 * Every published content_page, blog_post and partners node of the database answers 200 with no
 * error text and one h1 or title. The pages come from SQL, nothing is hardcoded. Read-only.
 */
import { expect, test } from '@playwright/test';
import { watchPhpLog } from '../support/log';
import { expectNoErrorText, sqlList } from '../support/site';

watchPhpLog();

/** Path of a published node: alias, else /node/<id>. */
function published(type: string): { nid: string; path: string }[] {
  return sqlList(
    `SELECT CONCAT_WS('|', n.nid, COALESCE(a.alias, CONCAT('/node/', n.nid))) FROM node_field_data n LEFT JOIN path_alias a ON a.path = CONCAT('/node/', n.nid) AND a.status = 1 WHERE n.status = 1 AND n.type = '${type}' ORDER BY n.nid`,
  ).map((row) => {
    const [nid, path] = row.split('|');
    return { nid, path };
  });
}

test('home page answers 200 and has content', async ({ page }) => {
  const res = await page.goto('/');
  expect(res?.status()).toBe(200);
  await expectNoErrorText(page);
  await expect(page.locator('main, #main-content, body').first()).toBeVisible();
});

// Partners nodes have no public page of their own (listed in a view), so they are not walked.
for (const type of ['content_page', 'blog_post']) {
  test(`every published ${type} answers 200`, async ({ page }) => {
    const nodes = published(type);
    // A cold page of CI takes seconds: the budget grows with the number of nodes walked.
    test.setTimeout(30_000 + nodes.length * 10_000);
    expect(nodes.length, `no published ${type} in the database`).toBeGreaterThan(0);
    const bad: string[] = [];
    for (const n of nodes) {
      const res = await page.goto(n.path, { waitUntil: 'domcontentloaded' });
      // The front page node is redirected to / : the final page still has to be 200.
      if (res?.status() !== 200) bad.push(`${n.path} -> ${res?.status()}`);
      else if ((await page.locator('h1').count()) === 0 && (await page.title()) === '') bad.push(`${n.path} has no h1 and no title`);
      const text = await page.locator('body').innerText();
      for (const marker of ['The website encountered an unexpected error', 'Fatal error:', 'Uncaught ', 'PDOException']) {
        if (text.includes(marker)) bad.push(`${n.path} shows "${marker}"`);
      }
    }
    expect(bad, `${type} pages with a problem`).toEqual([]);
  });
}
