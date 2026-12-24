/** Blog listing: teasers render, a teaser link opens a blog post. Read-only. */
import { expect, test } from '@playwright/test';
import { watchPhpLog } from '../support/log';
import { expectNoErrorText, sqlValue } from '../support/site';

watchPhpLog();

test('/blog lists teasers of published blog posts (first page)', async ({ page }) => {
  const total = Number(sqlValue("SELECT COUNT(*) FROM node_field_data WHERE type = 'blog_post' AND status = 1"));
  expect(total).toBeGreaterThan(0);
  const res = await page.goto('/blog');
  expect(res?.status()).toBe(200);
  await expectNoErrorText(page);
  await expect(page.locator('.view-id-blog_listing')).toBeVisible();
  const teasers = page.locator('article.node--type-blog-post:not(article article)');
  expect(await teasers.count()).toBeGreaterThan(0);
  expect(await teasers.count()).toBeLessThanOrEqual(total);
});

test('a blog teaser link opens a blog post', async ({ page }) => {
  await page.goto('/blog');
  const href = await page.locator('article.node--type-blog-post h2 a[href]').first().getAttribute('href');
  expect(href).toBeTruthy();
  const res = await page.goto(href as string);
  expect(res?.status()).toBe(200);
  await expect(page.locator('.node--type-blog-post').first()).toBeAttached();
  await expectNoErrorText(page);
});
