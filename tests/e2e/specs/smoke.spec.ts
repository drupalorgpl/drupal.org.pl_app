/**
 * Smoke of the site on the sanitised data: the home page, the admin login, the key public
 * pages and the contact form. Nothing here depends on what editors write: no wording, no
 * first row of a listing. The pages come from the configuration of the site.
 */
import { expect, test } from '@playwright/test';
import { expectNoErrorText, expectNoPhpErrors, lastLogId } from '../support/site';

/** Public pages of views and routes of drupal_config/sync. */
const PAGES = ['/blog', '/partners'];
/** The site-wide contact form, or null for a site without one. */
const CONTACT: string | null = '/contact/feedback';
/** ddev build sets this password of admin. */
const ADMIN = { name: 'admin', pass: '123' };

let since = 0;
test.beforeEach(() => {
  since = lastLogId();
});
test.afterEach(() => {
  expectNoPhpErrors(since);
});

test('home page answers 200 with no PHP error', async ({ page }) => {
  const res = await page.goto('/');
  expect(res?.status()).toBe(200);
  await expect(page.locator('body')).toBeVisible();
  await expectNoErrorText(page);
});

for (const path of PAGES) {
  test(`${path} answers 200`, async ({ page }) => {
    const res = await page.goto(path);
    expect(res?.status()).toBe(200);
    await expectNoErrorText(page);
  });
}

test('admin logs in', async ({ page }) => {
  const res = await page.goto('/user/login');
  expect(res?.status()).toBe(200);
  const form = page.locator('form#user-login-form');
  await form.locator('input[name="name"]').fill(ADMIN.name);
  await form.locator('input[name="pass"]').fill(ADMIN.pass);
  // Enter, not a click: a cookie banner may cover the button.
  await Promise.all([page.waitForURL((url) => !url.pathname.endsWith("/user/login"), { timeout: 15_000 }), form.locator('input[name="pass"]').press('Enter')]);
  const admin = await page.goto('/admin/content');
  expect(admin?.status(), 'an anonymous visitor gets 403 here').toBe(200);
  await expectNoErrorText(page);
});

test('contact form renders', async ({ page }) => {
  test.skip(CONTACT === null, 'the site has no contact form');
  const res = await page.goto(CONTACT ?? '/');
  expect(res?.status()).toBe(200);
  const form = page.locator('form:has([name="message[0][value]"])');
  await expect(form).toBeVisible();
  await expect(form.locator('input[name="mail"]')).toBeVisible();
  await expect(form.locator('[type="submit"]').first()).toBeAttached();
  await expectNoErrorText(page);
});
