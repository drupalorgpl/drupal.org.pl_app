/** Contact form: renders, an empty submit shows the validation errors. Valid data is never submitted (handlers mail out). */
import { expect, test } from '@playwright/test';
import { watchPhpLog } from '../support/log';
import { expectNoErrorText } from '../support/site';

watchPhpLog();

const FORM = 'form#contact-message-feedback-form';

test('contact form renders with mail and message', async ({ page }) => {
  const res = await page.goto('/contact/feedback');
  expect(res?.status()).toBe(200);
  const form = page.locator(FORM);
  await expect(form).toBeVisible();
  await expect(form.locator('input[name="mail"]')).toBeVisible();
  await expect(form.locator('[name="message[0][value]"]')).toBeVisible();
  await expectNoErrorText(page);
});

test('empty contact form shows validation errors and stays on the form', async ({ page }) => {
  await page.goto('/contact/feedback');
  const form = page.locator(FORM);
  // Skip the browser validation: the server side validation is what is asserted.
  await form.evaluate((f: HTMLFormElement) => (f.noValidate = true));
  await Promise.all([page.waitForLoadState('load'), form.locator('[type="submit"]').first().click()]);
  await expect(page.locator('[role="alert"], .messages--error').first()).toBeVisible();
  await expect(form).toBeVisible();
});
